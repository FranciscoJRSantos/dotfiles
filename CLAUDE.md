# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Repository Overview

Personal dotfiles managed with **GNU Stow**. Each top-level directory is a stow package that maps to `~/.config/{app}/` (or `~/` for git).

**`fedora-files` is the live branch** and the only one that is maintained. It runs Hyprland with the Noctalia shell on Fedora. `main` (Sway, Alacritty, Rofi, Waybar) and `arch-files` (Arch + Waybar/Mako/Fuzzel) are archival history of earlier setups; do not clean or update them. Removed configs stay recoverable from those branches and from earlier `fedora-files` commits.

Packages on this branch: `backups`, `bin`, `desktop-entries`, `doom`, `fish`, `ghostty`, `git`, `hyprland`, `hyprmoncfg`, `hyprwhspr`, `kanata`, `luciole`, `mise`, `noctalia`, `nvim`, `portals`, `speechd`, `systemd`.

## Stow Layout

Each directory follows the pattern `{package}/.config/{app}/...` so that `stow -R -t $HOME {package}` creates the correct symlinks. `{app}` is the target directory name, which is not always the package name: `hyprland` maps to `.config/hypr`, `portals` to `.config/xdg-desktop-portal`. The `git/` package is an exception — it places `.gitconfig` directly in `$HOME` and the global ignore list at `.config/git/ignore` (the path Git actually reads; `~/.gitignore` is not read).

When adding a new config, mirror the target filesystem path inside a new top-level directory.

```bash
stow -n -v -R -t $HOME {package}   # dry run first
stow -R -t $HOME {package}         # restow
stow -D -t $HOME {package}         # unstow
```

There is no setup script or package list on this branch; Fedora setup is manual.

## What Is Tracked

Rule: a config stays only if the live Hyprland config, the shell config, or a binary that is launched references it. Installed alone is not enough.

- **Editors:** Neovim (`nvim/`, minimal vim.pack + mini.nvim) is `$EDITOR` for terminal and git use. Doom Emacs (`doom/`) is the fallback: its daemon runs as `emacs.service` and the Hyprland editor shortcut opens a window; nothing opens at login.
- **Agent harness:** OpenCode Desktop (`/usr/bin/opencode` from the GitHub-release RPM, config in the `dotagents` repo) is autostarted by `hyprland.lua` on workspace 4; it also brings up the OpenCode service that runs the scheduled automations.
- **Desktop:** Hyprland (`hyprland/`) with the Noctalia v5 shell, which provides the bar, launcher, clipboard, notifications and lock screen through `noctalia msg ...`. Terminal is Ghostty (`ghostty/`). `portals/` sets the xdg-desktop-portal backends.
- **Shell and tools:** Fish (`fish/`), `mise/` (all development tools, see below), `git/`.
- **Theme:** Catppuccin (Mocha dark / Latte light) in Ghostty, Doom and Noctalia.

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
- Fingerprint (Goodix MOC, fprintd): `[lockscreen] fingerprint = true` makes the lock screen call fprintd over D-Bus. Password unlocks use the PAM service `login` (hardcoded in Noctalia 5.4.1; `/etc/pam.d/noctalia` is never read), so anything JumpCloud appends to `/etc/pam.d/login` — its `jcprotect-prompt` Push/TOTP menu — breaks password unlock, since the lock screen can only answer a password prompt. Fingerprint unlocks never touch PAM, so they would work with that line active, but the line stays commented: the laptop is mostly used docked with the lid closed, where the reader is unreachable and a password is the only way in. `/etc/pam.d/login` (untracked host state) has `auth substack password-auth` instead of `system-auth`: `password-auth` is `system-auth` without `pam_fprintd`, so a typed password no longer waits ~30 s for a finger; account/password/session stay on `system-auth`. Re-apply if the JumpCloud agent restores `login` from `login.orig`. Noctalia is also the only polkit agent (`[shell] polkit_agent = true`); polkit, sudo, greetd and login use the reader through `system-auth`, which needs `authselect enable-feature with-fingerprint` (untracked host state). With the lid closed the reader is unreachable, so `host/fingerprint-lid/` (not a stow package; `sudo sh host/fingerprint-lid/install.sh`) installs `/usr/local/libexec/lid-open` and selects the authselect profile `custom/lid-fingerprint`: `local` plus a `pam_exec` gate that skips `pam_fprintd` when a lid is closed or unreadable. Undo with `authselect select local <features>`. Tests: `bash tests/fingerprint-lid.sh`.
- Never track anything under `~/.local/state/noctalia/` (clipboard history, notification history, credential-migration state).

