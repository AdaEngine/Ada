"""Opt-in smoke test against an actual staged macOS Studio executable."""

import base64
import json
import os
import select
import subprocess
import sys
import tempfile
import time
import unittest
import uuid
from pathlib import Path


@unittest.skipUnless(sys.platform == "darwin" and os.getenv("ADA_STUDIO_EXECUTABLE"), "requires staged macOS Studio")
class MacWindowPlayTests(unittest.TestCase):
    def test_child_rejects_missing_project_without_opening_studio(self):
        session = str(uuid.uuid4()).upper()
        executable = Path(os.environ["ADA_STUDIO_EXECUTABLE"]).resolve(strict=True)
        missing = Path(tempfile.gettempdir()) / f"missing-{session}"
        try:
            result = subprocess.run(
                [str(executable), "--ada-window-player", session, str(missing), "empty"],
                capture_output=True,
                timeout=10,
                check=False,
            )
        except subprocess.TimeoutExpired:
            self.fail("Window player opened Studio instead of reporting the project error")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn(f"AdaPlay/{session}/".encode(), result.stdout)
        self.assertIn(b'"failure"', result.stdout)

    @unittest.skipUnless(os.getenv("ADA_STUDIO_PLAY_PROJECT"), "requires a disposable AdaScript project")
    def test_player_reports_game_frames_and_live_profile(self):
        session = str(uuid.uuid4()).upper()
        prefix = f"AdaPlay/{session}/".encode()
        executable = Path(os.environ["ADA_STUDIO_EXECUTABLE"]).resolve(strict=True)
        project = Path(os.environ["ADA_STUDIO_PLAY_PROJECT"]).resolve(strict=True)
        with subprocess.Popen(
            [str(executable), "--ada-window-player", session, str(project), "empty"],
            stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL,
        ) as child:
            buffer = bytearray()

            def send(kind, body):
                message = {"kind": kind, "id": str(uuid.uuid4()), "body": base64.b64encode(json.dumps(body).encode()).decode()}
                child.stdin.write(prefix + json.dumps(message).encode() + b"\n")
                child.stdin.flush()
                return message["id"].lower()

            def receive(kind, request_id=None, timeout=45):
                deadline = time.monotonic() + timeout
                while time.monotonic() < deadline:
                    if b"\n" not in buffer:
                        if not select.select([child.stdout], [], [], 1)[0]:
                            continue
                        chunk = os.read(child.stdout.fileno(), 65536)
                        self.assertTrue(chunk, "Player closed the reply pipe")
                        buffer.extend(chunk)
                        continue
                    line, _, remaining = buffer.partition(b"\n")
                    buffer[:] = remaining
                    if not line.startswith(prefix):
                        continue
                    reply = json.loads(line[len(prefix):])
                    if kind == "ready":
                        self.assertNotEqual(reply["kind"], "profileUpdate", "Profile advertised before subscription is possible")
                    if request_id and reply.get("id", "").lower() == request_id:
                        self.assertEqual(reply["kind"], kind, reply.get("detail"))
                    if reply["kind"] == "failure" and kind != "failure":
                        self.fail(reply.get("detail", "unknown player error"))
                    if reply["kind"] == kind and (request_id is None or reply.get("id", "").lower() == request_id):
                        return json.loads(base64.b64decode(reply["body"])) if "body" in reply else reply.get("detail")
                self.fail(f"Timed out waiting for {kind}")

            try:
                receive("ready", timeout=120)
                first = receive("result", send("capture", {"maxDimension": 128}))
                self.assertEqual(first["kind"], "game-frame")
                send("profileCommand", {"subscribe": {}})
                for _ in range(24):
                    snapshot = receive("profileUpdate")
                    if snapshot["target"]["samples"]:
                        break
                self.assertTrue(snapshot["target"]["isRunning"])
                self.assertTrue(snapshot["target"]["samples"])
                send("profileCommand", {"unsubscribe": {}})
                if source := os.getenv("ADA_STUDIO_PLAY_SOURCE"):
                    original = (project / source).read_text(encoding="utf-8")
                    invalid = 'import { Missing } from "./MissingWindowPlayDependency.ada";\n' + original
                    self.assertTrue(receive("failure", send("reload", {source: invalid})))
                    count = receive("result", send("reload", {source: original + "\n// Reload test\n"}))
                    self.assertGreater(count, 0)
                second = receive("result", send("capture", {"maxDimension": 128}))
                self.assertGreater(second["frameSequence"], first["frameSequence"])
                send("stop", {})
                self.assertEqual(child.wait(timeout=10), 0)
            finally:
                if child.poll() is None:
                    child.kill()
