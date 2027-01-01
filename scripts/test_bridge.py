"""Unit tests for Omarchy bridge.py skill discovery and command dispatch."""

from datetime import datetime, timezone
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

    def test_discovers_documents_projects_skill_dir(self) -> None:
        with tempfile.TemporaryDirectory() as tmpdir:
            fake_home = Path(tmpdir)
            skill_dir = fake_home / "Documents" / "projects" / "jorge-writing-voice"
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

    def test_history_parses_consolidate_ingest_and_repo_commits(self) -> None:
        with tempfile.TemporaryDirectory() as tmpdir:
            fake_home = Path(tmpdir)
            skill_dir = fake_home / ".gemini" / "config" / "skills" / "jorge-writing-voice"
            corpus_casual = skill_dir / "corpus" / "casual"
            (skill_dir / "scripts").mkdir(parents=True)
            corpus_casual.mkdir(parents=True)
            (skill_dir / "SKILL.md").write_text("---\nname: jorge-writing-voice\n---\n", encoding="utf-8")
            (skill_dir / "scripts" / "voice_cli.py").write_text("# stub\n", encoding="utf-8")

            sample_rel = "corpus/casual/2026-12-04-eng301-reply-abc123.md"
            (skill_dir / sample_rel).write_text(
                "---\n"
                "id: 2026-12-04-eng301-reply-abc123\n"
                "register: casual\n"
                "source: ai_edited\n"
                "word_count: 70\n"
                "analyzed_by: local_zero_token\n"
                'note: "ENG301 reply"\n'
                "---\n\n"
                "## Extracted Learnings\n\n"
                "- **Summary:** Saved 70-word casual (ai_edited) sample (0 tokens).\n",
                encoding="utf-8",
            )

            cons_hash = "1111111111111111111111111111111111111111"
            ingest_hash = "2222222222222222222222222222222222222222"
            docs_hash = "3333333333333333333333333333333333333333"

            canned_log = (
                f"\x1e{cons_hash}\x1f1111111\x1f2026-12-04T21:10:00+00:00\x1f"
                "voice(consolidate): [gemini-4-hydrogen-low] Audited 12 writing samples across casual\n"
                "references/voice-profile.md\n"
                f"\x1e{ingest_hash}\x1f2222222\x1f2026-12-04T20:45:00+00:00\x1f"
                "voice(casual): learn from eng301-reply — Saved 70-word casual (ai_edited) samp\n"
                f"{sample_rel}\n"
                f"\x1e{docs_hash}\x1f3333333\x1f2026-12-03T18:00:00+00:00\x1f"
                "docs(school): add natural framing rules\n"
                "references/register-guides.md\n"
            )

            def fake_runner(cmd: list[str]) -> subprocess.CompletedProcess[str]:
                if "rev-list" in cmd:
                    return subprocess.CompletedProcess(cmd, 0, stdout=f"{ingest_hash}\n", stderr="")
                if "log" in cmd:
                    return subprocess.CompletedProcess(cmd, 0, stdout=canned_log, stderr="")
                return subprocess.CompletedProcess(cmd, 1, stdout="", stderr="unexpected")

            fixed_now = datetime(2026, 12, 4, 21, 15, 0, tzinfo=timezone.utc)
            res = handle_command("history", {"limit": 10}, home=fake_home, runner=fake_runner, now=fixed_now)
            self.assertTrue(res["ok"])
            self.assertTrue(res["upstream_known"])
            self.assertEqual(res["unpushed_commits"], 1)
            entries = res["entries"]
            self.assertEqual(len(entries), 3)

            self.assertEqual(entries[0]["kind"], "consolidate")
            self.assertEqual(entries[0]["model"], "gemini-4-hydrogen-low")
            self.assertEqual(entries[0]["title"], "Consolidated corpus")
            self.assertTrue(entries[0]["pushed"])
            self.assertTrue(entries[0]["when"])

            self.assertEqual(entries[1]["kind"], "ingest")
            self.assertEqual(entries[1]["register"], "casual")
            self.assertEqual(entries[1]["note"], "ENG301 reply")
            self.assertEqual(entries[1]["word_count"], 70)
            self.assertEqual(entries[1]["source"], "ai_edited")
            self.assertEqual(entries[1]["summary"], "Saved 70-word casual (ai_edited) sample (0 tokens).")
            self.assertEqual(entries[1]["corpus_file"], sample_rel)
            self.assertFalse(entries[1]["pushed"])
            self.assertTrue(entries[1]["when"])

            self.assertEqual(entries[2]["kind"], "repo")
            self.assertEqual(entries[2]["summary"], "docs(school): add natural framing rules")
            self.assertTrue(entries[2]["pushed"])
            self.assertTrue(entries[2]["when"])

    def test_check_action_runs_check_voice_and_returns_warnings_as_ok_true(self) -> None:
        with tempfile.TemporaryDirectory() as tmpdir:
            fake_home = Path(tmpdir)
            skill_dir = fake_home / ".gemini" / "config" / "skills" / "jorge-writing-voice"
            (skill_dir / "scripts").mkdir(parents=True)
            (skill_dir / "SKILL.md").write_text("---\nname: jorge-writing-voice\n---\n", encoding="utf-8")
            (skill_dir / "scripts" / "voice_cli.py").write_text("# stub\n", encoding="utf-8")
            (skill_dir / "scripts" / "check_voice.py").write_text("# stub\n", encoding="utf-8")

            captured_cmd: list[str] = []
            seen_tmp_path: Path | None = None

            def fake_runner(cmd: list[str]) -> subprocess.CompletedProcess[str]:
                nonlocal captured_cmd, seen_tmp_path
                captured_cmd = cmd
                seen_tmp_path = Path(cmd[2])
                self.assertTrue(seen_tmp_path.is_file())
                payload = {
                    "register": "school",
                    "passed": False,
                    "metrics": {
                        "word_count": 10,
                        "sentence_count": 1,
                        "avg_sentence_words": 10.0,
                        "median_sentence_words": 10.0,
                        "contraction_count": 0,
                        "question_count": 0,
                        "parenthetical_count": 0,
                        "ai_buzzwords": ["delve"],
                        "em_dash_count": 0,
                    },
                    "warnings": ["Avoid AI/over-formal words/phrases: delve"],
                    "notes": [],
                }
                return subprocess.CompletedProcess(cmd, 1, stdout=json.dumps(payload), stderr="")

            res = handle_command(
                "check",
                {
                    "text": "Moreover, we should delve into this topic right now.",
                    "register": "school",
                    "ignore_quotes": True,
                    "target_words": 200,
                },
                home=fake_home,
                runner=fake_runner,
            )
            self.assertTrue(res["ok"])
            self.assertFalse(res["passed"])
            self.assertEqual(res["warnings"], ["Avoid AI/over-formal words/phrases: delve"])
            self.assertIn("check_voice.py", captured_cmd[1])
            self.assertIn("--register", captured_cmd)
            self.assertIn("school", captured_cmd)
            self.assertIn("--json", captured_cmd)
            self.assertIn("--ignore-quotes", captured_cmd)
            self.assertIn("--target-words", captured_cmd)
            self.assertIn("200", captured_cmd)
            self.assertIsNotNone(seen_tmp_path)
            assert seen_tmp_path is not None
            self.assertFalse(seen_tmp_path.exists())

    def test_check_action_rejects_empty_text(self) -> None:
        with tempfile.TemporaryDirectory() as tmpdir:
            fake_home = Path(tmpdir)
            skill_dir = fake_home / ".gemini" / "config" / "skills" / "jorge-writing-voice"
            (skill_dir / "scripts").mkdir(parents=True)
            (skill_dir / "SKILL.md").write_text("---\nname: jorge-writing-voice\n---\n", encoding="utf-8")
            (skill_dir / "scripts" / "voice_cli.py").write_text("# stub\n", encoding="utf-8")
            (skill_dir / "scripts" / "check_voice.py").write_text("# stub\n", encoding="utf-8")

            res = handle_command("check", {"text": "   "}, home=fake_home)
            self.assertFalse(res["ok"])
            self.assertIn("Paste or type a draft", res["error"])

    def test_ingest_forwards_sync_remembro_and_notifies_saved_count(self) -> None:
        with tempfile.TemporaryDirectory() as tmpdir:
            fake_home = Path(tmpdir)
            skill_dir = fake_home / ".gemini" / "config" / "skills" / "jorge-writing-voice"
            (skill_dir / "scripts").mkdir(parents=True)
            (skill_dir / "SKILL.md").write_text("---\nname: jorge-writing-voice\n---\n", encoding="utf-8")
            (skill_dir / "scripts" / "voice_cli.py").write_text("# stub\n", encoding="utf-8")

            captured_payloads: list[dict[str, object]] = []
            notify_cmds: list[list[str]] = []

            def fake_runner(cmd: list[str]) -> subprocess.CompletedProcess[str]:
                if cmd[0] == "notify-send":
                    notify_cmds.append(cmd)
                    return subprocess.CompletedProcess(cmd, 0, stdout="", stderr="")
                idx = cmd.index("--payload-json")
                captured_payloads.append(json.loads(cmd[idx + 1]))
                return subprocess.CompletedProcess(
                    cmd,
                    0,
                    stdout=json.dumps({
                        "status": "ingested",
                        "register": "casual",
                        "learning_summary": "Saved casual reflection.",
                        "sync_status": "pushed",
                        "total_samples": 2,
                        "unpushed_commits": 0,
                        "remembro": {
                            "status": "saved",
                            "notes_saved": 2,
                            "local_only_count": 1,
                        },
                    }),
                    stderr="",
                )

            from unittest.mock import patch

            with patch("bridge.shutil.which", return_value="/usr/bin/notify-send"):
                res_default = handle_command(
                    "ingest",
                    {"final_text": "Thinking about my next project and doctor visit.", "notify": True},
                    home=fake_home,
                    runner=fake_runner,
                )
                res_off = handle_command(
                    "ingest",
                    {"final_text": "Quick note with sync disabled.", "sync_remembro": False, "notify": False},
                    home=fake_home,
                    runner=fake_runner,
                )

            self.assertTrue(res_default["ok"])
            self.assertTrue(res_off["ok"])
            self.assertTrue(captured_payloads[0]["sync_remembro"])
            self.assertFalse(captured_payloads[1]["sync_remembro"])
            self.assertEqual(len(notify_cmds), 1)
            self.assertIn("Remembro +2 (1 local)", notify_cmds[0][-1])


if __name__ == "__main__":
    unittest.main()
