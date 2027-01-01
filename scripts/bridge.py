#!/usr/bin/env python3
"""Zero-dependency bridge connecting Omarchy Quickshell QML to jorge-writing-voice CLI."""

from datetime import datetime, timedelta
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile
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
        base_home / "Documents" / "projects" / "jorge-writing-voice",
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
    now: datetime | None = None,
) -> dict[str, Any]:
    """Dispatch QML action ('clipboard', 'status', 'history', 'check', 'ingest', 'consolidate', 'sync') and return JSON dict."""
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

    if action == "history":
        return _read_history(skill_dir, params, runner=runner, now=now)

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

    if action == "check":
        return _run_voice_check(skill_dir, params, runner=runner)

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
            "sync_remembro": bool(params.get("sync_remembro", True)),
            "model": model_override,
        }
        cmd = base_cmd + ["ingest", "--payload-json", json.dumps(payload), "--json"]
        res = _invoke_voice_cli(cmd, runner)
        if res.get("ok"):
            reg = res.get("register", "voice")
            summary = res.get("learning_summary", "Sample processed.")
            sync = res.get("sync_status", "")
            rem = res.get("remembro")
            rem_suffix = ""
            if isinstance(rem, dict) and int(rem.get("notes_saved") or 0) > 0:
                saved = int(rem["notes_saved"])
                local_n = int(rem.get("local_only_count") or 0)
                rem_suffix = f" · Remembro +{saved} ({local_n} local)" if local_n > 0 else f" · Remembro +{saved}"
            send_desktop_notification(
                f"Voice Learned [{reg}]",
                f"{summary} ({sync}){rem_suffix}",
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


_VOICE_SUBJECT_RE = re.compile(r"^voice\((?P<scope>[^)]+)\):\s*(?P<rest>.*)$")
_INGEST_REST_RE = re.compile(r"^learn from (?P<slug>\S+)\s+[—-]\s+(?P<summary>.*)$")
_CONSOLIDATE_MODEL_RE = re.compile(r"^\[(?P<model>[^\]]+)\]\s*(?P<summary>.*)$")


def _relative_time(iso_ts: str, now: datetime | None = None) -> str:
    """Format an ISO timestamp into a concise local relative label."""
    if not iso_ts:
        return ""
    try:
        dt_local = datetime.fromisoformat(iso_ts).astimezone()
    except ValueError:
        return ""
    ref = now.astimezone() if now is not None else datetime.now().astimezone()
    delta = ref - dt_local
    seconds = delta.total_seconds()
    if 0 <= seconds < 60:
        return "just now"
    if 0 <= seconds < 3600:
        return f"{int(seconds // 60)} min ago"
    time_str = f"{dt_local.hour % 12 or 12}:{dt_local:%M %p}"
    if dt_local.date() == ref.date():
        return f"today {time_str}"
    if dt_local.date() == (ref.date() - timedelta(days=1)):
        return f"yesterday {time_str}"
    return f"{dt_local:%b} {dt_local.day}"


def _read_corpus_metadata(md_path: Path) -> dict[str, Any]:
    """Parse frontmatter fields and extracted summary from a saved corpus markdown file."""
    info: dict[str, Any] = {
        "note": "",
        "word_count": 0,
        "source": "",
        "analyzed_by": "",
        "summary": "",
    }
    try:
        raw = md_path.read_text(encoding="utf-8")
    except OSError:
        return info

    fm_match = re.match(r"\A---\n([\s\S]*?)\n---\n", raw)
    if fm_match:
        for line in fm_match.group(1).splitlines():
            if ":" not in line:
                continue
            k, v = line.split(":", 1)
            key = k.strip()
            val = v.strip()
            if key == "note":
                if len(val) >= 2 and ((val[0] == '"' and val[-1] == '"') or (val[0] == "'" and val[-1] == "'")):
                    val = val[1:-1]
                info["note"] = val
            elif key == "word_count":
                try:
                    info["word_count"] = int(val)
                except ValueError:
                    pass
            elif key in ("source", "analyzed_by"):
                info[key] = val

    sum_m = re.search(r"^- \*\*Summary:\*\*\s*(.+)$", raw, re.MULTILINE)
    if sum_m:
        info["summary"] = sum_m.group(1).strip()
    return info


def _parse_history_entry(
    chunk: str,
    skill_dir: Path,
    unpushed_hashes: set[str],
    now: datetime | None = None,
) -> dict[str, Any] | None:
    """Parse one git log record chunk into a structured history entry dict."""
    lines = [ln for ln in chunk.splitlines() if ln.strip()]
    if not lines:
        return None
    header_parts = lines[0].split("\x1f", 3)
    if len(header_parts) < 4:
        return None
    full_hash, short_hash, iso_ts, subject = [p.strip() for p in header_parts]
    changed_files = [ln.strip() for ln in lines[1:]]

    entry: dict[str, Any] = {
        "hash": full_hash,
        "short": short_hash,
        "timestamp": iso_ts,
        "when": _relative_time(iso_ts, now=now),
        "kind": "repo",
        "register": "",
        "title": "",
        "summary": subject,
        "note": "",
        "word_count": 0,
        "source": "",
        "analyzed_by": "",
        "model": "",
        "corpus_file": "",
        "pushed": full_hash not in unpushed_hashes,
    }

    voice_m = _VOICE_SUBJECT_RE.match(subject)
    if not voice_m:
        return entry

    scope = voice_m.group("scope").strip()
    rest = voice_m.group("rest").strip()

    if scope == "consolidate":
        entry["kind"] = "consolidate"
        entry["title"] = "Consolidated corpus"
        model_m = _CONSOLIDATE_MODEL_RE.match(rest)
        if model_m:
            entry["model"] = model_m.group("model").strip()
            entry["summary"] = model_m.group("summary").strip()
        else:
            entry["summary"] = rest
        return entry

    entry["kind"] = "ingest"
    entry["register"] = scope
    ingest_m = _INGEST_REST_RE.match(rest)
    if ingest_m:
        entry["title"] = ingest_m.group("slug").strip()
        entry["summary"] = ingest_m.group("summary").strip()
    else:
        entry["summary"] = rest

    prefix = f"corpus/{scope}/"
    for rel_path in changed_files:
        if rel_path.startswith(prefix) and rel_path.endswith(".md"):
            candidate = skill_dir / rel_path
            if candidate.is_file():
                entry["corpus_file"] = rel_path
                meta = _read_corpus_metadata(candidate)
                entry["note"] = meta["note"]
                entry["word_count"] = meta["word_count"]
                entry["source"] = meta["source"]
                entry["analyzed_by"] = meta["analyzed_by"]
                if meta["summary"]:
                    entry["summary"] = meta["summary"]
                break

    return entry


def _read_history(
    skill_dir: Path,
    params: dict[str, Any],
    runner: SubprocessRunner,
    now: datetime | None = None,
) -> dict[str, Any]:
    """Read structured git commit history + corpus file metadata for the skill repository."""
    try:
        raw_limit = int(params.get("limit", 40))
    except (TypeError, ValueError):
        raw_limit = 40
    limit = max(1, min(200, raw_limit))

    rev_res = runner(["git", "-C", str(skill_dir), "rev-list", "@{u}..HEAD"])
    if rev_res.returncode == 0:
        upstream_known = True
        unpushed_hashes = {ln.strip() for ln in (rev_res.stdout or "").splitlines() if ln.strip()}
    else:
        upstream_known = False
        unpushed_hashes = set()

    log_res = runner([
        "git",
        "-C",
        str(skill_dir),
        "log",
        "-n",
        str(limit),
        "--no-merges",
        "--name-only",
        "--pretty=format:%x1e%H%x1f%h%x1f%aI%x1f%s",
    ])
    if log_res.returncode != 0:
        err = (log_res.stderr or log_res.stdout or "git log failed").strip()[:260]
        return {"ok": False, "error": f"Could not read history: {err}"}

    entries: list[dict[str, Any]] = []
    for chunk in (log_res.stdout or "").split("\x1e"):
        if not chunk.strip():
            continue
        parsed = _parse_history_entry(chunk, skill_dir, unpushed_hashes, now=now)
        if parsed is not None:
            entries.append(parsed)

    return {
        "ok": True,
        "entries": entries,
        "unpushed_commits": len(unpushed_hashes),
        "upstream_known": upstream_known,
    }


def _run_voice_check(
    skill_dir: Path,
    params: dict[str, Any],
    runner: SubprocessRunner,
) -> dict[str, Any]:
    """Run check_voice.py --json against pasted text via a temporary markdown file."""
    text = str(params.get("text") or "").strip()
    if not text:
        return {"ok": False, "error": "Paste or type a draft to check first."}

    check_script = skill_dir / "scripts" / "check_voice.py"
    if not check_script.is_file():
        return {"ok": False, "error": f"check_voice.py not found in {skill_dir}/scripts."}

    register = str(params.get("register") or "school").strip().lower()
    if not register or register == "auto":
        register = "school"

    ignore_quotes = bool(params.get("ignore_quotes", register in ("school", "rushed")))
    raw_target = params.get("target_words")
    target_words: int | None = None
    if raw_target is not None and str(raw_target).strip() != "":
        try:
            target_words = int(str(raw_target).strip())
        except ValueError:
            return {"ok": False, "error": "Target words must be a positive integer."}
        if target_words <= 0:
            return {"ok": False, "error": "Target words must be a positive integer."}

    tmp_path: Path | None = None
    try:
        with tempfile.NamedTemporaryFile(
            mode="w",
            suffix=".md",
            prefix="jorge-voice-check-",
            delete=False,
            encoding="utf-8",
        ) as handle:
            handle.write(text)
            tmp_path = Path(handle.name)

        cmd = [sys.executable, str(check_script), str(tmp_path), "--register", register, "--json"]
        if ignore_quotes:
            cmd.append("--ignore-quotes")
        if target_words is not None:
            cmd.extend(["--target-words", str(target_words)])

        completed = runner(cmd)
        stdout = (completed.stdout or "").strip()
        if stdout:
            try:
                parsed = json.loads(stdout)
                if isinstance(parsed, dict) and "passed" in parsed and "metrics" in parsed:
                    return {"ok": True, **parsed}
            except json.JSONDecodeError:
                pass
        err_msg = (completed.stderr or stdout or f"check_voice exited with {completed.returncode}").strip()
        return {"ok": False, "error": err_msg[:350]}
    finally:
        if tmp_path is not None:
            try:
                tmp_path.unlink(missing_ok=True)
            except OSError:
                pass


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
