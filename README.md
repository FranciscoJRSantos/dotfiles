# dotfiles

Personal Linux environment for Fedora with Hyprland and the Noctalia shell, managed with GNU Stow. Each top-level directory is a stow package with a small set of helper scripts and shell tests.

`fedora-files` is the live branch and the only one maintained. `main` (Sway, Alacritty, Rofi, Waybar) and `arch-files` (Arch + Waybar/Mako/Fuzzel) are kept as archival history of earlier setups.

## Layout

| Package | What it configures |
|---|---|
| `hyprland` | Hyprland (Lua config), scripts and window rules |
| `hyprmoncfg` | Monitor profiles (home, mobile, office) and hotplug daemon config |
| `noctalia` | Noctalia shell, bar, launcher, notifications and lock screen |
| `ghostty` | Ghostty terminal (Catppuccin Mocha/Latte) |
| `luciole`, `portals` | File chooser and xdg-desktop-portal backends |
| `fish`, `git`, `mise` | Shell, Git config and toolchain versions |
| `kanata` | Keyboard remapping with home-row mods |
| `doom`, `nvim` | Doom Emacs and minimal Neovim |
| `speechd`, `hyprwhspr` | Local dictation, read-aloud gateway and summarization tiers |
| `backups`, `systemd`, `bin` | Backup runner, user units and helper scripts |
| `host` | Host-level helpers (fingerprint-lid install script) that are not stow packages |

## Usage

```bash
stow -n -v -R -t $HOME <package>   # dry run
stow -R -t $HOME <package>         # link/restow
stow -D -t $HOME <package>         # unlink
```

There is no setup script; Fedora installation is manual. Files in `host/` are installed separately.

## Tests

Shell tests live in `tests/` and cover the Hyprland and Kanata configs, backups, the fingerprint-lid gate, the 1Password unit, dictation, the speech gateway and the share-picker cache:

```bash
bash tests/hyprland-config.sh
bash tests/speechd.sh
```

Hyprland config can be checked without a live session:

```bash
env -u HYPRLAND_INSTANCE_SIGNATURE -u WAYLAND_DISPLAY \
  XDG_RUNTIME_DIR=$(mktemp -d) Hyprland --verify-config -c hyprland/.config/hypr/hyprland.lua
```

See [CLAUDE.md](CLAUDE.md) for the full architecture notes and operational details.
