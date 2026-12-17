------------------
---- MONITORS ----
------------------

-- Monitor layout is owned by hyprmoncfg: profiles live in
-- ~/.config/hyprmoncfg/profiles/ (hardware-keyed) and hyprmoncfgd applies the
-- best match on hotplug and lid changes. It writes hyprmoncfg-monitors.lua and
-- loads it after this file. This catch-all only covers the instant before that
-- file runs and any output no profile mentions yet.
hl.monitor({ output = "", mode = "preferred", position = "auto", scale = "1" })


---------------------
---- MY PROGRAMS ----
---------------------

local terminal = "ghostty"
local file_manager = "luciole"
local tui_file_manager = "yazi"
local editor = "emacsclient -nc"
local browser = "chromium-browser"
local ipc = "noctalia msg "

-------------------
---- AUTOSTART ----
-------------------

hl.on("hyprland.start", function()
    -- Noctalia and the Emacs daemon are systemd user units (systemd/ package),
    -- started with hyprland-session.target. nm-applet comes from XDG autostart,
    -- so none of them are exec'd here.

    hl.exec_cmd("flatpak run com.slack.Slack", { workspace = "1 silent" })
    hl.exec_cmd(browser, { workspace = "2 silent" })
    -- `systemctl start` blocks until the Type=notify daemon is ready, then the
    -- client attaches; the workspace comes from the one-shot rule below, not
    -- from an exec token (a forked child breaks Hyprland's PID association).
    hl.exec_cmd([[bash -c 'systemctl --user start emacs.service && emacsclient -nc']])
    hl.exec_cmd(terminal, { workspace = "3 silent" })
    -- OpenCode Desktop also starts the background service that runs the
    -- scheduled automations (standup, reflect), so it must be up at login.
    hl.exec_cmd("/opt/OpenCode/ai.opencode --ozone-platform=wayland", { workspace = "4 silent" })
    hl.exec_cmd("flatpak run app.zen_browser.zen", { workspace = "10 silent" })
end)

-------------------------------
---- ENVIRONMENT VARIABLES ----
-------------------------------

hl.env("XCURSOR_SIZE", "24")
hl.env("HYPRCURSOR_SIZE", "24")
hl.env("XDG_CURRENT_DESKTOP", "Hyprland")
hl.env("XDG_SESSION_TYPE", "wayland")
hl.env("XDG_SESSION_DESKTOP", "Hyprland")

-----------------------
---- LOOK AND FEEL ----
-----------------------

hl.config({
    debug = {
        disable_logs = false,
    },

    general = {
        gaps_in = 5,
        gaps_out = 10,
        border_size = 2,
        resize_on_border = false,
        allow_tearing = false,
        layout = "master",
    },

    decoration = {
        rounding = 20,
        rounding_power = 2,
        active_opacity = 1.0,
        inactive_opacity = 1.0,

        shadow = {
            enabled = true,
            range = 4,
            render_power = 3,
            color = "rgba(1a1a1aee)",
        },

        blur = {
            enabled = true,
            size = 3,
            passes = 2,
            vibrancy = 0.1696,
        },
    },

    animations = {
        enabled = true,
    },

    master = {
        new_status = "master",
    },

    misc = {
        enable_anr_dialog = false,
        -- A restarted Noctalia must be able to reclaim the session lock;
        -- without this a crash leaves the screen stuck on the dead lock client.
        allow_session_lock_restore = true,
        disable_hyprland_logo = true,
        background_color = "0xff000000",
        -- Adaptive sync everywhere, including fullscreen-only apps.
        vrr = 3,
    },

    ecosystem = {
        no_update_news = true,
        no_donation_nag = true,
    },

    input = {
        kb_layout = "us",
        kb_variant = "",
        kb_model = "",
        kb_options = "",

        follow_mouse = 1,
        sensitivity = 0,

        touchpad = {
            natural_scroll = false,
        },

        repeat_delay = 400,
        repeat_rate = 30,
    },
})

--------------------
---- ANIMATIONS ----
--------------------

hl.curve("easeOutQuint", { type = "bezier", points = { { 0.23, 1 }, { 0.32, 1 } } })
hl.curve("easeInOutCubic", { type = "bezier", points = { { 0.65, 0.05 }, { 0.36, 1 } } })
hl.curve("linear", { type = "bezier", points = { { 0, 0 }, { 1, 1 } } })
hl.curve("almostLinear", { type = "bezier", points = { { 0.5, 0.5 }, { 0.75, 1.0 } } })
hl.curve("quick", { type = "bezier", points = { { 0.15, 0 }, { 0.1, 1 } } })

hl.animation({ leaf = "global", enabled = true, speed = 10, bezier = "default" })
hl.animation({ leaf = "border", enabled = true, speed = 5.39, bezier = "easeOutQuint" })
hl.animation({ leaf = "windows", enabled = true, speed = 4.79, bezier = "easeOutQuint" })
hl.animation({ leaf = "windowsIn", enabled = true, speed = 4.1, bezier = "easeOutQuint", style = "popin 87%" })
hl.animation({ leaf = "windowsOut", enabled = true, speed = 1.49, bezier = "linear", style = "popin 87%" })
hl.animation({ leaf = "fadeIn", enabled = true, speed = 1.73, bezier = "almostLinear" })
hl.animation({ leaf = "fadeOut", enabled = true, speed = 1.46, bezier = "almostLinear" })
hl.animation({ leaf = "fade", enabled = true, speed = 3.03, bezier = "quick" })
hl.animation({ leaf = "layers", enabled = true, speed = 3.81, bezier = "easeOutQuint" })
hl.animation({ leaf = "layersIn", enabled = true, speed = 4, bezier = "easeOutQuint", style = "fade" })
hl.animation({ leaf = "layersOut", enabled = true, speed = 1.5, bezier = "linear", style = "fade" })
hl.animation({ leaf = "fadeLayersIn", enabled = true, speed = 1.79, bezier = "almostLinear" })
hl.animation({ leaf = "fadeLayersOut", enabled = true, speed = 1.39, bezier = "almostLinear" })
hl.animation({ leaf = "workspaces", enabled = true, speed = 1.94, bezier = "almostLinear", style = "fade" })
hl.animation({ leaf = "workspacesIn", enabled = true, speed = 1.21, bezier = "almostLinear", style = "fade" })
hl.animation({ leaf = "workspacesOut", enabled = true, speed = 1.94, bezier = "almostLinear", style = "fade" })

---------------
---- INPUT ----
---------------

hl.device({
    name = "ergo-k860-keyboard",
    -- No altwin:swap_alt_win on purpose. Put the keyboard itself in macOS
    -- layout mode (Fn+O, held ~3s) so its firmware sends Cmd as LWIN (Super)
    -- and Opt as LALT (Alt). Then no software swap is needed.
    -- If you ever switch it back to PC layout (Fn+P), Cmd/Alt emits LALT and
    -- Opt/Start emits LWIN, and you'd need "altwin:swap_alt_win" here instead.
    kb_options = "caps:swapescape",
})

hl.device({
    name = "at-translated-set-2-keyboard",
    kb_options = "caps:swapescape",
})

---------------------
---- KEYBINDINGS ----
---------------------

local mainMod = "SUPER"

hl.bind(mainMod .. " + D", hl.dsp.exec_cmd(ipc .. "panel-toggle launcher"))
hl.bind(mainMod .. " + comma", hl.dsp.exec_cmd(ipc .. "settings-toggle"))
hl.bind(mainMod .. " + B", hl.dsp.exec_cmd(browser))
hl.bind(mainMod .. " + T", hl.dsp.exec_cmd(terminal))
hl.bind(mainMod .. " + E", hl.dsp.exec_cmd(file_manager))
hl.bind(mainMod .. " + SHIFT + E", hl.dsp.exec_cmd(terminal .. " -e " .. tui_file_manager))
hl.bind(mainMod .. " + SHIFT + T", hl.dsp.exec_cmd(editor))

-- Window switcher (MRU) on Super+Tab; a quick tap switches to the previous window
hl.bind(mainMod .. " + Tab", hl.dsp.exec_cmd(ipc .. "window-switcher hold"))
-- deferred: Super+Shift+Tab reverse switching, Noctalia 5.4.1 rejects the `reverse` action

hl.bind("PRINT", hl.dsp.exec_cmd(ipc .. "screenshot-region"))
hl.bind(mainMod .. " + PRINT", hl.dsp.exec_cmd(ipc .. "screenshot-fullscreen"))
hl.bind(mainMod .. " + A", hl.dsp.exec_cmd(ipc .. "panel-toggle control-center"))
hl.bind(mainMod .. " + V", hl.dsp.exec_cmd(ipc .. "panel-toggle clipboard"))
-- Read the PRIMARY selection (or clipboard) aloud through the speechd gateway.
-- Absolute path because ~/.local/bin is not guaranteed to be on Hyprland's PATH.
hl.bind(mainMod .. " + R", hl.dsp.exec_cmd(os.getenv("HOME") .. "/.local/bin/speechd speak"))
-- Stop the read that is currently playing.
hl.bind(mainMod .. " + SHIFT + R", hl.dsp.exec_cmd(os.getenv("HOME") .. "/.local/bin/speechd stop"))
-- Summarized reads: a structured third-length skim (Super+Alt+R) and a short
-- gist (Super+Alt+Shift+R). Below ~800 chars the gateway reads verbatim anyway.
hl.bind(mainMod .. " + ALT + R", hl.dsp.exec_cmd(os.getenv("HOME") .. "/.local/bin/speechd speak --tier medium"))
hl.bind(mainMod .. " + ALT + SHIFT + R", hl.dsp.exec_cmd(os.getenv("HOME") .. "/.local/bin/speechd speak --tier brief"))

-- Super+M is left free for Hex dictation. Portuguese dictation still goes
-- through the speechd gateway on Super+Alt+M, which writes hyprwhspr's control
-- FIFO and falls back to dictation.sh (auto-detection costs 2-3 s per utterance).
-- Absolute path because ~/.local/bin is not guaranteed on Hyprland's exec PATH.
hl.bind(mainMod .. " + ALT + M", hl.dsp.exec_cmd(os.getenv("HOME") .. "/.local/bin/speechd dictate start --lang pt"))
hl.bind(mainMod .. " + ALT + M", hl.dsp.exec_cmd(os.getenv("HOME") .. "/.local/bin/speechd dictate release"), { release = true })
hl.bind(mainMod .. " + ESCAPE", hl.dsp.exec_cmd(os.getenv("HOME") .. "/.local/bin/speechd dictate cancel"))

hl.bind(mainMod .. " + Q", hl.dsp.window.close())
-- Session panel (lock, logout, reboot, shutdown) instead of an instant exit.
hl.bind(mainMod .. " + SHIFT + M", hl.dsp.exec_cmd(ipc .. "panel-toggle session"))
hl.bind(mainMod .. " + SHIFT + F", hl.dsp.window.float({ action = "toggle" }))
hl.bind(mainMod .. " + F", hl.dsp.window.fullscreen(1))
hl.bind(mainMod .. " + P", hl.dsp.window.pseudo())
hl.bind(mainMod .. " + G", hl.dsp.group.toggle())
hl.bind(mainMod .. " + SHIFT + G", hl.dsp.group.next())
hl.bind(mainMod .. " + CTRL + L", hl.dsp.exec_cmd([[bash -c 'W=$(hyprctl -j activeworkspace | jq -r .id); L=$(hyprctl -j activeworkspace | jq -r .tiledLayout); if [ "$L" = monocle ]; then N=master; else N=monocle; fi; hyprctl eval "hl.workspace_rule({ workspace = \"$W\", layout = \"$N\" })" && notify-send -t 1500 "Layout" "Workspace $W → $N"']]))

-- Move active workspace to a specific monitor
-- Strings only: an integer monitor selector is not the monitor ID in the Lua
-- API (on 0.57.2, 2 resolves to nil and 1 to the active monitor). IDs also
-- shift with what is plugged in, and the office LG shares HDMI-A-1 with the
-- home OLED, so the externals are matched by hardware description. Layout
-- comes from hyprmoncfg's "office" profile (laptop off, ASUS above, LG below).
hl.bind(mainMod .. " + CTRL + 0", hl.dsp.workspace.move({ monitor = "eDP-1" }))
hl.bind(mainMod .. " + CTRL + 1", hl.dsp.workspace.move({ monitor = "desc:ASUSTek COMPUTER INC PA278QV M1LMQS149292" }))
hl.bind(mainMod .. " + CTRL + 2", hl.dsp.workspace.move({ monitor = "desc:LG Electronics LG ULTRAGEAR 0x00023FA3" }))

-- Move focus with mainMod + HJKL
hl.bind(mainMod .. " + H", hl.dsp.focus({ direction = "left" }))
hl.bind(mainMod .. " + L", hl.dsp.focus({ direction = "right" }))
hl.bind(mainMod .. " + K", hl.dsp.focus({ direction = "up" }))
hl.bind(mainMod .. " + J", hl.dsp.focus({ direction = "down" }))

-- Swap windows with mainMod + SHIFT + HJKL
hl.bind(mainMod .. " + SHIFT + H", hl.dsp.window.swap({ direction = "left" }))
hl.bind(mainMod .. " + SHIFT + L", hl.dsp.window.swap({ direction = "right" }))
hl.bind(mainMod .. " + SHIFT + K", hl.dsp.window.swap({ direction = "up" }))
hl.bind(mainMod .. " + SHIFT + J", hl.dsp.window.swap({ direction = "down" }))

-- Switch workspaces / move windows to workspaces with mainMod + [0-9]
for i = 1, 10 do
    local key = i % 10
    hl.bind(mainMod .. " + " .. key, hl.dsp.focus({ workspace = i }))
    hl.bind(mainMod .. " + SHIFT + " .. key, hl.dsp.window.move({ workspace = i }))
end

-- Special workspace (scratchpad)
hl.bind(mainMod .. " + S", hl.dsp.workspace.toggle_special("magic"))
hl.bind(mainMod .. " + SHIFT + S", hl.dsp.window.move({ workspace = "special:magic" }))

-- Scroll through existing workspaces with mainMod + scroll
hl.bind(mainMod .. " + mouse_down", hl.dsp.focus({ workspace = "e+1" }))
hl.bind(mainMod .. " + mouse_up", hl.dsp.focus({ workspace = "e-1" }))

-- Move/resize windows with mainMod + LMB/RMB and dragging
hl.bind(mainMod .. " + mouse:272", hl.dsp.window.drag(),   { mouse = true })
hl.bind(mainMod .. " + mouse:273", hl.dsp.window.resize(), { mouse = true })

-- Volume / brightness
hl.bind("XF86AudioRaiseVolume", hl.dsp.exec_cmd(ipc .. "volume-up"), { locked = true, repeating = true })
hl.bind("XF86AudioLowerVolume", hl.dsp.exec_cmd(ipc .. "volume-down"), { locked = true, repeating = true })
hl.bind("XF86AudioMute", hl.dsp.exec_cmd(ipc .. "volume-mute"), { locked = true })
hl.bind("XF86MonBrightnessUp", hl.dsp.exec_cmd(ipc .. "brightness-up"), { locked = true, repeating = true })
hl.bind("XF86MonBrightnessDown", hl.dsp.exec_cmd(ipc .. "brightness-down"), { locked = true, repeating = true })

-- Media keys
hl.bind("XF86AudioPlay", hl.dsp.exec_cmd(ipc .. "media play-pause"), { locked = true })
hl.bind("XF86AudioPrev", hl.dsp.exec_cmd(ipc .. "media previous"), { locked = true })
hl.bind("XF86AudioNext", hl.dsp.exec_cmd(ipc .. "media next"), { locked = true })

-- Mute mic
hl.bind("XF86AudioMicMute", hl.dsp.exec_cmd(ipc .. "mic-mute"), { locked = true })
hl.bind("F13", hl.dsp.exec_cmd(ipc .. "mic-mute"), { locked = true })

-- Lock screen
hl.bind(mainMod .. " + CTRL + Q", hl.dsp.exec_cmd(ipc .. "session lock"))

-- Lid switch: the monitor layout is hyprmoncfgd's job (it reads lid state via
-- UPower and forces the internal panel off when docked). This bind only hands
-- the docked/undocked power decision to power-policy.sh (docked = no-op,
-- undocked = lock and suspend).
local power_policy = os.getenv("HOME") .. "/.config/hypr/scripts/power-policy.sh"
hl.bind("switch:on:Lid Switch", function()
    hl.exec_cmd(power_policy .. " on")
end, { locked = true })