## Luciole

- Luciole is the file chooser behind `org.freedesktop.impl.portal.FileChooser` (see `portals/`). `~/.config/luciole/config.toml` is stowed from `luciole/` and is the base config; the Settings UI writes `~/.config/luciole/settings.toml`, which overrides it — a key changed in the UI shadows the tracked one until reset there.
- `~/.config/luciole/colors.toml` is rendered by the Noctalia template (`[theme.templates.user.luciole]`) and is **not** tracked. Only `config.toml` is.
- The tracked file sets `chooser_show_hidden = true` and `chooser_hidden_last = true` so the portal file chooser lists dotfiles (needed to pick files under `.agents/`) without them cluttering the top. These are chooser-only keys; `show_hidden`/`hidden_last` are the separate browser equivalents, and Ctrl+H toggles visibility per window.
- Validate with `luciole config validate <file>`; unknown keys only warn, wrong types or values are errors.

## Screen Sharing

- ScreenCast goes to `xdg-desktop-portal-hyprland` (from the `lionheartp` COPR; `portals.conf` keeps `hyprland` first for `default`). Its picker is a Hyprtoolkit window with class `hyprland-share-picker`, floated, centred and sized to 720x560 by a rule in `hyprland.lua` so it never lands as a tile.
- Chromium-family apps (Chrome, Electron, Slack) open one ScreenCast session to render their own preview and another for the capture, and xdph prompts once per session. Upstream will not batch them (xdph#11, xdph#385), so `hyprland/.config/hypr/xdph.conf` points `screencopy:custom_picker_binary` at `bin/.local/bin/share-picker-cached.sh`, which runs the picker once and replays that selection for follow-up sessions within 15 s (`SHARE_PICKER_TTL`). Cancelling is not cached. The absolute path is required: xdph `execvp`s the binary and the portal service's `PATH` has no `~/.local/bin`.
- `xdph.conf` is read once at service start. After editing it, or after a package upgrade (systemd keeps the old, deleted binary running), restart both units: `systemctl --user restart xdg-desktop-portal-hyprland xdg-desktop-portal`.
- Tests: `bash tests/share-picker-cache.sh`.

## Light/Dark Switching

Noctalia owns the mode (`[theme] mode`); switch with `noctalia msg theme-mode-set …`, never `darkman set`/`toggle` by hand. On a change Noctalia does two things:

- writes `org.gnome.desktop.interface color-scheme` (`prefer-light`/`prefer-dark`) itself, which GTK and Electron apps read;
- runs its `theme_mode_changed` hook, `darkman set $NOCTALIA_THEME_MODE`. darkman is the `org.freedesktop.impl.portal.Settings` backend (`portals/`), so portal clients (Flatpaks, libadwaita) follow `org.freedesktop.appearance color-scheme`.

Do not add darkman `dark-mode.d`/`light-mode.d` hooks that touch GTK: Noctalia already covers `color-scheme`, and switching `gtk-theme` to `Adwaita-dark` makes Electron fall back to light.

OpenCode Desktop (Electron) needs two things to follow the switch, both verified 2026-11-26:

- **Native Wayland.** `desktop-entries/` overrides both OpenCode `.desktop` files from the RPM to add `--ozone-platform=wayland`; under XWayland it never sees the change. Re-diff against `/usr/share/applications/` when the RPM changes them; after stowing run `update-desktop-database ~/.local/share/applications`.
- **An installed `gtk-theme`.** It must be a theme that exists and stays fixed, here `Adwaita` (`gsettings set org.gnome.desktop.interface gtk-theme Adwaita`, untracked dconf state). With the old value `Breeze`, which is not installed, Electron stays light.

`~/.config/gtk-{3,4}.0/settings.ini` (untracked) still say `Breeze` and `gtk-application-prefer-dark-theme=true`; they only affect X11/XWayland GTK apps.

## Session Units

Session processes are systemd user units in `systemd/`, enabled with
`WantedBy=hyprland-session.target` and started with the session (at boot with
autologin, otherwise at login): `noctalia.service`, `emacs.service`,
`nm-applet.service` and `1password.service`. `piper-tts.service`,
`speechd.service`, `llama-server.service` and `kanata.service` are the
exceptions — they are background services on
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
- Tests: `bash tests/kanata-config.sh`.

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
- Tests: `bash tests/speechd.sh`. `tests/` is a plain directory, not a stow
  package.
- **Dictation:** `bin/.local/bin/dictation.sh` maps Hyprland key events to
  `hyprwhspr record start|release|cancel`. Bound to `Super+M` press and release
  (`{ release = true }`) for push-to-talk, and `Super+Escape` to discard a
  recording. hyprwhspr runs with `external_bindings = true`, so Hyprland owns the
  keys and the service does not grab keyboards; a missing CLI or a failed start
  raises a notification instead of failing silently.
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
- `prune` keeps everything from the last 30 days, the newest snapshot and anything tagged `archive` (`--keep-within 30d --keep-last 1 --keep-tag archive`); a genuinely failed `backup` never reaches `prune`. Restic's exit 3 ("snapshot saved, some files unreadable") is tolerated only when `PARTIAL_OK=1`, which the unattended runner sets, so one root-owned file (a container writing into `$HOME`) cannot stall retention. The warning still goes to the journal. `restic tag` gives a snapshot a new ID.
- **Unattended daily run.** `op` needs a desktop approval a timer cannot give, so `make -C ~/backups creds` (run once, with the approval) stores the four credentials encrypted by `systemd-creds` in `~/.config/credstore.encrypted/`. `backup.timer` (12:30 daily, `Persistent`) starts `backup.service`, which loads them with `LoadCredentialEncrypted=` and runs `run-unattended.sh` (`make backup prune RESTIC=restic PARTIAL_OK=1`); `backup-failed.service` sends a `notify-send` after four failed retries. Rerun `make creds` after rotating the R2 token or reinstalling. Manual runs with `op` still work.
- Stow: a real `~/backups/Makefile` makes stow abort, so move it aside first, then `stow -n -v -R -t $HOME backups`.
- Tests: `bash tests/backups.sh` runs the real recipes against a throwaway local restic repository in `/dev/shm`, never R2.

## Fish

Only `config.fish` and `fish_plugins` (the Fisher manifest) are tracked. Everything under `functions/`, `conf.d/` and `completions/` is installed by Fisher (Pure prompt, plugin-git) or generated by `mise`/`bun`/`poetry`, and `fish_variables` is machine-local state; all of these are gitignored. The fzf key bindings come from `fzf --fish | source`, not a tracked file. `PATH` entries are added with `fish_add_path -g` (idempotent), never by prepending to `$PATH`.

On a new machine, bootstrap Fisher first (`fisher.fish` itself is not in the repo), then run `fisher update` to install what `fish_plugins` lists. Regenerate the `mise`, `bun` and `poetry` completions with each tool's own completion command.

## mise

`mise/.config/mise/config.toml` is the single source of truth for development tools: runtimes (node, python, rust) and dev CLIs (uv, ruff, ty, gh, glab, just, yq, shellcheck, duckdb, aws-cli, pre-commit, and sqlfluff/yamllint/diff-cover through `pipx:`). On a new machine `mise install` installs all of it; `mise up` upgrades.

- **The boundary:** dnf keeps what the session or shell needs before mise loads, or what Hyprland/systemd launch (fd, rg, fzf, zoxide, direnv, jq, bat, yazi, kanata, docker, restic, stow, op). `uv tool` keeps apps, not dev tools (piper-tts). Project-only tools (terraform, tflint) go in that project's `mise.toml`. Never install a dev CLI with dnf, `pip install --user` or `uv tool` — that recreates the duplicates this replaced.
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
