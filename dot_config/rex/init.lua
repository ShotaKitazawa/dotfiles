rex.mode("repeat", { exclusive = true })
rex.bind("ctrl+s>alt+r", "client.mode.enter", { name = "repeat" })
rex.bind("repeat/enter", "client.mode.exit")
rex.bind("repeat/escape", "client.mode.exit")

rex.bind("ctrl+s>r", "client.tab.rename")
rex.bind("ctrl+s>ctrl+r", "pane.rename")
rex.bind("ctrl+s>shift+r", "session.rename")
rex.bind("ctrl+s>ctrl+c", "session.rename")
rex.bind("ctrl+s>shift+s", "client.settings")

rex.bind("ctrl+s>t", "client.tab.new")
rex.bind("ctrl+s>ctrl+t", "client.tab.new")
rex.bind("ctrl+s>n", "client.tab.next")
rex.bind("ctrl+s>ctrl+n", "client.tab.next")
rex.bind("ctrl+s>p", "client.tab.previous")
rex.bind("ctrl+s>ctrl+p", "client.tab.previous")

rex.action{
  name  = "session_new_named",
  title = "New Session (Named)",
  run   = function(ctx, args)
    local name = rex.ui.input{ title = "New session name", placeholder = "name" }
    if name == nil or name == "" then return end
    local res, err = rex.call("session.create", {
      label = name,
      initial_windows = {
        { layout = { block = { flavor = "com.superlogical.terminal.shell" } } },
      },
    })
    if err ~= nil then error(err, 0) end
    rex.client.queue("session.select", { session_id = res.session_id })
  end,
}
rex.bind("ctrl+s>m", "session_new_named")
rex.bind("ctrl+s>ctrl+m", "session_new_named")
rex.bind("ctrl+s>w", "pane.go_to")
rex.bind("ctrl+s>ctrl+w", "pane.go_to")
rex.bind("ctrl+s>a", "pane.view_activity")
rex.bind("ctrl+s>ctrl+a", "pane.view_activity")
rex.bind("ctrl+s>shift+n", "session.next")
rex.bind("ctrl+s>shift+p", "session.previous")

rex.bind("ctrl+s>h", "pane.focus", { direction = "left" })
rex.bind("ctrl+s>ctrl+h", "pane.focus", { direction = "left" })
rex.bind("ctrl+s>j", "pane.focus", { direction = "down" })
rex.bind("ctrl+s>ctrl+j", "pane.focus", { direction = "down" })
rex.bind("ctrl+s>k", "pane.focus", { direction = "up" })
rex.bind("ctrl+s>ctrl+k", "pane.focus", { direction = "up" })
rex.bind("ctrl+s>l", "pane.focus", { direction = "right" })
rex.bind("ctrl+s>ctrl+l", "pane.focus", { direction = "right" })

rex.action{
  name  = "close_pane_confirm",
  title = "Close Pane (Confirm)",
  run   = function(ctx, args)
    local choice = rex.ui.pick{
      title = "Close this pane?",
      items = {
        { id = "close", title = "Close pane" },
        { id = "cancel", title = "Cancel" },
      },
    }
    if choice == "close" then rex.client.queue("pane.close") end
  end,
}
rex.bind("ctrl+s>x", "close_pane_confirm")
rex.bind("ctrl+s>s", "pane.split", { direction = "down" })
rex.bind("ctrl+s>ctrl+s", "pane.split", { direction = "down" })
rex.bind("ctrl+s>v", "pane.split", { direction = "right" })
rex.bind("ctrl+s>ctrl+v", "pane.split", { direction = "right" })

rex.bind("ctrl+s>shift+,", "pane.resize", { amount = 1, direction = "left" })
rex.bind("repeat/shift+,", "pane.resize", { amount = 1, direction = "left" })
rex.bind("ctrl+s>shift+=", "pane.resize", { amount = 1, direction = "down" })
rex.bind("repeat/shift+=", "pane.resize", { amount = 1, direction = "down" })
rex.bind("ctrl+s>shift+.", "pane.resize", { amount = 1, direction = "right" })
rex.bind("repeat/shift+.", "pane.resize", { amount = 1, direction = "right" })

rex.bind("cmd+n", "client.window.new")