--------------------------------
---- WINDOWS AND WORKSPACES ----
--------------------------------

-- Keep workspaces 1-10 alive so the bar always shows a stable row; the four
-- named ones are where the autostarted apps land.
local workspace_names = { [1] = "slack", [2] = "web", [3] = "code", [10] = "zen" }
for i = 1, 10 do
    hl.workspace_rule({ workspace = tostring(i), persistent = false, default_name = workspace_names[i] })
end

hl.workspace_rule({ workspace = "2", layout = "monocle" })
hl.workspace_rule({ workspace = "3", layout = "monocle" })
hl.workspace_rule({ workspace = "4", layout = "monocle" })
hl.workspace_rule({ workspace = "10", layout = "monocle" })

-- Noctalia panels and popups: no slide animations, blur everything, and let
-- translucent areas of the layer contribute to the blur.
hl.layer_rule({
    name = "Noctalia panels",
    match = { namespace = "^noctalia-(bar-.+|notification|dock|panel|attached-panel|osd|window-switcher)$" },
    no_anim = true,
    ignore_alpha = 0.5,
    blur = true,
    blur_popups = true,
})

-- Picture-in-Picture: small floating window pinned to the bottom-right corner.
-- The class match keeps ordinary browser windows with a matching title tiled.
-- Zen reports app.zen_browser.zen, not `zen`; chromium reports chromium-browser.
hl.window_rule({
    name = "Picture in Picture",
    match = {
        class = "^(firefox|chromium-browser|zen|app.zen_browser.zen)$",
        title = "^(Picture-in-Picture|Picture in Picture|Firefox)$",
    },
    float = true,
    size = { 800, 450 },
    keep_aspect_ratio = true,
    move = "monitor_w-window_w-20 monitor_h-window_h-20",
    pin = true,
})

