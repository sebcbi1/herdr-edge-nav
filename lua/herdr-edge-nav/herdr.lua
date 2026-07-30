---Herdr CLI wrapper. All Herdr subprocess calls go through this module.
---@class HerdrEdgeNavHerdr
local M = {}

local config = require('herdr-edge-nav.config')

-- left/up move "backward" one entry in a tab/workspace list, right/down move
-- "forward" -- mirrors scripts/lib.sh's offset_for_direction.
local OFFSET = { left = -1, up = -1, right = 1, down = 1 }
local REVERSE = { left = 'right', right = 'left', up = 'down', down = 'up' }

-- `HERDR_BIN_PATH` is only guaranteed for Herdr's own plugin-action
-- subprocesses, not for a plain interactive pane's shell environment -- so a
-- pane just running Neovim often won't have it set. And `vim.system()` spawns
-- directly (no shell, no rc-file sourcing), so a bare "herdr" can fail to
-- resolve even when it works fine in an interactive shell whose PATH was
-- extended by rc files rather than the raw process environment. Fall back to
-- known install locations before giving up on a bare name.
local KNOWN_HERDR_PATHS = {
  (vim.env.HOME or '') .. '/.local/bin/herdr',
  '/opt/homebrew/bin/herdr',
  '/usr/local/bin/herdr',
}

---Resolve the herdr binary path.
---@return string
function M.herdr_bin()
  if config.herdr_bin then
    return config.herdr_bin
  end
  if vim.env.HERDR_BIN_PATH and vim.env.HERDR_BIN_PATH ~= '' then
    return vim.env.HERDR_BIN_PATH
  end
  local from_path = vim.fn.exepath('herdr')
  if from_path ~= '' then
    return from_path
  end
  for _, path in ipairs(KNOWN_HERDR_PATHS) do
    if vim.fn.executable(path) == 1 then
      return path
    end
  end
  return 'herdr'
end

---Check if Neovim is running inside a Herdr session.
---@return boolean
function M.is_in_session()
  return vim.env.HERDR_ENV == '1' and vim.env.HERDR_PANE_ID ~= nil and #vim.env.HERDR_PANE_ID > 0
end

