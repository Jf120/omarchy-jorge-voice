"""Unit tests for Omarchy bridge.py skill discovery and command dispatch."""

import json
from pathlib import Path
import subprocess
import tempfile
import unittest

from bridge import discover_skill_dir, handle_command


class BridgeTests(unittest.TestCase):
    """Verify auto-discovery of jorge-writing-voice and JSON command routing."""

    def test_discovers_default_global_gemini_skill_dir(self) -> None:
        with tempfile.TemporaryDirectory() as tmpdir:
            fake_home = Path(tmpdir)
            skill_dir = fake_home / ".gemini" / "config" / "skills" / "jorge-writing-voice"
            (skill_dir / "scripts").mkdir(parents=True)
            (skill_dir / "SKILL.md").write_text("---\nname: jorge-writing-voice\n---\n", encoding="utf-8")
            (skill_dir / "scripts" / "voice_cli.py").write_text("# stub\n", encoding="utf-8")

            found, state = discover_skill_dir(home=fake_home)
            self.assertEqual(found, skill_dir.resolve())
            self.assertEqual(state, "ready")

    def test_detects_outdated_skill_checkout_and_allows_sync_pull(self) -> None:
        with tempfile.TemporaryDirectory() as tmpdir:
            fake_home = Path(tmpdir)
            skill_dir = fake_home / ".gemini" / "config" / "skills" / "jorge-writing-voice"
            skill_dir.mkdir(parents=True)
            (skill_dir / "SKILL.md").write_text("---\nname: jorge-writing-voice\n---\n", encoding="utf-8")

            status_res = handle_command("status", {}, home=fake_home)
            self.assertFalse(status_res["ok"])
            self.assertIn("--autostash", status_res["error"])

            def fake_git_pull(cmd: list[str]) -> subprocess.CompletedProcess[str]:
                self.assertIn("--autostash", cmd)
                return subprocess.CompletedProcess(cmd, 0, stdout="Already up to date.", stderr="")

            sync_res = handle_command("sync", {"notify": False}, home=fake_home, runner=fake_git_pull)
            self.assertTrue(sync_res["ok"])
            self.assertIn("Updated jorge-writing-voice", sync_res["detail"])

    def test_returns_helpful_error_when_skill_missing(self) -> None:
        with tempfile.TemporaryDirectory() as tmpdir:
            res = handle_command("status", {}, home=Path(tmpdir))
            self.assertFalse(res["ok"])
            self.assertIn("Clone it to", res["error"])

    def test_clipboard_action_reads_wl_paste(self) -> None:
        def fake_runner(cmd: list[str]) -> subprocess.CompletedProcess[str]:
            self.assertEqual(cmd, ["wl-paste", "--no-newline"])
            return subprocess.CompletedProcess(cmd, 0, stdout="Copied sample text", stderr="")

        res = handle_command("clipboard", {}, runner=fake_runner)
        self.assertTrue(res["ok"])
        self.assertEqual(res["text"], "Copied sample text")

    def test_ingest_dispatches_json_payload_without_shell(self) -> None:
        with tempfile.TemporaryDirectory() as tmpdir:
            fake_home = Path(tmpdir)
            skill_dir = fake_home / ".gemini" / "config" / "skills" / "jorge-writing-voice"
            (skill_dir / "scripts").mkdir(parents=True)
            (skill_dir / "SKILL.md").write_text("---\nname: jorge-writing-voice\n---\n", encoding="utf-8")
            (skill_dir / "scripts" / "voice_cli.py").write_text("# stub\n", encoding="utf-8")

            captured_cmds: list[list[str]] = []

            def fake_runner(cmd: list[str]) -> subprocess.CompletedProcess[str]:
                captured_cmds.append(cmd)
                if "voice_cli.py" in " ".join(cmd):
                    return subprocess.CompletedProcess(
                        cmd,
                        0,
                        stdout=json.dumps({
                            "status": "ingested",
                            "register": "professional",
                            "learning_summary": "Learned crisp cold email opener.",
                            "sync_status": "pushed",
                            "total_samples": 1,
                            "unpushed_commits": 0,
                        }),
                        stderr="",
                    )
                return subprocess.CompletedProcess(cmd, 0, stdout="", stderr="")

            res = handle_command(
                "ingest",
                {
                    "final_text": "Hi Sam, quick question about the TypeScript team.",
                    "register": "auto",
                    "notify": False,
                },
                home=fake_home,
                runner=fake_runner,
            )
            self.assertTrue(res["ok"])
            self.assertEqual(res["register"], "professional")
            self.assertEqual(len(captured_cmds), 1)
            self.assertIn("--payload-json", captured_cmds[0])


if __name__ == "__main__":
    unittest.main()