-- Google Meet's PiP window is titled "Meet - <meeting name or code>" (or just
-- "Meet"), while a normal Chromium tab has " - Chromium" appended. Matching
-- "Meet" in a static rule would also shrink the main Meet tab, and RE2 has no
-- negative lookahead, so a Lua hook handles this variant instead.
local function is_meet_pip(w)
    return w ~= nil
        and w.class == "chromium-browser"
        and (w.title == "Meet" or w.title:match("^Meet %- ") ~= nil)
        and not w.title:match(" %- Chromium$")
end

local meet_pip_handled, meet_pip_pending = {}, {}

local function apply_meet_pip(sel, key, attempts)
    local win = hl.get_window(sel)
    if not is_meet_pip(win) then
        meet_pip_pending[key] = nil
        return
    end
    if not win.mapped then
        if attempts > 0 then
            hl.timer(function()
                apply_meet_pip(sel, key, attempts - 1)
            end, { timeout = 50, type = "oneshot" })
        else
            meet_pip_pending[key] = nil
        end
        return
    end
    local mon = win.monitor or hl.get_active_monitor()
    if not mon then
        meet_pip_pending[key] = nil
        return
    end
    local width, height, margin = 800, 450, 20
    local x = mon.x + mon.width - width - margin
    local y = mon.y + mon.height - height - margin
    local sx, sy = win.size and win.size.x or -1, win.size and win.size.y or -1
    local ax, ay = win.at and win.at.x or -1, win.at and win.at.y or -1
    if win.floating and win.pinned
        and sx == width and sy == height
        and ax == x and ay == y then
        meet_pip_pending[key] = nil
        meet_pip_handled[key] = true
        return
    end
    -- Dispatches can silently no-op while a window is still being mapped, so
    -- keep retrying briefly until the window reports the target state.
    if not win.floating then
        hl.dispatch(hl.dsp.window.float({ action = "enable", window = sel }))
    end
    if sx ~= width or sy ~= height then
        hl.dispatch(hl.dsp.window.resize({ x = width, y = height, window = sel }))
    end
    if ax ~= x or ay ~= y then
        hl.dispatch(hl.dsp.window.move({ x = x, y = y, window = sel }))
    end
    if not win.pinned then
        hl.dispatch(hl.dsp.window.pin({ window = sel }))
    end
    if attempts > 0 then
        hl.timer(function()
            apply_meet_pip(sel, key, attempts - 1)
        end, { timeout = 50, type = "oneshot" })
    else
        meet_pip_pending[key] = nil
    end
