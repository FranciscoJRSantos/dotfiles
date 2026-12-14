# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Repository Overview

Personal dotfiles managed with **GNU Stow**. Each top-level directory is a stow package that maps to `~/.config/{app}/` (or `~/` for git).

**`fedora-files` is the live branch** and the only one that is maintained. It runs Hyprland with the Noctalia shell on Fedora. `main` (Sway, Alacritty, Rofi, Waybar) and `arch-files` (Arch + Waybar/Mako/Fuzzel) are archival history of earlier setups; do not clean or update them. Removed configs stay recoverable from those branches and from earlier `fedora-files` commits.

Packages on this branch: `backups`, `bin`, `doom`, `fish`, `ghostty`, `git`, `hyprland`, `hyprmoncfg`, `hyprwhspr`, `kanata`, `mise`, `noctalia`, `nvim`, `portals`, `speechd`, `systemd`, `vscode`.

## Stow Layout

Each directory follows the pattern `{package}/.config/{app}/...` so that `stow -R -t $HOME {package}` creates the correct symlinks. `{app}` is the target directory name, which is not always the package name: `hyprland` maps to `.config/hypr`, `portals` to `.config/xdg-desktop-portal` and `vscode` to `.config/Code/User`. The `git/` package is an exception — it places `.gitconfig` directly in `$HOME` and the global ignore list at `.config/git/ignore` (the path Git actually reads; `~/.gitignore` is not read).

When adding a new config, mirror the target filesystem path inside a new top-level directory.

```bash
stow -n -v -R -t $HOME {package}   # dry run first
stow -R -t $HOME {package}         # restow
stow -D -t $HOME {package}         # unstow
```

There is no setup script or package list on this branch; Fedora setup is manual.

## What Is Tracked

Rule: a config stays only if the live Hyprland config, the shell config, or a binary that is launched references it. Installed alone is not enough.

- **Editors:** Doom Emacs (`doom/`) is the main editor and is launched by Hyprland (`emacsclient`); Neovim (`nvim/`, minimal vim.pack + mini.nvim) is `$EDITOR` for terminal and git use; VS Code (`vscode/`) is used for Jupyter notebooks.
- **Desktop:** Hyprland (`hyprland/`) with the Noctalia v5 shell, which provides the bar, launcher, clipboard, notifications and lock screen through `noctalia msg ...`. Terminal is Ghostty (`ghostty/`). `portals/` sets the xdg-desktop-portal backends.
- **Shell and tools:** Fish (`fish/`), `mise/` (all development tools, see below), `git/`.
- **Theme:** Catppuccin (Mocha dark / Latte light) in Ghostty, Doom, VS Code and Noctalia.

## Hyprland

- `hyprland.lua` is the Lua config and must stay **self-contained**: it may not `require` a module that is not tracked. The Noctalia-generated `~/.config/hypr/noctalia/noctalia-colors.lua` (not tracked) is loaded with `pcall` so a missing file only means default borders.
- Monitor layout is owned by **hyprmoncfg**, not by `hyprland.lua`. Profiles are hardware-keyed JSON in `hyprmoncfg/.config/hyprmoncfg/profiles/` (stow package `hyprmoncfg`); `hyprmoncfgd` (systemd unit in the `systemd` package, bound to `hyprland-session.target`) applies the best match on hotplug and lid changes. hyprmoncfg writes `~/.config/hypr/hyprmoncfg-monitors.lua` and loads it last from `hyprland.lua`; that generated file is **not tracked**. Unknown displays are extended to the right of the matching profile, so a new projector works without config. Capture a setup with `hyprmoncfg save <name>` or arrange it in `hyprmoncfg` (TUI). Committed profiles are `home`, `mobile` and `office` (laptop panel off, ASUS PA278QV above, LG ULTRAGEAR widescreen below).
- `hyprland.lua` keeps only the catch-all `monitor` rule (covers the instant before the generated file loads) and the workspace-move binds. Do not reintroduce per-output monitor rules there: anything loaded after `hyprmoncfg-monitors.lua` overrides the applied profile, and `hyprmoncfg doctor` reports that.
- `hypr/scripts/power-policy.sh` holds the docked/undocked policy: the lid switch calls it with `on` (docked: no-op; undocked: lock and suspend), and the Noctalia idle behavior calls it with `idle` at 15 min (docked: no-op; undocked: suspend, the screen is already locked). **Docked means AC online and the lid closed** — never monitor presence, because the home OLED disconnects when it powers off. `--dry-run` reports the decision, and `POWER_POLICY_AC_ONLINE` / `POWER_POLICY_LID_STATE` override the readings for testing.
- The lid switch bind no longer touches the layout: hyprmoncfgd reads lid state via UPower and forces the internal panel off when docked with an external output showing a picture.
- Validate a config with `Hyprland --verify-config -c <file>`, but run it with a private runtime dir: `env -u HYPRLAND_INSTANCE_SIGNATURE -u WAYLAND_DISPLAY XDG_RUNTIME_DIR=$(mktemp -d) Hyprland --verify-config -c <file>` (the dir must be mode 700). Inside a live session it otherwise cannot bind its IPC socket and never evaluates the config. Success prints `config ok`.
- `~/.config/hypr/hyprland.lua` is a symlink to the repo file and Hyprland may auto-reload when it changes.

