-- ─────────────────────────────────────────────────────────────
--  Hyprland — minimal profile (Lua config; hyprlang `.conf` is
--  deprecated since 0.55).
--  Docs:  https://wiki.hypr.land/Configuring/
--  API:   /usr/share/hypr/stubs/hl.meta.lua  (lua-ls completion)
--  Check: Hyprland --verify-config -c ~/.config/hypr/hyprland.lua
--
--  Nothing here is tied to one machine or one user: monitors are
--  auto-detected, every path is built from $HOME, and each autostart
--  entry is guarded by whether its program is actually installed.
-- ─────────────────────────────────────────────────────────────

local HOME = os.getenv("HOME")

-- ── Monitors ──────────────────────────────────────────────────
-- Any monitor gets a working default. displays.lua, written for this
-- machine's monitors by scripts/monitors.py at first login and on every
-- hotplug, refines them: native resolution at the highest refresh rate, a
-- scale for HiDPI panels, left-to-right positions. Each monitor then owns
-- ten workspaces in that order (1-10, 11-20, ...), which is what SUPER+N in
-- binds.lua and the workspace strip expect.
hl.monitor({ output = "", mode = "preferred", position = "auto", scale = 1.0 })

require("monitors-apply")(10)

-- ── Programs ──────────────────────────────────────────────────
local terminal      = "ghostty"
local browser       = "brave"
local fileManager   = "nautilus"
local volumeManager = "pavucontrol"
local scripts       = HOME .. "/.config/hypr/scripts"

hl.on("hyprland.start", function()
    local autostart = {
        "hyprpm reload -n",
        "gnome-keyring-daemon --start --components=secrets",
        "/usr/lib/polkit-gnome/polkit-gnome-authentication-agent-1",
        "nm-applet --indicator",
        "blueman-applet",
        scripts .. "/wallpaper-restore.sh",
        "qs -p " .. HOME .. "/.config/quickshell/shell.qml",
        "hypridle",
        "wl-paste --watch " .. HOME .. "/.config/quickshell/scripts/cliphist-store.sh",
        "playerctld daemon",
        scripts .. "/apply-theme.sh",
        scripts .. "/workspace-apps.sh",
    }
    for _, cmd in ipairs(autostart) do
        hl.exec_cmd(cmd)
    end
end)

hl.env("XCURSOR_THEME", "phinger-cursors-dark")
hl.env("XCURSOR_SIZE", "24")
hl.env("HYPRCURSOR_THEME", "phinger-cursors-dark")
hl.env("HYPRCURSOR_SIZE", "24")
hl.env("QT_QPA_PLATFORM", "wayland;xcb")
hl.env("QT_QPA_PLATFORMTHEME", "qt6ct")
hl.env("QT_AUTO_SCREEN_SCALE_FACTOR", "1")
hl.env("QT_WAYLAND_DISABLE_WINDOWDECORATION", "1")
hl.env("GDK_BACKEND", "wayland,x11")
hl.env("MOZ_ENABLE_WAYLAND", "1")
hl.env("ELECTRON_OZONE_PLATFORM_HINT", "auto")

hl.config({
    input = {
        -- Add or reorder layouts here; the toggle is both Ctrl+Shift keys.
        kb_layout          = "us,ua",
        kb_options         = "grp:lctrl_lshift_toggle",
        numlock_by_default = true,
        follow_mouse       = 1,
        mouse_refocus      = false,
        sensitivity        = 0,
        touchpad = {
            natural_scroll       = true,
            disable_while_typing = true,
        },
    },
})

-- Desktop widgets move with Super held and a left drag. While the pointer
-- rests on a widget the shell calls shell_widget_hover(true): the
-- Super+left-drag window bind steps aside so the click reaches the widget,
-- and the shell hears when Super goes down and up. Keycodes are XKB.
do
    local SUPER = { [133] = true, [134] = true }
    local down, over_widget, super_sent = {}, false, false
    local function tell_super(on)
        if super_sent == on then return end
        super_sent = on
        hl.dispatch(hl.dsp.exec_cmd("qs ipc call widgets hold " .. tostring(on)))
    end
    _G.shell_widget_hover = function(on)
        over_widget = on
        for _, b in ipairs(_G.shell_win_drag or {}) do b:set_enabled(not on) end
        if on and next(down) then tell_super(true) end
    end
    hl.on("input.keyboard.key", function(keycode, _, state)
        if not SUPER[keycode] then return end
        if state == 1 then
            down[keycode] = true
            if over_widget then tell_super(true) end
        elseif state == 0 then
            down[keycode] = nil
            if not next(down) then tell_super(false) end
        end
    end)