end

local function layout_meet_pip(w)
    if not is_meet_pip(w) then return end
    local key = w.stable_id or w.address
    if meet_pip_handled[key] or meet_pip_pending[key] then return end
    meet_pip_pending[key] = true
    apply_meet_pip("address:" .. w.address, key, 40)
end

hl.on("window.open", layout_meet_pip)
hl.on("window.title", layout_meet_pip)
hl.on("window.destroy", function(w)
    if w then
        local key = w.stable_id or w.address
        meet_pip_handled[key] = nil
        meet_pip_pending[key] = nil
    end
end)

-- Share picker (xdg-desktop-portal-hyprland): a dialog, not a tile. xdph >= 1.5.0
-- sets this class on its Hyprtoolkit picker and already asks to float, but the
-- size and centring are ours to pin down so a picker never lands as a tile that
-- covers the workspace behind it.
hl.window_rule({
    name = "Share picker",
    match = { class = "^hyprland-share-picker$" },
    float = true,
    center = true,
    size = { 720, 560 },
})

-- The first Emacs frame of the session lands on workspace 3, then the rule
-- disables itself so later frames open wherever the user is. Emacs frames
-- belong to the daemon's PID, so an exec-rule workspace token never matches.
local emacs_ws3 = hl.window_rule({
    name = "emacs-login-workspace",
    match = { class = "^emacs$" },
    workspace = "3 silent",
})
local emacs_ws3_sub
emacs_ws3_sub = hl.on("window.open", function(w)
    if w and w.class == "emacs" then
        emacs_ws3:set_enabled(false)
        emacs_ws3_sub:remove()
    end
end)