## Noctalia

- Noctalia builds its config from every `*.toml` in `~/.config/noctalia/` (tracked: `noctalia/.config/noctalia/config.toml`) and then the Settings UI's `~/.local/state/noctalia/settings.toml` on top. The state file overrides the tracked one. `~/.config/noctalia` is a directory-level symlink to the repo directory, so any `*.toml` added there is live immediately.
- `config.toml` is a pruned baseline from `noctalia config export`. To refresh it after changing settings in the UI, re-export and drop the machine-specific tables: `lockscreen_widgets` (per-monitor pixel layout), `wallpaper` (the daily wallpaper path changes) and `location`. Check it with `noctalia config validate <file>`.
- Never track anything under `~/.local/state/noctalia/` (clipboard history, notification history, credential-migration state).

## Session Units

Session processes are systemd user units in `systemd/`, enabled with
`WantedBy=hyprland-session.target` and started with the session (at boot with
autologin, otherwise at login): `noctalia.service`, `emacs.service`,
`nm-applet.service` and `1password.service`. `piper-tts.service` and
`kanata.service` are the exceptions — they are background services on
`default.target`.

This session does **not** start `xdg-desktop-autostart.target`, so entries in
`~/.config/autostart` (including the one 1Password writes itself) do nothing.
Add a tracked unit under `systemd/`, `stow -R systemd`, then
`systemctl --user enable <unit>`; the enable symlink lives in
`~/.config/systemd/user/hyprland-session.target.wants/` and is not tracked.

## Keyboard

Home-row mods are done here, not in UHK Agent: firmware mod-taps and OS
mod-taps stack into double-modifier garbage. The UHK keeps layout/nav layers;
kanata owns `a s d f / j k l ;` only.

- `kanata/.config/kanata/kanata.kbd` is the config; `kanata.service` (in
  `systemd/`) runs it on `default.target` as the normal user. Three untracked
  host steps are required, because Fedora's `/dev/uinput` is `root:root 0600`
  and the module is not loaded at boot:
  `usermod -aG input $USER` (then a full re-login — a `systemctl --user`
  reexec does not pick up new groups), `/etc/modules-load.d/uinput.conf`
  containing `uinput`, and a udev rule
  `KERNEL=="uinput", GROUP="input", MODE="0660"`. hyprwhspr ships that same
  rule as `99-hyprwhspr-uinput.rules`; without the module entry the device
  never appears at boot and kanata dies with `Permission denied (os error 13)`
  in a restart loop.
- `tap-hold-release-keys` with explicit per-hand key lists is what keeps
  typing safe: a same-hand key during a hold resolves as a tap, an
  opposite-hand press+release resolves the modifier early. The lists must
  cover every key used while typing or the protection has holes.
- Terra ships kanata 1.11.0. `defhands`, `tap-hold-opposite-hand` and the
  `tap-hold-require-prior-idle` defcfg option are 1.12+ and will fail
  `--check` on this version.