---Run a herdr CLI command and return stdout, stderr, and exit code.
---@param args string[]
---@return string stdout, string stderr, number exit_code
local function herdr_exec(args)
  local cmd = vim.list_extend({ M.herdr_bin() }, args, 1, #args)
  local obj = vim.system(cmd, { text = true }):wait()
  return obj.stdout, obj.stderr, obj.code
end

---Decode a herdr CLI JSON payload and hand back its `result` object, or nil
---for a failed call, empty output, invalid JSON or an unexpected shape.
---@param stdout string|nil
---@param code number
---@return table|nil
local function decode_result(stdout, code)
  if code ~= 0 or not stdout or #stdout == 0 then
    return nil
  end
  local ok, data = pcall(vim.json.decode, stdout)
  if not ok or type(data) ~= 'table' or type(data.result) ~= 'table' then
    return nil
  end
  return data.result
end

---Check if the current Herdr pane is at the layout boundary in the given direction.
---@param direction '"left"'|'"right"'|'"up"'|'"down"'
---@return boolean|nil true if at edge, false if neighbor exists, nil on error
function M.current_pane_at_edge(direction)
  if not M.is_in_session() then
    return nil
  end
  local stdout, _, code = herdr_exec({ 'pane', 'edges', '--current' })
  local result = decode_result(stdout, code)
  local edges = result and result.edges
  if type(edges) ~= 'table' then
    return nil
  end
  local at_edge = edges[direction]
  return type(at_edge) == 'boolean' and at_edge or nil
end

---Check if the current Herdr pane is zoomed.
---@return boolean|nil true if zoomed, false if not, nil on error
function M.current_pane_is_zoomed()
  if not M.is_in_session() then
    return nil
  end
  local stdout, _, code = herdr_exec({ 'pane', 'layout', '--current' })
  local result = decode_result(stdout, code)
  local layout = result and result.layout
  if type(layout) ~= 'table' then
    return nil
  end
  return type(layout.zoomed) == 'boolean' and layout.zoomed or nil
end

---Focus a Herdr pane in the given direction.
---@param direction '"left"'|'"right"'|'"up"'|'"down"'
---@return boolean true on success
function M.focus_pane(direction)
  if not M.is_in_session() then
    return false
  end
  local _, _, code = herdr_exec({ 'pane', 'focus', '--direction', direction, '--current' })
  return code == 0
end

---Unzoom the current Herdr pane.
---@return boolean true on success
function M.unzoom()
  if not M.is_in_session() then
    return false
  end
  local _, _, code = herdr_exec({ 'pane', 'zoom', '--off', '--current' })
  return code == 0
end

---@return boolean
function M.unzoom_enabled()
  return config.unzoom_on_nav ~= false
end

---Resize the current Herdr pane in the given direction.
---@param direction '"left"'|'"right"'|'"up"'|'"down"'
---@param amount number
---@return boolean true on success
function M.resize_pane(direction, amount)
  if not M.is_in_session() then
    return false
  end
  local amount_str = string.format('%.4f', amount)
  local _, _, code = herdr_exec({
    'pane', 'resize', '--direction', direction, '--amount', amount_str, '--current',
  })
  return code == 0
end

---Describe the tab/workspace holding the focused pane, in one CLI call.
---@param axis '"tab"'|'"workspace"'
---@return table|nil { id, workspace_id, zoomed, pane_count }
function M.current_entity_info(axis)
  if not M.is_in_session() then
    return nil
  end
  local stdout, _, code = herdr_exec({ 'pane', 'layout', '--current' })
  local result = decode_result(stdout, code)
  local layout = result and result.layout
  if type(layout) ~= 'table' then
    return nil
  end
  local id_field = axis == 'tab' and 'tab_id' or 'workspace_id'
  local id = layout[id_field]
  if type(id) ~= 'string' then
    return nil
  end
  return {
    id = id,
    workspace_id = layout.workspace_id,
    zoomed = layout.zoomed == true,
    pane_count = type(layout.panes) == 'table' and #layout.panes or 1,
  }
end

---List every tab (all workspaces) or every workspace known to the server.
---@param axis '"tab"'|'"workspace"'
---@return table|nil
function M.entity_list(axis)
  if not M.is_in_session() then
    return nil
  end
  local cmd = axis == 'tab' and { 'tab', 'list' } or { 'workspace', 'list' }
  local stdout, _, code = herdr_exec(cmd)
  local result = decode_result(stdout, code)
  if type(result) ~= 'table' then
    return nil
  end
  local list = axis == 'tab' and result.tabs or result.workspaces
  return type(list) == 'table' and list or nil
end

---Resolve the sibling one step away along the axis, mirroring
---scripts/nav.sh's own algorithm exactly: an in-range neighbor is returned
---directly (no wrap needed); past the end, a sibling is only returned when
---`wrap` is true, via modulo wraparound. Returns (target, wrapped) so the
---caller knows whether nav.sh's "walk to the far edge" landing behavior
---applies (nav.sh only does that in the wrapped case).
---@param entities table decoded tab/workspace list
---@param scope_workspace_id string workspace to restrict a tab search to (ignored for the workspace axis)
---@param current_id string id of the tab/workspace to move away from
---@param direction '"left"'|'"right"'|'"up"'|'"down"'
---@param axis '"tab"'|'"workspace"'
---@param wrap boolean
---@return string|nil target, boolean wrapped
function M.sibling_entity_id(entities, scope_workspace_id, current_id, direction, axis, wrap)
  local id_field = axis == 'tab' and 'tab_id' or 'workspace_id'
  local ordered, index = {}, nil
  for _, entity in ipairs(entities) do
    local in_scope = axis == 'workspace'
      or (type(entity) == 'table' and entity.workspace_id == scope_workspace_id)
    if type(entity) == 'table' and in_scope and type(entity[id_field]) == 'string' then
      ordered[#ordered + 1] = entity[id_field]
      if entity[id_field] == current_id then
        index = #ordered
      end
    end
  end
  if not index or #ordered == 0 then
    return nil, false
  end

  local offset = OFFSET[direction] or 1
  local next_index = index + offset
  if next_index >= 1 and next_index <= #ordered then
    return ordered[next_index], false
  end
  if not wrap then
    return nil, false
  end
  local wrapped_index = ((next_index - 1) % #ordered) + 1
  return ordered[wrapped_index], true
end

---Focus a tab or workspace by id.
---@param target string
---@param axis '"tab"'|'"workspace"'
---@return boolean true on success
function M.focus_entity(target, axis)
  if not M.is_in_session() then
    return false
  end
  local cmd = axis == 'tab' and { 'tab', 'focus', target } or { 'workspace', 'focus', target }
  local _, _, code = herdr_exec(cmd)
  return code == 0
end

---Repeatedly focus in `direction` from the server's current focus until
---there is no neighbor left (landing on the extreme pane on that side).
---Mirrors scripts/lib.sh's walk_to_edge.
---@param direction '"left"'|'"right"'|'"up"'|'"down"'
---@param max number|nil bound on the number of steps (default 64)
function M.walk_to_edge(direction, max)
  if not M.is_in_session() then
    return
  end
  for _ = 1, (max or 64) do
    local _, _, code = herdr_exec({ 'pane', 'focus', '--direction', direction, '--current' })
    if code ~= 0 then
      break
    end
  end
end

M.REVERSE = REVERSE

return M