hl.window_rule({
    name = "Float Noctalia Settings",
    match = {
        class = "dev.noctalia.Noctalia",
    },
    float = true,
    size = { 1080, 920 },
})

-- Scratchpad: a floating window in the special:magic workspace, centered and
-- slightly translucent so the workspace behind it stays readable.
hl.window_rule({
    name = "Scratchpad",
    match = {
        workspace = "special:magic",
    },
    float = true,
    center = true,
    size = { "monitor_w * 0.8", "monitor_h * 0.8" },
    opacity = "0.95 0.95",
})


-- Noctalia shell color overrides (sourced last to override border colors).
-- The file is generated by Noctalia and not tracked, so a missing one just means default borders.
pcall(require, "noctalia.noctalia-colors")


-- For Noctalia Color templates. Noctalia writes this module only when it exports
-- its palette, so a missing one must not abort the rest of the chunk: an
-- unguarded require here failed clean validation and also skipped the generated
-- monitor profile loaded at the end of this file.
--
-- The literal require("noctalia") call below is inside the closure on purpose.
-- Noctalia's own hyprland template hook
-- (/usr/share/noctalia/assets/templates/hyprland/apply.sh) appends its include
-- unless the file contains that exact string, so keep it spelled out here or the
-- hook adds a second, unguarded copy on the next shell start or theme change.
local ok, noctalia = pcall(function()
    return require("noctalia")
end)
if ok and type(noctalia) == "table" and noctalia.apply_theme then
    -- The theme itself is optional too: a palette key this Hyprland rejects
    -- must not abort the chunk either.
    local applied, err = pcall(noctalia.apply_theme)
    if not applied then
        io.stderr:write("noctalia: apply_theme failed: " .. tostring(err) .. "\n")
    end
end

-- Added by hyprmoncfg: its generated monitor rules load last, so nothing before this can override the applied layout.
do local path = os.getenv("HOME") .. "/.config/hypr/hyprmoncfg-monitors.lua"; local file = io.open(path, "r"); if file then file:close(); dofile(path) end end
