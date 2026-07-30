---Navigation logic: seamless movement between Neovim splits and Herdr panes,
---tabs, and workspaces.
---@class HerdrEdgeNavNav
local M = {}

local config = require('herdr-edge-nav.config')
local herdr = require('herdr-edge-nav.herdr')
local win = require('herdr-edge-nav.win')

---Treat the current window as a sidebar that should not be navigated through.
---@return boolean
local function is_sidebar()
  return win.is_ignored_or_preview() or win.is_embedded_floating_window()
end

---Split a new Neovim window using the user's placement preferences.
---@param direction '"left"'|'"right"'|'"up"'|'"down"'
local function split_edge(direction)
  if direction == 'left' or direction == 'right' then
    vim.cmd('vsp')
  else
    vim.cmd('sp')
  end
end

---Tabs (left/right) or workspaces (up/down) — the axis a direction crosses on.
---@param direction '"left"'|'"right"'|'"up"'|'"down"'
---@return '"tab"'|'"workspace"'
local function axis_for_direction(direction)
  return (direction == 'left' or direction == 'right') and 'tab' or 'workspace'
end

---Attempt to cross the Herdr pane-layout boundary once Neovim AND the Herdr
---pane are both at their edge in `direction`, mirroring scripts/nav.sh's own
---algorithm exactly (same traverse-tabs/traverse-workspace/wrap policy from
---herdr-edge-nav.conf). Returns true if it moved focus somewhere, false if
---there was genuinely nothing to do (caller falls back to Neovim's own
---`at_edge` policy).
---@param direction '"left"'|'"right"'|'"up"'|'"down"'
---@param axis '"tab"'|'"workspace"'
---@param opposite '"left"'|'"right"'|'"up"'|'"down"'
---@return boolean handled
local function try_cross_boundary(direction, axis, opposite)
  local traverse = axis == 'tab' and config.traverse_tabs or config.traverse_workspace
  local herdr_wrap = config.wrap

  if not traverse then
    if herdr_wrap then
      herdr.walk_to_edge(opposite, 64)
      return true
    end
    return false
  end

  local entities = herdr.entity_list(axis)
  local current = herdr.current_entity_info(axis)
  if not entities or not current then
    return false
  end

  local target, wrapped =
    herdr.sibling_entity_id(entities, current.workspace_id, current.id, direction, axis, herdr_wrap)
  if not target then
    return false
  end
  if not herdr.focus_entity(target, axis) then
    return false
  end
  if wrapped then
    local landed = herdr.current_entity_info(axis)
    if landed and not landed.zoomed then
      herdr.walk_to_edge(opposite, math.max(landed.pane_count - 1, 0))
    end
  end
  return true
end