- Validate before restarting: `kanata --check -c ~/.config/kanata/kanata.kbd`,
  then `systemctl --user restart kanata`. A dead kanata releases the grabbed
  devices, so losing it costs the mods, not the keyboard.

## Speech

- **Read-aloud:** `speechd/.local/bin/speechd` (stow package `speechd`) speaks the
  PRIMARY selection (clipboard as fallback) with Piper. It strips markdown, ANSI
  escapes, box drawing and fenced code, splits the text into sentence chunks and
  streams them, so audio starts after the first sentence instead of after the
  whole selection. Bound to `Super+R` (`speechd speak`) and `Super+Shift+R`
  (`speechd stop`) in `hyprland.lua` with an absolute path, because
  `~/.local/bin` is not guaranteed on Hyprland's PATH. A new read stops the
  previous one (`flock` + pid file), the first preflights Piper with a 200 ms
  timeout, a 20k-character selection is truncated with a notification, chunks are
  separated by 200 ms, and every failure raises a notification. Config lives in
  `speechd/.config/speechd/config.json`; `speechd status` reports backend health
  and `speechd serve` exposes `POST /speak` and `GET /status` on `127.0.0.1:5005`
  (`speechd.service`).
- **Piper server:** `systemd/.config/systemd/user/piper-tts.service` keeps the
  voice model loaded, because the CLI reloads it on every run (~3s). speechd
  POSTs to `http://127.0.0.1:5000/synthesize` and falls back to the CLI when the
  unit is down. Enable with `systemctl --user enable --now piper-tts.service`.
- Runtime deps: `piper` (below), `paplay` (`pulseaudio-utils`), `wl-paste`
  (`wl-clipboard`). A missing player or piper raises a desktop notification
  instead of failing silently.
- Install (not tracked): `uv tool install 'piper-tts[http]'`; voices live in
  `~/.local/share/piper` and are downloaded with
  `~/.local/share/uv/tools/piper-tts/bin/python -m piper.download_voices <voice> --data-dir ~/.local/share/piper`.
  Default voice is `en_US-ryan-high`, set in speechd's config; read-aloud is
  English only.
- **Summarization tiers:** `speechd speak --tier medium|brief` (bound to
  `Super+Alt+R` and `Super+Alt+Shift+R`) asks the resident llama-server for a
  summary before speaking; `none` (plain `Super+R`) is verbatim. Selections
  under ~800 chars (`limits.min_summary_chars`) are read verbatim regardless of
  tier. Summaries are cached by content hash under `~/.cache/speechd/summaries`,
  and every verbatim read warms both tiers in the background so reaching for a
  shorter version is instant. Prompts and `max_tokens` live under `tiers` in
  `speechd/.config/speechd/config.json`. If the model server is down the read
  falls back to the source text with a notification. `POST /speak` accepts
  `{"text": ..., "tier": "brief"}`.
