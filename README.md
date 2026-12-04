# `omarchy-jorge-voice` — Omarchy Quattro Voice-Capture Plugin

An **Omarchy 4 (Quattro)** Quickshell bar widget and floating keyboard panel (`io.github.jf120.jorge-voice`) that captures your writing samples and `"AI Draft → My Edit"` diffs directly from your Wayland clipboard, distills voice habits via **Antigravity CLI (`agy`)**, validates unit tests, and syncs updates to your private [`jorge-writing-voice`](https://github.com/Jf120/jorge-writing-voice) skill repository.

---

## Features

- **Two Capture Modes:**
  - **`My Raw Writing`** — Paste emails, essays, talks, reflections, notes, or poems you wrote from scratch (updates both objective corpus statistics and curated examples).
  - **`AI Draft → My Edit`** — Paste the original AI draft alongside your edited final version so `agy` mines the exact AI buzzwords/clichés you deleted without polluting your authentic sentence-length baseline.
- **Auto or Manual Register Routing:** Leave on `auto` for `agy` to classify (`school`, `rushed`, `professional`, `spoken`, `casual`, `poetry`, `ceremonial`), or pick one with a click.
- **Dual Theme Engine:** Defaults to **Omarchy's native dynamic theme tokens** (`qs.Commons.Color` / `Style`) so switching your desktop theme updates the widget automatically, plus a 1-click **`Theme`** toggle inside the panel for **JAFC Neo-Brutalist Tactile Minimal** (`NB Dark` / `NB Light`).
- **History View:** Git-backed timeline tab inside the panel showing captured samples, consolidations, context notes, word counts, relative timestamps, and `synced` / `local only` status.
- **Sticky Timestamped Status Banner & Live Word Count:** Keeps your latest action result (with timestamp) visible without being overwritten by background status refreshes, and displays a live word count while writing or pasting.
- **Offline-Resilient Git Sync:** Runs unit tests before committing, rebases & pushes to `origin/main`, and displays an `↑N` badge on your top bar if offline commits are waiting to sync.

---

## Prerequisites

1. Clone your private `jorge-writing-voice` skill globally on your Omarchy machine:
   ```sh
   mkdir -p ~/.gemini/config/skills
   git clone https://github.com/Jf120/jorge-writing-voice.git ~/.gemini/config/skills/jorge-writing-voice
   ```
2. Ensure `python3`, `wl-clipboard` (`wl-paste`), and `agy` (Antigravity CLI, pre-wired on Omarchy) are installed and signed in.

---

## Install on Omarchy Quattro

```sh
omarchy plugin add https://github.com/Jf120/omarchy-jorge-voice.git --enable
```

Move the widget anywhere on your bar if desired:
```sh
omarchy bar move io.github.jf120.jorge-voice --section right
```

---

## Optional Hyprland Global Shortcut

Bind a key in `~/.config/hypr/bindings.conf` to summon the panel from anywhere without touching the mouse:

```ini
bindd = SUPER SHIFT, V, Jorge Voice Capture, exec, omarchy-shell shell summon io.github.jf120.jorge-voice '{}'
```

Inside the panel:
- Press **`Paste Clipboard`** (or paste directly) and hit **`Ctrl+Enter`** to run `Learn & Sync`.
- Press **`Escape`** to close the panel.

---

## Update & Remove

```sh
# Pull latest plugin updates
omarchy plugin update io.github.jf120.jorge-voice

# Validate locally & run Python bridge unit tests
omarchy plugin validate ~/.config/omarchy/plugins/io.github.jf120.jorge-voice
python3 -m unittest discover -s ~/.config/omarchy/plugins/io.github.jf120.jorge-voice/scripts -v

# Remove plugin
omarchy plugin remove io.github.jf120.jorge-voice
```

---

## License

MIT
