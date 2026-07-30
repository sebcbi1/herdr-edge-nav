---herdr-edge-nav — Seamless navigation and resizing between Neovim splits
---and Herdr panes, tabs, and workspaces.
---
---No setup() call is required: installing the plugin is enough.
---plugin/herdr-edge-nav.lua calls setup() automatically when HERDR_ENV=='1',
---reading whichever `ctrl+left`-style chords are already bound to
---herdr-edge-nav's actions in ~/.config/herdr/config.toml and wiring up
---matching Neovim keymaps. ~/.config/herdr/config.toml stays the single
---source of truth for which keys are bound; nothing is written back to it.
---
---setup(opts) remains available as an optional escape hatch for power users
---who want to override non-derived defaults (ignored_filetypes, at_edge,
---neovim_amount, ...).

local config = require('herdr-edge-nav.config')
local nav = require('herdr-edge-nav.nav')
local resize_mod = require('herdr-edge-nav.resize')

local M = {}

local DIRECTIONS = { 'left', 'down', 'up', 'right' }

---@param direction '"left"'|'"right"'|'"up"'|'"down"'
---@param amount number|nil
local function make_resize_fn(direction)
  return function(amount)
    resize_mod.is_resizing = true
    local cur_win = vim.api.nvim_get_current_win()
    local ok, err = pcall(resize_mod.resize, direction, amount)
    if not ok then
      vim.notify('herdr-edge-nav: resize_' .. direction .. ' failed: ' .. tostring(err), vim.log.levels.ERROR)
    end
    pcall(vim.api.nvim_set_current_win, cur_win)
    resize_mod.is_resizing = false
  end
end

---@param direction '"left"'|'"right"'|'"up"'|'"down"'
local function make_move_fn(direction)
  return function(opts)
    resize_mod.is_resizing = false
    local ok, err = pcall(nav.move_cursor, direction, opts)
    if not ok then
      vim.notify('herdr-edge-nav: move_cursor_' .. direction .. ' failed: ' .. tostring(err), vim.log.levels.ERROR)
    end
  end
end

for _, direction in ipairs(DIRECTIONS) do
  M['resize_' .. direction] = make_resize_fn(direction)
  M['move_cursor_' .. direction] = make_move_fn(direction)
end

---Apply configuration and (re)derive Neovim keymaps from whichever
---`herdr-edge-nav.nav-*`/`herdr-edge-nav.resize-*` actions are bound in
---config.toml. Safe to call more than once; opts is an optional escape
---hatch and is never required.
---@param opts table|nil
function M.setup(opts)
  config.setup(opts)
  config.read_edge_nav_conf()

  local action_keys = config.read_action_keys()
  local action_fn = {
    ['nav-left'] = M.move_cursor_left,
    ['nav-down'] = M.move_cursor_down,
    ['nav-up'] = M.move_cursor_up,
    ['nav-right'] = M.move_cursor_right,
    ['resize-left'] = M.resize_left,
    ['resize-down'] = M.resize_down,
    ['resize-up'] = M.resize_up,
    ['resize-right'] = M.resize_right,
  }
  local action_desc = {
    ['nav-left'] = 'Navigate left (Herdr edge nav)',
    ['nav-down'] = 'Navigate down (Herdr edge nav)',
    ['nav-up'] = 'Navigate up (Herdr edge nav)',
    ['nav-right'] = 'Navigate right (Herdr edge nav)',
    ['resize-left'] = 'Resize left (Herdr edge nav)',
    ['resize-down'] = 'Resize down (Herdr edge nav)',
    ['resize-up'] = 'Resize up (Herdr edge nav)',
    ['resize-right'] = 'Resize right (Herdr edge nav)',
  }

  for action_id, chord in pairs(action_keys) do
    local fn = action_fn[action_id]
    if fn then
      local lhs = config.herdr_key_to_nvim(chord)
      if lhs then
        vim.keymap.set('n', lhs, function() fn() end, { desc = action_desc[action_id] })
      else
        vim.notify(
          ('herdr-edge-nav: could not translate chord %q bound to %s, skipping'):format(chord, action_id),
          vim.log.levels.WARN
        )
      end
    end
  end
end

---Append a filetype to ignored_filetypes at runtime (de-duped).
---@param name string
---@return boolean true if added, false if already present
function M.add_ignored_filetype(name)
  for _, v in ipairs(config.ignored_filetypes) do
    if v == name then
      return false
    end
  end
  table.insert(config.ignored_filetypes, name)
  return true
end

---Append a buftype to ignored_buftypes at runtime (de-duped).
---@param name string
---@return boolean true if added, false if already present
function M.add_ignored_buftype(name)
  for _, v in ipairs(config.ignored_buftypes) do
    if v == name then
      return false
    end
  end
  table.insert(config.ignored_buftypes, name)
  return true
end

return M