end

local okColors, colors = pcall(require, "colors")
if not okColors or type(colors) ~= "table" then colors = {} end
local borderActive1  = colors.border_active1  or "rgba(ffb599ee)"
local borderActive2  = colors.border_active2  or "rgba(d4c78eee)"
local borderInactive = colors.border_inactive or "rgba(3d322faa)"

hl.config({
    general = {
        -- No gaps at all: windows run flush to each other, the screen edges
        -- and the bar, and the screen's own rounded corners
        -- (ScreenCorners.qml) frame the whole thing instead of a margin.
        -- The shell applies Settings → Gaps over these at start.
        gaps_in     = 0,
        gaps_out    = 0,
        -- No frame: windows meet the bar and each other directly.
        border_size = 0,
        col = {
            active_border   = { colors = { borderActive1, borderActive2 }, angle = 45 },
            inactive_border = borderInactive,
        },
        layout           = "dwindle",
        resize_on_border = true,
        allow_tearing    = false,
    },

    decoration = {
        rounding           = 10,
        active_opacity     = 1.0,
        inactive_opacity   = 0.9,
        fullscreen_opacity = 1.0,
        blur = {
            enabled           = true,
            size              = 6,
            passes            = 3,
            new_optimizations = true,
        },
        shadow = {
            enabled      = true,
            range        = 12,
            render_power = 3,
            color        = "rgba(00000044)",
        },
    },

    animations = { enabled = true },

    dwindle = { preserve_split = true },

    misc = {
        disable_hyprland_logo    = true,
        disable_splash_rendering = true,
        force_default_wallpaper  = 0,
        focus_on_activate        = true,
    },
})

-- ── Liquid glass ──────────────────────────────────────────────
-- hyprglass draws refracting glass under every window; it shows through
-- wherever a window is translucent (inactive windows, a terminal's own
-- background opacity). install-glass.sh builds it with hyprpm, the
-- autostart line above loads it at login, and the hourly updater rebuilds
-- it after a Hyprland upgrade. Without the plugin this block is skipped.
-- Layer glass stays off: it would draw one flat slab across the whole bar
-- instead of glass on each pill, so the shell keeps its own frosted blur.
-- The plugin turns shadows on when it loads; keep the shadow block above.
if hl.plugin.hyprglass then
    local hg = hl.plugin.hyprglass

    hg.config({
        enabled = true,
        default_theme = "dark",
        default_preset = "glass",
        layers = { enabled = false },
    })
end

hl.curve("easeOutQuint", { type = "bezier", points = { { 0.23, 1 }, { 0.32, 1 } } })
hl.animation({ leaf = "windows",    enabled = true, speed = 4, bezier = "easeOutQuint", style = "slide" })
hl.animation({ leaf = "windowsOut", enabled = true, speed = 4, bezier = "easeOutQuint", style = "slide" })
hl.animation({ leaf = "border",     enabled = true, speed = 6, bezier = "default" })
hl.animation({ leaf = "fade",       enabled = true, speed = 4, bezier = "default" })
hl.animation({ leaf = "workspaces", enabled = true, speed = 4, bezier = "easeOutQuint", style = "slide" })

-- ── Window rules ──────────────────────────────────────────────
-- Evaluated top to bottom; later rules win.