- **llama-server:** `systemd/.config/systemd/user/llama-server.service` serves
  Gemma 4 E2B q4_0 (Google's QAT GGUF) through llama.cpp Vulkan on port 8091
  (8080 is taken on this host), thinking off, `--cache-ram 512`, `Restart=always`.
  The binaries live in `~/.local/share/llama.cpp/releases/llama-b13267`
  (GitHub release tarball) and the GGUF in
  `~/.local/share/models/gemma-4-E2B/` — both untracked; bump the unit paths when
  updating either. Measured on this machine (slice 0 spike): pp512 ~2540 t/s,
  tg128 ~41 t/s; brief first-audio ~3.4 s, medium ~9.3 s.
- Tests: `bash tests/speechd.sh`. `tests/` is a plain directory, not a stow
  package.
- **Dictation:** `speechd dictate start [--lang pt]|release|cancel` (bound to
  `Super+M` English press/release, `Super+Alt+M` Portuguese press/release, and
  `Super+Escape` to cancel). speechd writes the command to hyprwhspr's control
  FIFO (`$XDG_RUNTIME_DIR/hyprwhspr/recording_control`, `start[:lang]`, `release`,
  `cancel`) so recording starts without the ~0.3 s Python CLI boot, and falls
  back to `bin/.local/bin/dictation.sh` when the FIFO is missing, unwritable, or has no reader. `POST /dictate`
  takes `{"action": "start", "lang": "pt"}`. hyprwhspr runs with
  `external_bindings = true`, so Hyprland owns the keys and the service does not
  grab keyboards; failures raise a notification instead of failing silently.
- **Dictation cleanup:** hyprwhspr's `post_transcription_hook` runs
  `$HOME/.local/bin/speechd cleanup` (5 s timeout). It sends the transcript to
  the same llama-server with the `cleanup` prompt (fillers, self-corrections,
  lists) and prints the rewrite; `cleanup_transcript` returns the original text
  unchanged on any failure so a broken hook never eats a dictation. Set the hook
  to `null` to disable cleanup.
- **hyprwhspr:** installed as a managed release under `~/.local/share/hyprwhspr`
  (not tracked; update with `hyprwhspr update`). Config is stowed from
  `hyprwhspr/.config/hyprwhspr/config.json`: whisper.cpp via pywhispercpp with the
  Vulkan wheel, model `large-v3-turbo`, `inject_mode: wtype`, auto language
  detection for English and Portuguese, and `whisper_prompt_pt` nudging European
  Portuguese. Models live in `~/.local/share/pywhispercpp/models` (untracked,
  1.6 GB). The upstream dependency script does **not** install `wtype`; install it
  separately. `vulkaninfo` (`vulkan-tools`) is what lets backend auto-detection
  find the AMD iGPU — without it setup falls back to CPU faster-whisper.
- **Noctalia widget:** `hyprwhspr noctalia install` installs `goodroot/noctwhspr`
  and registers the mic-OSD theme template. The widget is placed in the tracked
  Noctalia config: `goodroot/noctwhspr` in `[plugins] enabled` and
  `goodroot/noctwhspr:status` in `bar.default.end`. Never track the plugin files
  or the generated `templates/noctwhspr-mic-osd.css`.
- Install (not tracked): `sudo dnf install wtype vulkan-tools`, then
  `HYPRWHSPR_RELEASE_BOOTSTRAP=1 bash install.sh` and
  `hyprwhspr setup auto --backend vulkan --model large-v3-turbo --hypr-bindings`.
  Latency is ~3 s for a short utterance on the Vulkan backend (auto-detect
  dominates); CPU faster-whisper was ~3x realtime and is the fallback.
- Tests: `bash tests/dictation.sh`.

## Backups

`backups/backups/` is a stow package that installs to `~/backups/` (not under `.config`): a Makefile and `excludes.txt`, no credentials. Restic backs `$HOME` up to a Cloudflare R2 bucket.

- `make -C ~/backups backup|prune|list|check|stats|init|restore|mount`. The default goal is the read-only `list`. `restore` writes to `~/restic-restore` and `mount` to `~/mnt/backups`, so no target writes into `~/backups` (a stow link into this repo).
- Credentials are 1Password references inside the Makefile (`op://Private/restic-r2/{repository,access_key_id,secret_access_key,password}`); `op run --no-masking` resolves them for restic only. Nothing secret lives on disk or in this public repo. Another vault: `make OP_ITEM=op://<vault>/restic-r2 ...`.
- `excludes.txt` drops regenerable caches, toolchains, dependency directories, the AIH DuckDB files and `*.sql*` dumps (a deliberate choice); `.git`, `.config`, `.ssh`, `Documents` and the agent databases stay. Patterns without a leading `/` match the end of any path **and any ancestor**, so a fixture under `/tmp/tmp.XXXX` is excluded whole by `**/tmp/*`.
- `prune` keeps everything from the last 30 days, the newest snapshot and anything tagged `archive` (`--keep-within 30d --keep-last 1 --keep-tag archive`); a failed `backup` never reaches `prune`. `restic tag` gives a snapshot a new ID.
- **Unattended daily run.** `op` needs a desktop approval a timer cannot give, so `make -C ~/backups creds` (run once, with the approval) stores the four credentials encrypted by `systemd-creds` in `~/.config/credstore.encrypted/`. `backup.timer` (12:30 daily, `Persistent`) starts `backup.service`, which loads them with `LoadCredentialEncrypted=` and runs `run-unattended.sh` (`make backup prune RESTIC=restic`); `backup-failed.service` sends a `notify-send` after four failed retries. Rerun `make creds` after rotating the R2 token or reinstalling. Manual runs with `op` still work.
- Stow: a real `~/backups/Makefile` makes stow abort, so move it aside first, then `stow -n -v -R -t $HOME backups`.
- Tests: `bash tests/backups.sh` runs the real recipes against a throwaway local restic repository in `/dev/shm`, never R2.

## Fish

Only `config.fish` and `fish_plugins` (the Fisher manifest) are tracked. Everything under `functions/`, `conf.d/` and `completions/` is installed by Fisher (Pure prompt, plugin-git) or generated by `mise`/`bun`/`poetry`, and `fish_variables` is machine-local state; all of these are gitignored. The fzf key bindings come from `fzf --fish | source`, not a tracked file. `PATH` entries are added with `fish_add_path -g` (idempotent), never by prepending to `$PATH`.

On a new machine, bootstrap Fisher first (`fisher.fish` itself is not in the repo), then run `fisher update` to install what `fish_plugins` lists. Regenerate the `mise`, `bun` and `poetry` completions with each tool's own completion command.

## mise

`mise/.config/mise/config.toml` is the single source of truth for development tools: runtimes (node, python, rust) and dev CLIs (uv, ruff, ty, gh, glab, just, yq, shellcheck, duckdb, aws-cli, pre-commit, and sqlfluff/yamllint/diff-cover through `pipx:`). On a new machine `mise install` installs all of it; `mise up` upgrades.

- **The boundary:** dnf keeps what the session or shell needs before mise loads, or what Hyprland/systemd launch (fd, rg, fzf, zoxide, direnv, jq, bat, yazi, kanata, docker, restic, stow, op). `uv tool` keeps apps, not dev tools (piper-tts, personal-agents). Project-only tools (terraform, tflint) go in that project's `mise.toml`. Never install a dev CLI with dnf, `pip install --user` or `uv tool` — that recreates the duplicates this replaced.
- `duckdb` is pinned to `1.5` to match the Python library the AIH projects use; bump both together, since a newer CLI can write a storage format the older library cannot read.
- Ruby has no global version: projects set it with `.ruby-version` or `mise.toml` (`idiomatic_version_file_enable_tools`), and outside them the shim falls back to the system Ruby.
- Emacs sees these tools through the mise shims, which `config.el` puts first on `exec-path`, because the daemon's `PATH` is Doom's env snapshot. A shim resolves the version for the directory it runs in.

## Git

- `~/.gitconfig` is stowed from `git/.gitconfig`; the global ignore list is `git/.config/git/ignore`, containing `**/.claude/settings.local.json` and `mise.local.toml`.
- Defaults: `pull.rebase`, `push.autoSetupRemote`, `rebase.autoSquash` (used by `/ship`), `rebase.updateRefs`, `merge.conflictStyle = zdiff3`, `diff.algorithm = histogram`, `rerere.enabled`, `commit.verbose`.
- Per-client overrides come from `includeIf` blocks for `~/Documents/projects/**` and `~/Documents/projects/AIH/**`. Add a working-tree `.gitconfig` there, not in this repo.
- Commit signing is available through 1Password (`op-ssh-sign`) but left commented out until an employer requires it.

## Working with This Repo

- Always use `stow -R` (restow) and dry-run with `stow -n -v` first.
- A real file at a target path makes stow abort. Move it aside (do not delete it) and compare after stowing.
- **Check whether a live path is a symlink with `test -L` / `readlink -f` before trusting any content comparison.** `cmp` or `diff` through a stow link compares the repo file with itself, and deleting the repo copy then leaves the live link dangling.
- Do not track machine state or generated files (`fish_variables`, `~/.local/state/noctalia`, Fisher-installed files, `hypr/noctalia/noctalia-colors.lua`).
- `.agents/` holds agent working state and is ignored except `.gitignore`, `conventions.md` and `review.md`.