---Move cursor between Neovim splits, falling through to Herdr at edges.
---This is the core navigation function.
---@param direction '"left"'|'"right"'|'"up"'|'"down"'
---@param opts table|nil { same_row: boolean|nil, at_edge: string|function|nil }
function M.move_cursor(direction, opts)
  local same_row = config.move_cursor_same_row
  local at_edge_behavior = config.at_edge

  if type(opts) == 'table' then
    if opts.same_row ~= nil then
      same_row = opts.same_row
    end
    if opts.at_edge ~= nil then
      at_edge_behavior = opts.at_edge
    end
  end

  -- Floating windows: forward to Herdr, except embedded sidebars (snacks
  -- explorer float, neo-tree float, aerial float) which should stay put.
  if win.is_floating() and not win.is_embedded_floating_window() then
    herdr.focus_pane(direction)
    return
  end

  local dir_key = win.dir_keys[direction]
  local offset = vim.fn.winline() + vim.api.nvim_win_get_position(0)[1]
  local prev_win = vim.api.nvim_get_current_win()

  local will_wrap = false
  local count = vim.v.count1
  local target_winnr = vim.fn.winnr(count .. dir_key)
  if count > 1 then
    local prev_winnr = vim.fn.winnr((count - 1) .. dir_key)
    will_wrap = target_winnr == prev_winnr
  else
    will_wrap = target_winnr == vim.fn.winnr()
  end

  -- Command-line window (q:, q/, q?): all window commands raise E11 there, so
  -- wincmd/split are never attempted; only cross-into-Herdr / wrap-to-opposite
  -- (both pure subprocess calls) are safe.
  if win.is_command_line_window() then
    if will_wrap and herdr.is_in_session() then
      local at_herdr_edge = herdr.current_pane_at_edge(direction)
      if at_herdr_edge == false then
        herdr.focus_pane(direction)
      elseif at_herdr_edge == true then
        local axis = axis_for_direction(direction)
        local handled = count == 1 and try_cross_boundary(direction, axis, win.reverse_direction[direction])
        if not handled and config.wrap then
          herdr.focus_pane(win.reverse_direction[direction])
        end
      end
    end
    return
  end

  if will_wrap and count == 1 then
    vim.cmd('wincmd ' .. dir_key)
  else
    vim.cmd(count .. 'wincmd ' .. dir_key)
  end

  if vim.api.nvim_get_current_win() ~= prev_win then
    if (direction == 'left' or direction == 'right') and same_row then
      local row = offset - vim.api.nvim_win_get_position(0)[1]
      if row > 0 then
        vim.cmd('normal! ' .. row .. 'H')
      end
    end
    return
  end

  -- At a Neovim edge. Try to cross into Herdr.
  if not herdr.is_in_session() then
    if will_wrap and count == 1 then
      local sidebar = is_sidebar()
      if type(at_edge_behavior) == 'function' then
        at_edge_behavior({
          direction = direction,
          split = function() split_edge(direction) end,
          is_sidebar = sidebar,
          wrap = function()
            vim.cmd('wincmd ' .. win.dir_keys_reverse[direction])
          end,
        })
      elseif at_edge_behavior == 'stop' then
        return
      elseif at_edge_behavior == 'split' then
        if not sidebar then
          split_edge(direction)
        end
      else -- 'wrap' (default)
        if not win.is_embedded_floating_window() then
          vim.cmd('wincmd ' .. win.dir_keys_reverse[direction])
        end
      end
    end
    return
  end

  -- Zoom must be resolved BEFORE the at_herdr_edge check: a zoomed pane fills
  -- the screen and reports itself at every edge, which would make that check
  -- useless until we unzoom.
  if herdr.unzoom_enabled() and herdr.current_pane_is_zoomed() then
    herdr.unzoom()
    vim.cmd('wincmd ' .. dir_key)
    if vim.api.nvim_get_current_win() ~= prev_win then
      if (direction == 'left' or direction == 'right') and same_row then
        local row = offset - vim.api.nvim_win_get_position(0)[1]
        if row > 0 then
          vim.cmd('normal! ' .. row .. 'H')
        end
      end
      return
    end
    -- Still at edge after unzoom; fall through to the Herdr edge check.
  end

  local at_herdr_edge = herdr.current_pane_at_edge(direction)
  if at_herdr_edge == nil then
    if will_wrap and count == 1 and not win.is_embedded_floating_window() then
      vim.cmd('wincmd ' .. win.dir_keys_reverse[direction])
    end
    return
  end

  if not at_herdr_edge then
    local moved = herdr.focus_pane(direction)
    if not moved and will_wrap and count == 1 and not win.is_embedded_floating_window() then
      vim.cmd('wincmd ' .. win.dir_keys_reverse[direction])
    end
    return
  end

  -- At both Neovim AND Herdr edges. `at_edge` stays the outer authority:
  -- 'stop', 'split' and a custom function all take priority over crossing
  -- into a sibling tab/workspace -- only the default 'wrap' arm attempts it.
  if type(at_edge_behavior) == 'function' then
    at_edge_behavior({
      direction = direction,
      split = function() split_edge(direction) end,
      is_sidebar = is_sidebar(),
      wrap = function()
        vim.cmd('wincmd ' .. win.dir_keys_reverse[direction])
      end,
    })
  elseif at_edge_behavior == 'stop' then
    return
  elseif at_edge_behavior == 'split' then
    if not is_sidebar() then
      split_edge(direction)
    end
  else -- 'wrap' (default)
    if will_wrap and count == 1 and not win.is_embedded_floating_window() then
      local axis = axis_for_direction(direction)
      if try_cross_boundary(direction, axis, win.reverse_direction[direction]) then
        return
      end
      vim.cmd('wincmd ' .. win.dir_keys_reverse[direction])
    end
  end
end

return M
