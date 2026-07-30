---Resize logic: seamless resize between Neovim splits and Herdr panes.
---
---Mental model (same as smart-splits.nvim / herdr-splits.nvim):
---  The direction (up/down/left/right) is which way to move the split border.
---  The +/- operator depends on whether current window is above/below or
---  left/right of the neighbor being resized against.
---
---When at a Neovim edge with no neighbor in that direction, and the window
---fills the terminal, the resize is forwarded to Herdr.
---@class HerdrEdgeNavResize
local M = {}

local config = require('herdr-edge-nav.config')
local herdr = require('herdr-edge-nav.herdr')
local win = require('herdr-edge-nav.win')

M.is_resizing = false

---Compute the +/- operator for a vertical resize.
---@param direction '"up"'|'"down"'
---@return '"+""'|'"-""'
local function compute_vertical(direction)
  local pos = win.win_position(direction)
  if pos == 'start' or pos == 'middle' then
    return direction == 'down' and '+' or '-'
  end
  return direction == 'down' and '-' or '+'
end

---Compute the +/- operator for a horizontal resize.
---@param direction '"left"'|'"right"'
---@return '"+""'|'"-""'
local function compute_horizontal(direction)
  local pos = win.win_position(direction)
  if pos == 'start' or pos == 'middle' then
    return direction == 'right' and '+' or '-'
  end
  return direction == 'right' and '-' or '+'
end

---Herdr resize ratio default for a direction, matching scripts/resize.sh's
---own per-axis amounts (0.01 for left/right, 0.02 for up/down).
---@param direction '"left"'|'"right"'|'"up"'|'"down"'
---@return number
local function default_herdr_amount(direction)
  if direction == 'left' or direction == 'right' then
    return config.default_amount_lr
  end
  return config.default_amount_ud
end

---Resize in a direction.
---@param direction '"left"'|'"right"'|'"up"'|'"down"'
---@param amount number|nil Override amount in Herdr ratio (when delegated) or Neovim cells (when native). When nil, uses the direction's default amount times vim.v.count1.
function M.resize(direction, amount)
  local count = vim.v.count1
  local has_explicit = amount ~= nil

  -- Embedded floating sidebars: refuse to resize, the picker owns its own dimensions.
  if win.is_embedded_floating_window() then
    return
  end

  -- Floating windows: forward to Herdr.
  if win.is_floating() then
    local ratio = has_explicit and amount or (count * default_herdr_amount(direction))
    herdr.resize_pane(direction, ratio)
    return
  end

  -- Delegate to Herdr ONLY when at both Neovim edges in this dimension AND
  -- the window fills the terminal.
  local delegate = false
  local in_sidebar = win.is_ignored_or_preview()
  if direction == 'left' or direction == 'right' then
    delegate = win.is_full_width() and win.at_left_edge() and win.at_right_edge() and herdr.is_in_session()
  else
    delegate = win.is_full_height() and win.at_top_edge() and win.at_bottom_edge() and herdr.is_in_session()
  end
  if delegate and in_sidebar and not win.is_command_line_window() then
    delegate = false
  end

  if delegate and herdr.current_pane_is_zoomed() then
    delegate = false
  end

  if delegate then
    local ratio = (has_explicit and amount < 1) and amount or (count * default_herdr_amount(direction))
    herdr.resize_pane(direction, ratio)
    return
  end

  -- Native Neovim resize.
  local cells = has_explicit and math.floor(amount) or (count * config.neovim_amount)
  if cells <= 0 then
    cells = 1
  end

  local is_horiz = direction == 'left' or direction == 'right'
  local op = is_horiz and compute_horizontal(direction) or compute_vertical(direction)

  if is_horiz then
    pcall(vim.cmd, 'vertical resize ' .. op .. cells)
  else
    pcall(vim.cmd, 'resize ' .. op .. cells)
  end
end

return M
