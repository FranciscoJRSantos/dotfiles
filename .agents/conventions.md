# Conventions

## Learned (unreviewed)

- Never claim a firmware rule makes a software remap harmless without reading the device's keymap first (UHK Agent: `~/.config/uhk-agent/*.json`) BECAUSE I said the UHK never emits Caps Lock, but its Mod layer sends Caps Lock from the A key, so a global kanata `caps → esc` rewrote it — 2026-11-13, kanata Caps Lock → Esc rule
- Never set darkman directly (`darkman set …`); change the mode through Noctalia (`noctalia msg theme-mode-set`) BECAUSE Noctalia is the source of truth (`mode = "auto"`) and drives darkman through its `theme_mode_changed` hook, so setting darkman by hand puts the two out of sync — 2026-11-25, Zen Flatpak light/dark debugging
