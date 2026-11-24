#!/usr/bin/env python3
"""Zero-dependency bridge connecting Omarchy Quickshell QML to jorge-writing-voice CLI."""

import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
from typing import Any, Callable

SubprocessRunner = Callable[[list[str]], subprocess.CompletedProcess[str]]


def default_runner(cmd: list[str]) -> subprocess.CompletedProcess[str]:
    """Execute a subprocess safely without invoking a shell."""
    return subprocess.run(cmd, capture_output=True, text=True, check=False)


def candidate_skill_dirs(custom_dir: str = "", home: Path | None = None) -> list[Path]:
    """Return ordered search locations for the private jorge-writing-voice checkout."""
    base_home = home or Path.home()
    candidates: list[Path] = []
    if custom_dir.strip():
        candidates.append(Path(custom_dir.strip()).expanduser())
    env_dir = os.environ.get("JORGE_VOICE_DIR", "").strip()
    if env_dir:
        candidates.append(Path(env_dir).expanduser())
    candidates.extend([
        base_home / ".gemini" / "config" / "skills" / "jorge-writing-voice",
        base_home / ".gemini" / "antigravity-cli" / "skills" / "jorge-writing-voice",
        base_home / ".gemini" / "skills" / "jorge-writing-voice",
        base_home / "jorge-writing-voice",
        base_home / "Jf120" / "jorge-writing-voice",
    ])
    return candidates


def discover_skill_dir(custom_dir: str = "", home: Path | None = None) -> tuple[Path | None, str]:
    """Locate jorge-writing-voice and return (path, state: 'ready' | 'outdated' | 'missing')."""
    outdated_match: Path | None = None
    for folder in candidate_skill_dirs(custom_dir=custom_dir, home=home):
        if (folder / "SKILL.md").is_file():
            if (folder / "scripts" / "voice_cli.py").is_file():
                return folder.resolve(), "ready"
            if outdated_match is None:
                outdated_match = folder.resolve()
    if outdated_match is not None:
        return outdated_match, "outdated"
    return None, "missing"


def send_desktop_notification(
    title: str,
    body: str,
    enabled: bool = True,
    runner: SubprocessRunner = default_runner,
) -> None:
    """Send a non-blocking Wayland desktop notification when notify-send is available."""
    if not enabled or shutil.which("notify-send") is None:
        return
    runner(["notify-send", "-a", "Jorge Writing Voice", title, body])


def handle_command(
    action: str,
    params: dict[str, Any],
    home: Path | None = None,
    runner: SubprocessRunner = default_runner,
) -> dict[str, Any]:
    """Dispatch QML action ('clipboard', 'status', 'ingest', 'consolidate', 'sync') and return JSON dict."""
    if action == "clipboard":
        return _read_clipboard(runner)

    custom_dir = str(params.get("skill_dir") or "")
    notify = bool(params.get("notify", True))
    skill_dir, state = discover_skill_dir(custom_dir=custom_dir, home=home)

    if state == "missing" or skill_dir is None:
        return {
            "ok": False,
            "error": (
                "Could not find jorge-writing-voice. Clone it to "
                "~/.gemini/config/skills/jorge-writing-voice or set skillDir in plugin settings."
            ),
        }

    if state == "outdated":
        if action == "sync":
            return _pull_outdated_skill_repo(skill_dir, notify=notify, runner=runner)
        return {
            "ok": False,
            "error": (
                f"jorge-writing-voice at {skill_dir} needs updating (missing scripts/voice_cli.py). "
                f"Click 'Sync Git' above or run: git -C {skill_dir} pull --rebase --autostash"
            ),
        }

    cli_script = str(skill_dir / "scripts" / "voice_cli.py")
    base_cmd = [sys.executable, cli_script, "--repo-root", str(skill_dir)]
    model_override = str(params.get("model") or "").strip()

    if action == "status":
        extra_model = ["--model", model_override] if model_override else []
        return _invoke_voice_cli(base_cmd + ["status", "--json"] + extra_model, runner)

    if action == "ingest":
        payload = {
            "final_text": str(params.get("final_text") or ""),
            "ai_draft": str(params.get("ai_draft") or ""),
            "register": str(params.get("register") or "auto"),
            "note": str(params.get("note") or ""),
            "auto_push": bool(params.get("auto_push", True)),
            "use_agy": bool(params.get("use_agy", False)),
            "model": model_override,
        }
        cmd = base_cmd + ["ingest", "--payload-json", json.dumps(payload), "--json"]
        res = _invoke_voice_cli(cmd, runner)
        if res.get("ok"):
            reg = res.get("register", "voice")
            summary = res.get("learning_summary", "Sample processed.")
            sync = res.get("sync_status", "")
            send_desktop_notification(
                f"Voice Learned [{reg}]",
                f"{summary} ({sync})",
                enabled=notify,
                runner=runner,
            )
        return res

    if action == "consolidate":
        auto_push = bool(params.get("auto_push", True))
        extra = ([] if auto_push else ["--no-push"]) + (["--model", model_override] if model_override else [])
        res = _invoke_voice_cli(base_cmd + ["consolidate", "--json"] + extra, runner)
        if res.get("ok"):
            send_desktop_notification(
                "Voice Corpus Consolidated",
                str(res.get("summary", "Updated voice references.")),
                enabled=notify,
                runner=runner,
            )
        return res

    if action == "sync":
        res = _invoke_voice_cli(base_cmd + ["sync", "--json"], runner)
        if res.get("ok"):
            send_desktop_notification(
                "Voice Repo Synced",
                str(res.get("detail", "Pushed commits to GitHub.")),
                enabled=notify,
                runner=runner,
            )
        return res

    return {"ok": False, "error": f"Unknown bridge action: '{action}'"}