-- Glassed windows need Hyprland's own blur off: blur.new_optimizations
-- caches its result before plugin decorations render, which hides the glass
-- until the window is dragged. The plugin sets this itself, but a config
-- reload re-applies these rules and would drop it; declaring it here keeps
-- it. With the plugin absent the only effect is no blur behind windows.
hl.window_rule({ name = "glass-no-blur", match = { class = ".*" }, no_blur = true })
hl.window_rule({
    name   = "pavucontrol",
    match  = { class = "^(com\\.saivert\\.pwvucontrol|org\\.pulseaudio\\.pavucontrol)$" },
    float  = true,
    center = true,
    pin    = true,
    size   = { 700, 600 },
})
hl.window_rule({
    name   = "waypaper",
    match  = { class = "(.*waypaper.*)" },
    float  = true,
    center = true,
    pin    = true,
    size   = { 900, 700 },
})
hl.window_rule({
    name   = "blueman",
    match  = { class = "(.*blueman-manager.*)" },
    float  = true,
    center = true,
    size   = { 700, 600 },
})
-- The shell's Settings app. Every Quickshell toplevel reports class
-- org.quickshell, so the title narrows it; the size is capped so it fits
-- small screens.
hl.window_rule({
    name   = "quickshell-settings",
    match  = { class = "^(org\\.quickshell)$", title = "^(Settings)$" },
    float  = true,
    center = true,
    size   = { "min(1160, monitor_w*0.9)", "min(960, monitor_h*0.9)" },
})
-- Flameshot's editor asks for fullscreen, and a second fullscreen window on a
-- workspace strips the maximized/fullscreen state from the one already there.
-- Floating it over the monitor at full size, with the fullscreen request
-- suppressed, draws the same overlay without touching the window underneath.
hl.window_rule({
    name           = "flameshot-editor",
    match          = { class = "^(flameshot)$", title = "^(flameshot)$" },
    float          = true,
    pin            = true,
    move           = "0 0",
    size           = "monitor_w monitor_h",
    suppress_event = "fullscreen maximize fullscreenoutput",
    no_anim        = true,
    border_size    = 0,
    rounding       = 0,
    no_shadow      = true,
})

-- ── Workspaces ────────────────────────────────────────────────
--   1 Web · 2 Chat · 3 Music · 4 Files · 5 Games · 6-9 spare
-- Games are exempt from the compositor's blur and window opacity so a
-- fullscreen game renders at native cost.
hl.window_rule({ name = "no-blur-games",       match = { content = "game" },                             no_blur = true })
hl.window_rule({ name = "no-blur-steam-games", match = { class = "^(steam_app_\\d+|gamescope|.*\\.exe)$" }, no_blur = true })

hl.window_rule({
    name           = "ws2-telegram",
    match          = { class = "^(org.telegram.desktop|TelegramDesktop)$" },
    workspace      = "2 silent",
    suppress_event = "activate",
})
hl.window_rule({ name = "ws3-spotify", match = { class = "^(Spotify)$" }, workspace = "3 silent" })
hl.window_rule({ name = "ws5-steam",   match = { class = "^(steam)$" },   workspace = "5 silent" })

-- ── Shell layers ──────────────────────────────────────────────
-- Everything Quickshell draws (bar, launcher, OSD, notifications, power
-- menu, tray menus, tooltips, lock screen) shares the `quickshell`
-- namespace, so one rule frosts all of it. ignore_alpha is what makes a
-- full-width panel safe: pixels below the threshold are skipped, and the
-- bar is transparent, so the gaps between pills don't paint a blurred
-- rectangle across the screen. 0.25 must stay below every alpha in
-- Theme.qml that is meant to frost — scrimOpacity 0.35 is the lowest.
hl.layer_rule({ name = "quickshell-blur", match = { namespace = "quickshell" }, blur = true, ignore_alpha = 0.25 })
-- Desktop widgets (Settings → Widgets) frost the wallpaper under their cards;
-- their opacity slider stops at 0.35 to stay above this ignore_alpha.
hl.layer_rule({ name = "widgets-blur",    match = { namespace = "^quickshell-widgets$" }, blur = true, ignore_alpha = 0.3 })
hl.layer_rule({ name = "rofi-blur",       match = { namespace = "rofi" },       blur = true, ignore_alpha = 0.25 })

-- Discord keeps rendering while it is off-screen, so Alt+P can stream from
-- another workspace (Hyprland otherwise stops its frame callbacks).
hl.window_rule({ name = "discord-render-unfocused", match = { class = "^(discord)$" }, render_unfocused = true })

-- ── Keybindings ───────────────────────────────────────────────
-- Every binding lives in binds.lua, the same file the original desktop
-- uses; only the apps it launches are chosen here. Workspaces are per
-- monitor: the leftmost monitor owns 1..10, the next 11..20.
require("binds")({
    terminal      = terminal,
    browser       = browser,
    fileManager   = fileManager,
    volumeManager = volumeManager,
})
