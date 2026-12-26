local marker = "【ZOOM】"

local function is_default_block_label(label)
  return label == "" or label == "shell" or label:match("^Block %x+$") ~= nil
end

local function has_marker(label)
  return label:sub(1, #marker) == marker
end

-- A zero-width suffix tells an auto-copied title from a user-set pane name; state files would not survive a listener restart.
local auto_tag = "\226\128\139"

local function strip(label)
  return (label:sub(#marker + 1):gsub("^ ", ""))
end

local function zoomed_title(w)
  local id = w.zoomed_block_id or w.tiled_zoomed_block_id
  if not id then return "" end
  local ok, r = pcall(rex.block.call, "com.superlogical.terminal", "title", { block_id = id })
  return (ok and r and r.title) or ""
end

local function window_sync(w)
  local label = w.label or ""
  local marked = has_marker(label)
  local zoomed = (w.zoomed_block_id or w.tiled_zoomed_block_id) ~= nil
  if zoomed and not marked then
    local new
    if label:match("^Window %x+$") then
      local title = zoomed_title(w)
      new = marker .. (title ~= "" and (" " .. title) or "") .. auto_tag
    else
      new = marker .. " " .. label
    end
    rex.session.set_window_label{ window_id = w.window_id, label = new }
  elseif marked and not zoomed then
    local restored = label:sub(-#auto_tag) == auto_tag and "" or strip(label)
    rex.session.set_window_label{ window_id = w.window_id, label = restored }
  end
end

-- The toolbar shows the focused block's label when the sidebar is hidden, so the block needs the marker too.
local function block_sync(w)
  local zoomed_id = w.zoomed_block_id or w.tiled_zoomed_block_id
  for _, layer in ipairs(w.layers or {}) do
    for _, b in ipairs(layer.blocks or {}) do
      local label = b.label or ""
      local marked = has_marker(label)
      if b.block_id == zoomed_id and not marked then
        local new
        if is_default_block_label(label) then
          local ok, r = pcall(rex.block.call, "com.superlogical.terminal", "title", { block_id = b.block_id })
          local title = (ok and r and r.title) or ""
          new = marker .. (title ~= "" and (" " .. title) or "") .. auto_tag
        else
          new = marker .. " " .. label
        end
        rex.session.set_block_label{ block_id = b.block_id, label = new }
      elseif b.block_id ~= zoomed_id and marked then
        local restored = label:sub(-#auto_tag) == auto_tag and "" or strip(label)
        rex.session.set_block_label{ block_id = b.block_id, label = restored }
      end
    end
  end
end

local function sync(view)
  for _, w in ipairs(view.windows or {}) do
    window_sync(w)
    block_sync(w)
  end
end

local function reconcile() local view = rex.session.view{}; if view then sync(view) end end
if rex.args and rex.args.once then reconcile(); return end
rex.on("session_view_changed", reconcile)
