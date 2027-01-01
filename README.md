# `omarchy-jorge-voice` - Omarchy Quattro Voice Capture & Check Plugin

An **Omarchy 4 (Quattro)** Quickshell bar widget and floating panel (`io.github.jf120.jorge-voice`) built by **Jorge Flores Hammond** for his private [`jorge-writing-voice`](https://github.com/Jf120/jorge-writing-voice) skill.

It sits on your top bar and lets you do three things in seconds: **save** writing you wrote (0 tokens), **check** a draft before turning it in (0 tokens), and **review** your git-backed activity history.

---

## The 3 Tabs (Plain-English Overview)

### 1. Capture
- **My Raw Writing:** Paste something you wrote from scratch (school post, email, note, blessing, poem). It saves locally in `corpus/<register>/` using 0 AI tokens and updates your authentic sentence-length baseline.
- **AI Draft -> My Edit:** Paste what the AI originally wrote alongside your edited version. It mines the AI words you cut and saves the diff without polluting your authentic sentence-length numbers.
- **Auto or Manual Register:** Leave on `auto` to classify locally, or click a register pill yourself.
- **Buttons:**
  - `Learn & Sync` (`Ctrl+Enter`) -> Saves locally, runs unit tests, commits, pushes to GitHub (queues cleanly if offline), and extracts pertinent personal/project details to Remembro using the lightest `agy` model (when `syncRemembro` is enabled).
  - **Remembro auto-sync (`syncRemembro`, default `true`):** Sends enduring facts, decisions, thoughts, and project updates from your final text (never `ai_draft`) to your private Remembro vault via `remembro mcp`. Sensitive health, financial, legal/immigration, and `ceremonial` reflections are automatically routed to `local_only: true` (git-ignored `local/`). Toggle it off anytime in plugin settings for pure 0-token captures.
  - `Consolidate` -> Runs one batch pass on the lightest `agy` model across up to 20 of your newest samples balanced across registers (including compact summaries of AI sentences you cut).
  - `Sync Git` -> Rebases and pushes any queued offline commits (and updates older checkouts automatically).

### 2. Check (0-Token Draft Checker)
- Paste a Canvas discussion post, essay section, or email (or hit `Paste Clipboard`).
- Pick the register (`school`, `rushed`, `professional`, `spoken`, `casual`, `poetry`, `ceremonial`).
- `Ignore Quotes` automatically turns on for `school` and `rushed` so blockquotes, inline quotes, metadata lines (`Author:`, `Course:`), and `References` / `Works Cited` don't cause false warnings.
- Optional `Target words` box checks you're within +/-15% (min 15 words).
- Hit `Check Voice` (or `Ctrl+Enter`) to see a quick **PASS / WARNINGS FOUND** card with word count, sentence lengths, real contractions (ignoring possessives), em-dashes, `[!]` warnings, and `[~]` notes (like raw filenames or stiff multi-section drafts).

### 3. History
- Shows your git-backed timeline of saved samples, consolidations, and repo updates with context notes, word counts, relative timestamps, and `synced` / `local only` status. Click any card to expand it.

---

## How It Connects Under the Hood

```text
BarWidget.qml / Panel.qml (Omarchy Quickshell UI)
  -> scripts/bridge.py (zero-dependency Python router)
       -> jorge-writing-voice/scripts/voice_cli.py   (status, ingest, consolidate, sync)
       -> jorge-writing-voice/scripts/check_voice.py (0-token local linting)
       -> wl-paste                                   (Wayland clipboard)
       -> notify-send                                (desktop notifications)
```

- **Auto-discovery order:** Checks `skillDir` setting -> `$JORGE_VOICE_DIR` -> `~/.gemini/config/skills/jorge-writing-voice` -> `~/.gemini/antigravity-cli/skills/jorge-writing-voice` -> `~/.gemini/skills/jorge-writing-voice` -> `~/Documents/projects/jorge-writing-voice` -> `~/jorge-writing-voice`.
- **Single source of truth:** Recommended setup is keeping the repo at `~/Documents/projects/jorge-writing-voice` and symlinking `~/.gemini/config/skills/jorge-writing-voice` to it so Antigravity, `agy`, and this bar widget always share one folder.
- **Error visibility:** Both `actionProc` (Capture/Consolidate/Sync) and `checkProc` (Check Voice) capture `stderr` so if a Python command crashes without returning JSON, the panel banner shows the real error instead of silently resetting.
- **Dual Theme Engine:** Uses Omarchy's native dynamic theme by default, plus a `Theme` toggle for **JAFC Neo-Brutalist Tactile Minimal** (`NB Dark` / `NB Light`).

---

## Prerequisites

1. Clone `jorge-writing-voice` and symlink it into `~/.gemini/config/skills/jorge-writing-voice`:
   ```sh
   git clone https://github.com/Jf120/jorge-writing-voice.git ~/Documents/projects/jorge-writing-voice
   mkdir -p ~/.gemini/config/skills
   ln -s ~/Documents/projects/jorge-writing-voice ~/.gemini/config/skills/jorge-writing-voice
   ```
2. Make sure `python3`, `wl-clipboard` (`wl-paste`), and `agy` (Antigravity CLI, only needed for **Consolidate**) are installed.

---

## Install on Omarchy Quattro

```sh
omarchy plugin add https://github.com/Jf120/omarchy-jorge-voice.git --enable
```

Move the widget anywhere on your bar if you want:
```sh
omarchy bar move io.github.jf120.jorge-voice --section right
```

---

## Optional Hyprland Global Shortcut

Bind a key in `~/.config/hypr/bindings.conf` to open the panel from anywhere:

```ini
bindd = SUPER SHIFT, V, Jorge Voice Capture, exec, omarchy-shell shell summon io.github.jf120.jorge-voice '{}'
```

Inside the panel:
- Press **`Paste Clipboard`** and **`Ctrl+Enter`** to run `Learn & Sync` (Capture tab) or `Check Voice` (Check tab).
- Press **`Escape`** to close the panel.

---

## Update, Test & Remove

```sh
# Pull latest plugin updates
omarchy plugin update io.github.jf120.jorge-voice

# Validate locally & run Python bridge unit tests
omarchy plugin validate ~/.config/omarchy/plugins/io.github.jf120.jorge-voice
python3 -m unittest discover -s ~/.config/omarchy/plugins/io.github.jf120.jorge-voice/scripts -p "test_*.py" -v

# Remove plugin
omarchy plugin remove io.github.jf120.jorge-voice
```

---

## License

MIT
