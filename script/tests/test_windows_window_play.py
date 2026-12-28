"""Opt-in Windows integration test. Use an unused disposable AdaScript project."""
import json
import os
from pathlib import Path
import subprocess
import tempfile
import time
import uuid
import unittest


@unittest.skipUnless(os.name == "nt" and os.getenv("ADA_PLAY_TEST_PROJECT"), "requires staged Windows Studio")
class WindowPlayTest(unittest.TestCase):
    def test_missing_project_reports_the_metadata_path(self):
        studio = Path(os.environ["ADA_PLAY_TEST_STUDIO"]).resolve()
        session = str(uuid.uuid4()).upper()
        with tempfile.TemporaryDirectory(prefix="Missing project ") as folder:
            missing = Path(folder) / "missing-project"
            player = subprocess.run(
                [str(studio / "AdaEditor.exe"), "--ada-window-player", session, str(missing), "empty"],
                cwd=studio, input=b"", capture_output=True, timeout=15)
        self.assertNotEqual(player.returncode, 0)
        prefix = f"AdaPlay/{session}/".encode()
        failure, = [json.loads(line[len(prefix):]) for line in player.stdout.splitlines()
                    if line.startswith(prefix)]
        self.assertEqual(failure["kind"], "failure")
        self.assertIn(".ada/project.json", failure["detail"])
        self.assertIn("metadata", failure["detail"])

    def test_product_window(self):
        project = Path(os.environ["ADA_PLAY_TEST_PROJECT"]).resolve()
        studio = Path(os.environ["ADA_PLAY_TEST_STUDIO"]).resolve()
        cli = str(studio / "adastudio.exe")

        def entries():
            status = subprocess.check_output([cli, "status", "--format", "json"], timeout=12)
            return [int(e["pid"]) for e in json.loads(status)["entries"]
                    if e.get("project") and Path(e["project"]).resolve() == project]

        self.assertEqual(entries(), [], "test project must be closed before starting")
        editor = subprocess.Popen([str(studio / "AdaEditor.exe"), f"--editor-project={project}"],
                                  cwd=studio, stdin=subprocess.DEVNULL)
        try:
            for _ in range(35):
                if editor.pid in entries():
                    break
                self.assertIsNone(editor.poll())
                time.sleep(1)
            self.assertIn(editor.pid, entries())
            with subprocess.Popen([cli, "mcp", "--project", str(project)], stdin=subprocess.PIPE,
                                  stdout=subprocess.PIPE, encoding="utf-8") as bridge:
                def request(method, params, number=1):
                    payload = dict(jsonrpc="2.0", method=method, params=params)
                    if number:
                        payload["id"] = number
                    print(json.dumps(payload), file=bridge.stdin, flush=True)
                    if number:
                        for line in bridge.stdout:
                            reply = json.loads(line)
                            if reply.get("id") == number:
                                return reply["result"]
                        self.fail("editor bridge closed")

                def call(name, **args):
                    reply = request("tools/call", dict(name=name, arguments=args), 2)
                    text = reply["content"][0]["text"]
                    self.assertFalse(reply.get("isError"), text)
                    return json.loads(text)

                request("initialize", dict(protocolVersion="2025-03-26", capabilities={},
                                           clientInfo=dict(name="WindowPlayTest", version="1")))
                request("notifications/initialized", {}, None)
                call("editor.play.start", mode="product")
                for _ in range(50):
                    state = call("editor.task.status")
                    if state.get("playerPID") or not state["isWorkspaceTaskRunning"]:
                        break
                    time.sleep(1)
                self.assertTrue(state.get("playerPID"), f"missing isolated player PID in {state}")
                self.assertNotEqual(state["playerPID"], editor.pid)
                for _ in range(60):
                    if call("editor.task.status").get("playerReady"):
                        break
                    time.sleep(1)
                self.assertTrue(call("editor.task.status").get("playerReady"))
                def cli_status():
                    response = subprocess.check_output(
                        [cli, "command", "editor.playmode", "status", "--project", str(project), "--format", "json"],
                        timeout=15)
                    return json.loads(response)["result"]

                self.assertEqual(cli_status()["playerPID"], state["playerPID"])
                frame = call("editor.play.capture", maxDimension=128)
                self.assertEqual(frame["kind"], "game-frame")
                self.assertTrue(Path(frame["path"]).is_file())
                result = call("editor.play.run_scenario", target="play",
                              steps=[{"t": 0.1, "key": "2", "tap": True}, {"t": 0.8, "capture": "live"}])
                self.assertEqual(result["status"], "completed", result.get("errors"))
                self.assertEqual(result["target"], "play")
                self.assertGreater(result["inputEventsSent"], 0)
                self.assertTrue(result["verification"]["framesRendered"])
                self.assertTrue(Path(result["frames"][0]["path"]).is_file())
                duplicate = request("tools/call", dict(name="editor.play.start", arguments={"mode": "product"}), 3)
                self.assertTrue(duplicate.get("isError"))
                self.assertEqual(call("editor.task.status")["playerPID"], state["playerPID"])
                call("editor.task.stop")
                for _ in range(15):
                    if not call("editor.task.status").get("playerPID"):
                        break
                    time.sleep(1)
                self.assertFalse(call("editor.task.status").get("playerPID"))
                self.assertFalse(cli_status()["playing"])
                self.assertIsNone(editor.poll())
                bridge.stdin.close()
        finally:
            if editor.pid in entries():
                subprocess.run([cli, "projects", "close", "--project", str(project), "--format", "json"], timeout=20)
            try:
                editor.wait(timeout=15)
            except subprocess.TimeoutExpired:
                editor.terminate()
                editor.wait(timeout=10)


if __name__ == "__main__":
    unittest.main()