-- Native full screen (ctrl+cmd+f) makes a Space; Ghostty's non-native mode has no Rex equivalent.
local fullscreen_sh = os.getenv("HOME") .. "/.config/rex/scripts/fullscreen.sh"
local function fullscreen(mode)
  return function()
    local r, err = rex.exec({ fullscreen_sh, mode }, { timeout = 20 })
    if r == nil then error(err, 0) end
    if not r.ok then error(r.stderr ~= "" and r.stderr or ("fullscreen.sh " .. mode .. " failed"), 0) end
  end
end
rex.action{ name = "window_fullscreen_toggle", title = "Toggle Windowed Full Screen", run = fullscreen("toggle") }
rex.action{ name = "window_fullscreen_reset", title = "Reset Windowed Full Screen (restore Dock)", run = fullscreen("reset") }
rex.bind("cmd+enter", "window_fullscreen_toggle")
rex.bind("ctrl+s>alt+f", "window_fullscreen_reset")
-- Heals a Dock left hidden after the window was closed or resized while full screen.
rex.exec.start({ fullscreen_sh, "reconcile" })

rex.bind("ctrl+[", "pane.send_key", { key = "esc" })
rex.bind("ctrl+enter", "pane.send_key", { key = "ctrl+j" })

-- Synchronized input (tmux synchronize-panes): ctrl+s>e enters, ctrl+s>shift+e leaves.
-- A mode with per-key bindings is used because no Rex action mirrors raw keystrokes.
rex.mode("sync", { exclusive = true })
rex.bind("ctrl+s>e", "client.mode.enter", { name = "sync" })
rex.bind("sync/ctrl+s>shift+e", "client.mode.exit")

