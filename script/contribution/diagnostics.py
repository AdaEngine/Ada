"""Read an intact retained log and emit a small diagnostic view."""

from collections import deque
import hashlib
import json
from pathlib import Path
import re


PREVIEW_BYTES = 4096
LINE_BYTES = 512
MAX_LINES = 8
ANSI_ESCAPE = re.compile(r"\x1b\[[0-?]*[ -/]*[@-~]")
ERROR = re.compile(
    r"(?:^|:\s+)(?:fatal error|error):|^(?:not ok\b|FAIL(?:ED)?\b|Traceback\b)|\bAssertionError\b"
    r"|\bExpectation failed:|^[×✘] Test .*recorded an issue\b|^Test Case .* failed\b",
    re.IGNORECASE,
)
NOTICE = re.compile(r"(?:^|:\s+)warning:|^(?:warning\b|note:|##\[warning\])", re.IGNORECASE)


def display_text(text):
    text = ANSI_ESCAPE.sub("", text)
    return "".join(character if character.isprintable() else " " for character in text).strip()


def scan_log(path, expected_digest):
    digest = hashlib.sha256()
    errors = []
    notices = []
    tail = deque(maxlen=MAX_LINES)
    long_tail = ""
    at_start = True
    line_count = 0
    clipped = False
    with path.open("rb") as stream:
        while chunk := stream.readline(PREVIEW_BYTES):
            digest.update(chunk)
            if at_start:
                raw = chunk.rstrip(b"\r\n")
                clipped |= len(raw) > LINE_BYTES
                raw = raw.lstrip()
                text = display_text(raw[:LINE_BYTES].decode("utf-8", errors="replace"))
                if text:
                    line_count += 1
                    long_line = len(raw) > LINE_BYTES
                    if long_line:
                        text += "…"
                        long_tail = text
                    else:
                        tail.append(text)
                    if ERROR.search(text):
                        if len(errors) < MAX_LINES and text not in errors:
                            errors.append(text)
                    elif not long_line and len(notices) < MAX_LINES and NOTICE.search(text) and text not in notices:
                        notices.append(text)
            at_start = chunk.endswith(b"\n") or (at_start and not chunk.strip())
    if digest.hexdigest() != expected_digest:
        raise ValueError("The retained log is missing or changed; regenerate Review evidence")
    candidates = errors or notices or list(tail)
    if not candidates and long_tail:
        candidates = [long_tail]
    return candidates, line_count, clipped


def compact_json(data):
    return json.dumps(data, ensure_ascii=False, separators=(",", ":"))


def fits_preview(data):
    # Reserve room for CRLF and for `false`, one byte longer than `true`.
    return len(compact_json(data).encode("utf-8")) + 3 <= PREVIEW_BYTES


def preview(root, report_path, name):
    if not re.fullmatch(r"[a-z0-9][a-z0-9-]*", name):
        raise ValueError("Choose a check ID from the retained report")
    evidence_root = root / ".build-tools/contribution"
    report_path = (root / report_path).resolve()
    if report_path.name != "report.json" or not report_path.is_relative_to(evidence_root):
        raise ValueError("Choose a report.json under this repository's .build-tools/contribution")
    report = json.loads(report_path.read_text(encoding="utf-8"))
    matches = [check for check in report["checks"] if check["name"] == name]
    if len(matches) != 1:
        raise ValueError("Choose a check ID from the retained report")
    check = matches[0]
    if check["category"] == "security":
        raise ValueError("Diagnostic previews are disabled for security checks")
    log = report_path.with_name(name + ".log")
    if Path(check.get("log", "")).resolve() != log or log.resolve() != log or not log.is_file():
        raise ValueError("The expected retained log is unavailable")

    candidates, line_count, clipped = scan_log(log, check.get("log_sha256"))
    data = {"check": name, "status": check["status"], "log": str(log), "lines": [], "truncated": True}
    if not fits_preview(data):
        raise ValueError("The retained log path exceeds the diagnostic preview budget")
    for candidate in candidates:
        data["lines"].append(candidate)
        if not fits_preview(data):
            data["lines"].pop()
            break
    data["truncated"] = clipped or len(data["lines"]) < line_count
    return compact_json(data)