def _pull_outdated_skill_repo(
    skill_dir: Path,
    notify: bool,
    runner: SubprocessRunner,
) -> dict[str, Any]:
    """Upgrade an older checkout of jorge-writing-voice via git pull --rebase --autostash."""
    pull = runner(["git", "-C", str(skill_dir), "pull", "--rebase", "--autostash", "origin", "main"])
    if pull.returncode != 0:
        runner(["git", "-C", str(skill_dir), "rebase", "--abort"])
        err = (pull.stderr or pull.stdout or "git pull failed").strip()[:260]
        return {
            "ok": False,
            "error": f"Auto-update failed ({err}). Check `git -C {skill_dir} status`.",
        }
    send_desktop_notification(
        "Jorge Writing Voice Updated",
        f"Pulled latest skill engine in {skill_dir}.",
        enabled=notify,
        runner=runner,
    )
    return {
        "ok": True,
        "detail": "Updated jorge-writing-voice to latest main! Ready to capture samples.",
        "unpushed_commits": 0,
    }


def _read_clipboard(runner: SubprocessRunner) -> dict[str, Any]:
    res = runner(["wl-paste", "--no-newline"])
    if res.returncode != 0:
        err = (res.stderr or "").strip() or "Clipboard is empty or wl-paste is unavailable."
        return {"ok": False, "text": "", "error": err}
    return {"ok": True, "text": res.stdout}


def _invoke_voice_cli(cmd: list[str], runner: SubprocessRunner) -> dict[str, Any]:
    completed = runner(cmd)
    stdout = (completed.stdout or "").strip()
    if stdout:
        try:
            parsed = json.loads(stdout)
            if isinstance(parsed, dict):
                parsed.setdefault("ok", completed.returncode == 0)
                return parsed
        except json.JSONDecodeError:
            pass
    err_msg = (completed.stderr or stdout or f"voice_cli exited with {completed.returncode}").strip()
    return {"ok": False, "error": err_msg[:350]}


def main(argv: list[str] | None = None) -> int:
    """Parse argv (`bridge.py <action> [json_params]`) and print single JSON envelope."""
    args = argv if argv is not None else sys.argv[1:]
    if not args:
        print(json.dumps({"ok": False, "error": "Missing action argument."}))
        return 1
    action = args[0].strip().lower()
    raw_params = args[1] if len(args) > 1 and args[1].strip() else "{}"
    try:
        params = json.loads(raw_params)
    except json.JSONDecodeError as exc:
        print(json.dumps({"ok": False, "error": f"Invalid JSON params: {exc}"}))
        return 1
    result = handle_command(action, params if isinstance(params, dict) else {})
    print(json.dumps(result))
    return 0 if result.get("ok", False) else 1


if __name__ == "__main__":
    sys.exit(main())