local function broadcast(ctx, data)
  local view, err = rex.session.view{}
  if err ~= nil then error(err, 0) end
  for _, win in ipairs(view.windows) do
    local ids, mine = {}, false
    for _, layer in ipairs(win.layers) do
      for _, b in ipairs(layer.blocks) do
        ids[#ids + 1] = b.block_id
        if b.block_id == ctx.block_id then mine = true end
      end
    end
    if mine then
      for _, id in ipairs(ids) do
        rex.block.call("com.superlogical.terminal", "write", { block_id = id, data = data })
      end
      return
    end
  end
end

rex.action{
  name  = "sync_input",
  title = "Send Key To All Panes In Window",
  args  = { data = "string" },
  run   = function(ctx, args) broadcast(ctx, args.data) end,
}

-- A palette prompt avoids binding every key, which is what makes the sync mode popup so long.
rex.action{
  name  = "sync_command",
  title = "Run Command In All Panes In Window",
  run   = function(ctx, args)
    local line, why = rex.ui.input{ title = "Run in all panes", placeholder = "command" }
    if line == nil then
      if why ~= "cancelled" then error("input failed: " .. tostring(why), 0) end
      return
    end
    broadcast(ctx, line .. "\r")
  end,
}
rex.bind("ctrl+s>i", "sync_command")

-- terminal.input is a silent no-op on this server, so keys are translated to bytes for terminal.write
local function sync(key, data) rex.bind("sync/" .. key, "sync_input", { data = data }) end

for c = ("a"):byte(), ("z"):byte() do
  local ch = string.char(c)
  sync(ch, ch)
  sync("shift+" .. ch, ch:upper())
  -- ctrl+s is the exit sequence prefix; binding it directly would make the sequence unreachable
  if ch ~= "s" then sync("ctrl+" .. ch, string.char(c - 96)) end
  sync("alt+" .. ch, "\27" .. ch)
end
for d = 0, 9 do sync(tostring(d), tostring(d)) end
for _, ch in ipairs({ "-", "=", "[", "]", "\\", ";", "'", ",", ".", "/", "`" }) do sync(ch, ch) end
-- US layout assumed for shifted symbols
for base, shifted in pairs({
  ["1"] = "!", ["2"] = "@", ["3"] = "#", ["4"] = "$", ["5"] = "%", ["6"] = "^", ["7"] = "&",
  ["8"] = "*", ["9"] = "(", ["0"] = ")", ["-"] = "_", ["="] = "+", ["["] = "{", ["]"] = "}",
  ["\\"] = "|", [";"] = ":", ["'"] = '"', [","] = "<", ["."] = ">", ["/"] = "?", ["`"] = "~",
}) do sync("shift+" .. base, shifted) end
for key, data in pairs({
  space = " ", enter = "\r", tab = "\t", backspace = "\127", escape = "\27", ["ctrl+["] = "\27",
  ["shift+tab"] = "\27[Z", delete = "\27[3~", up = "\27[A", down = "\27[B", right = "\27[C",
  left = "\27[D", home = "\27[H", ["end"] = "\27[F", pageup = "\27[5~", pagedown = "\27[6~",
}) do sync(key, data) end

rex.bind("ctrl+s>[", "pane.copy_mode.enter")
rex.bind("ctrl+s>shift+h", "pane.move.left")
rex.bind("ctrl+s>shift+j", "pane.move.down")
rex.bind("ctrl+s>shift+k", "pane.move.up")
rex.bind("ctrl+s>shift+l", "pane.move.right")
rex.bind("ctrl+s>b", "client.sidebar.toggle")
rex.bind("ctrl+s>z", "pane.zoom")
rex.bind("ctrl+s>ctrl+z", "pane.zoom")

rex.action{
  name = "pane_yank_name",
  title = "Copy Pane Name and Open URL",
  run = function(ctx)
    if ctx.server then error("Pane name copying is supported on the local Mac only.", 0) end
    if not ctx.session_id or not ctx.block_id then error("No focused pane.", 0) end
    local result, why = rex.call("session.describe_block", {
      session_id = ctx.session_id,
      block_id = ctx.block_id,
    })
    if not result then error(why or "Could not find the focused pane.", 0) end
    local name = result.block and result.block.label
    if not name or name == "" then error("The focused pane has no name.", 0) end

    local copy = rex.exec({ "/usr/bin/pbcopy" }, { stdin = name, timeout = 5 })
    if not copy or not copy.ok then error("Could not copy the pane name to the macOS clipboard.", 0) end

    -- Only pass a single HTTP(S) URL to the client, never a shell command or path.
    if name:match("^[Hh][Tt][Tt][Pp][Ss]?://[^/?#]+") and not name:find("[%s%c\\]") then
      rex.client.queue("client.url.open", { url = name })
    end
  end,
}
rex.bind("ctrl+s>y", "pane_yank_name")

rex.action{
  name  = "orchestrator_open",
  title = "Open Orchestrator",
  run   = function(ctx, args)
    local r, err = rex.exec({ os.getenv("HOME") .. "/.orchestrator/bin/open.sh" }, { timeout = 30 })
    if r == nil then error(err, 0) end
    if not r.ok then error(r.stderr ~= "" and r.stderr or "open.sh failed", 0) end
    rex.client.queue("session.select", { session_id = (r.stdout:gsub("%s+$", "")) })
  end,
}
rex.bind("ctrl+s>o", "orchestrator_open")

-- Load an optional, user-owned extension after the common bindings.
local function load_local_config()
  local config_home = os.getenv("XDG_CONFIG_HOME")
  if not config_home or config_home:sub(1, 1) ~= "/" then
    local home = os.getenv("HOME")
    if not home or home == "" then return end
    config_home = home .. "/.config"
  end

  local path = config_home .. "/rex-local/init.lua"
  local file, open_err = io.open(path, "r")
  if not file then
    if open_err and open_err:match(": no such file or directory$") then return end
    error(open_err or ("Could not open " .. path), 0)
  end
  local source, read_err = file:read("*a")
  file:close()
  if not source then error(read_err or ("Could not read " .. path), 0) end
  assert(loadstring(source, "@" .. path))()
end
load_local_config()

-- Theme is an app pref, not settable from init.lua. Original Ghostty "Homebrew" palette,
-- kept for when Rex gains window blur/transparency (see rex-gaps gist). To restore, save the
-- lines below (without "-- ") to a file and run: rex -C <client> do client.theme.import path=<file>
-- background = #000000
-- foreground = #00FF00
-- cursor-color = #23FF18
-- cursor-text = #FF0018
-- selection-background = #083905
-- selection-foreground = #FFFFFF
-- palette = 0=#000000
-- palette = 1=#990000
-- palette = 2=#00A600
-- palette = 3=#999900
-- palette = 4=#74A2F1
-- palette = 5=#B200B2
-- palette = 6=#00A6B2
-- palette = 7=#BFBFBF
-- palette = 8=#666666
-- palette = 9=#E50000
-- palette = 10=#00D900
-- palette = 11=#E5E500
-- palette = 12=#0000FF
-- palette = 13=#E500E5
-- palette = 14=#00E5E5
-- palette = 15=#E5E5E5
-- Also restore: bold-bright was left off to match Ghostty; saturation/lightness were lowered
-- (S x0.7, L x1.2) only to compensate for the missing blur.
