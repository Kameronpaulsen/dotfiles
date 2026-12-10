local wezterm = require("wezterm")
local config = wezterm.config_builder()

-- tmux draws the tab bar at the top, so hide WezTerm's own unless you open a second WezTerm tab
config.hide_tab_bar_if_only_one_tab = true

-- Open into a tmux session named "claude": Claude on top, a plain console below (prefix+o switches).
-- Attaches if the session already exists; falls back to a shell if Claude exits.
-- -l/-i so PATH (Homebrew tmux, claude) is set up.
-- The tmux Claude / shell / shell layout is the `dev` command (alias -> ~/.local/bin/tmux-main)
local is_windows = wezterm.target_triple:find("windows") ~= nil

if is_windows then
  -- No native tmux/nvim/zsh on Windows; run the whole dev environment inside WSL instead,
  -- where tmux + nvim are already installed. New tabs/splits also default into WSL.
  -- Namespaced so this doesn't touch the WSL user's own default tmux.conf: tmux reads this
  -- repo's conf via -f instead (pointed at this repo's checkout, mounted into WSL under
  -- /mnt/<drive>/...). The `dev`/`tmux-main` layout (which also opens nvim) does its own
  -- separate namespacing for NVIM_APPNAME -- see bin/tmux-main.
  local function win_to_wsl(path)
    local drive, rest = path:match("^(%a):\\?(.*)$")
    if not drive then
      return path
    end
    return "/mnt/" .. drive:lower() .. "/" .. rest:gsub("\\", "/")
  end

  local win_home = os.getenv("HOME") or os.getenv("USERPROFILE")
  local wsl_dotfiles = win_to_wsl(win_home) .. "/dotfiles"
  local tmux_conf = wsl_dotfiles .. "/tmux/tmux.conf"

  -- default_prog only applies to the local domain; a WSL domain ignores it and just starts the
  -- distro's login shell (that's why this used to open a bare shell). Give the WSL domain its own.
  config.default_domain = "WSL:Ubuntu"
  config.wsl_domains = {
    {
      name = "WSL:Ubuntu",
      distribution = "Ubuntu",
      default_prog = {
        "bash", "-lic",
        "tmux -f \"" .. tmux_conf .. "\" has-session -t claude 2>/dev/null || { "
          .. "tmux -f \"" .. tmux_conf .. "\" new-session -d -s claude -c \"$HOME\" 'claude.exe; exec bash -l' \\; "
          .. "split-window -v -l 30% -c \"$HOME\" \\; select-pane -U; }; "
          .. "exec tmux -f \"" .. tmux_conf .. "\" attach-session -t claude",
      },
    },
  }
else
  config.default_cwd = os.getenv("HOME")
  config.default_prog = {
    "/bin/zsh", "-lic",
    "tmux has-session -t claude 2>/dev/null || { "
      .. "tmux new-session -d -s claude -c \"$HOME\" 'claude; exec zsh -l' \\; "
      .. "split-window -v -l 30% -c \"$HOME\" \\; select-pane -U; }; "
      .. "exec tmux attach-session -t claude",
  }
end

-- Start maximized (fills the screen but keeps the menu bar/dock, not native full screen)
wezterm.on("gui-startup", function(cmd)
  local _, _, window = wezterm.mux.spawn_window(cmd or {})
  window:gui_window():maximize()
end)

-- ---- Liquid glass look ----
-- Tokyo Night palette (matches nvim + tmux), with a translucent, tinted "glass" background.
config.color_scheme = "Tokyo Night"

-- A soft, cool gradient at partial opacity: the desktop shows through with a frosted tint.
-- Lower the opacity for more see-through; raise it if text gets hard to read over busy wallpapers.
config.background = {
  {
    source = {
      Gradient = {
        orientation = { Linear = { angle = -45.0 } },
        colors = { "#1a1d33", "#1f1b33", "#152634" },
        interpolation = "CatmullRom",
        blend = "Oklab",
      },
    },
    width = "100%",
    height = "100%",
    opacity = 0.92,
  },
}
-- Cells that apps paint with their own background (selections, popups, tmux bar) stay a bit see-through too
config.text_background_opacity = 0.95

-- Background blur: macOS takes a blur radius; Windows 11 has its own backdrop material;
-- KDE has its own option (on GNOME use the "Blur my Shell" extension)
if wezterm.target_triple:find("apple") then
  config.macos_window_background_blur = 20
elseif is_windows then
  config.win32_system_backdrop = "Acrylic"
else
  config.wayland_window_background_blur = true
end

-- Airy padding, like content floating inside a glass pane
config.window_padding = { left = 10, right = 10, top = 6, bottom = 4 }

-- Dim and desaturate inactive panes slightly so the focused one "lifts"
config.inactive_pane_hsb = { saturation = 0.85, brightness = 0.75 }

-- Smooth, eased cursor blink
config.default_cursor_style = "BlinkingBar"
config.cursor_blink_rate = 700
config.cursor_blink_ease_in = "EaseOut"
config.cursor_blink_ease_out = "EaseOut"
config.animation_fps = 60
config.colors = {
  cursor_bg = "#a9c7ff",
  cursor_border = "#a9c7ff",
  cursor_fg = "#1a1d33",
  selection_bg = "#33467c",
  selection_fg = "#e6ecff",
  split = "#5a6aa0",
  -- Only visible when WezTerm's own tab bar shows (2+ WezTerm tabs)
  tab_bar = {
    background = "rgba(26, 29, 51, 0.6)",
    active_tab = { bg_color = "rgba(122, 162, 247, 0.35)", fg_color = "#e6ecff" },
    inactive_tab = { bg_color = "rgba(26, 29, 51, 0.4)", fg_color = "#8b8fa8" },
    inactive_tab_hover = { bg_color = "rgba(122, 162, 247, 0.2)", fg_color = "#c0caf5" },
    new_tab = { bg_color = "rgba(26, 29, 51, 0.4)", fg_color = "#8b8fa8" },
    new_tab_hover = { bg_color = "rgba(122, 162, 247, 0.2)", fg_color = "#c0caf5" },
  },
}
config.use_fancy_tab_bar = false

-- ---- Normal copy/paste (Linux/Windows only; macOS already has Cmd+C / Cmd+V) ----
-- Ctrl+C copies when text is selected, otherwise sends a normal Ctrl+C (interrupt).
-- Ctrl+V pastes from the system clipboard (in nvim, use Ctrl+Q for visual block mode).
-- With tmux mouse mode on, hold Shift while dragging to make a WezTerm selection.
if not wezterm.target_triple:find("apple") then
  config.keys = {
    {
      key = "c",
      mods = "CTRL",
      action = wezterm.action_callback(function(window, pane)
        local sel = window:get_selection_text_for_pane(pane)
        if sel and sel ~= "" then
          window:perform_action(wezterm.action.CopyTo("ClipboardAndPrimarySelection"), pane)
          window:perform_action(wezterm.action.ClearSelection, pane)
        else
          window:perform_action(wezterm.action.SendKey({ key = "c", mods = "CTRL" }), pane)
        end
      end),
    },
    { key = "v", mods = "CTRL", action = wezterm.action.PasteFrom("Clipboard") },
  }
end

return config
