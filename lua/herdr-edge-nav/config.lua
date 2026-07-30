---herdr-edge-nav config: reads Herdr's own config files instead of writing
---one. `~/.config/herdr/config.toml` stays the single source of truth for
---*which chords* trigger nav/resize (read_action_keys + herdr_key_to_nvim);
---the plugin's own `herdr-edge-nav.conf` (already written/read by
---scripts/lib.sh) supplies the edge-crossing policy
---(traverse-tabs/traverse-workspace/wrap), plus one Neovim-only addition,
---`unzoom_on_nav`, that the bash side has no use for and simply ignores.
---@class HerdrEdgeNavConfig
local M = {}

---@field default_amount number Resize amount as Herdr ratio, matches scripts/resize.sh's per-axis default
---@field neovim_amount number Resize amount for native Neovim resizes (integer cells)
---@field at_edge 'wrap'|'stop'|'split'|function Neovim window-edge behavior
---@field ignored_buftypes string[] Buffer types ignored during nav/resize
---@field ignored_filetypes string[] Filetypes ignored during nav/resize
---@field move_cursor_same_row boolean Keep cursor on same screen row when moving left/right
---@field herdr_bin string|nil Path to herdr binary (auto-detected if nil)
---@field floating_zindex_max number Threshold below which a floating window's zindex classifies it as an embedded sidebar
---@field ignore_previewwindows boolean If true, previewwindow windows (e.g. dadbod `.dbout`) are treated as sidebars
---@field traverse_tabs boolean From herdr-edge-nav.conf `traverse-tabs` (default true)
---@field traverse_workspace boolean From herdr-edge-nav.conf `traverse-workspace` (default true)
---@field wrap boolean From herdr-edge-nav.conf `wrap` (default true)
---@field unzoom_on_nav boolean Neovim-only: auto-unzoom before navigating away from a zoomed pane (default true)
local defaults = {
  default_amount_lr = 0.01, -- matches scripts/resize.sh's left/right amount
  default_amount_ud = 0.02, -- matches scripts/resize.sh's up/down amount
  neovim_amount = 3,
  at_edge = 'wrap',
  ignored_buftypes = { 'nofile', 'quickfix', 'prompt', 'help', 'terminal' },
  ignored_filetypes = {
    'NvimTree',
    'neo-tree',
    'snacks_dashboard',
    'snacks_explorer',
    'snacks_picker',
    'dadbod-ui',
    'dbout',
    'aerial',
    'Outline',
    'Trouble',
    'quickfix',
  },
  move_cursor_same_row = false,
  herdr_bin = nil,
  floating_zindex_max = 50,
  ignore_previewwindows = false,
  traverse_tabs = true,
  traverse_workspace = true,
  wrap = true,
  unzoom_on_nav = true,
}

for k, v in pairs(defaults) do
  M[k] = v
end

---Apply non-derived user overrides on top of the defaults. Optional escape
---hatch for power users — never required; setup() with no opts (or no
---setup() call at all, since plugin/herdr-edge-nav.lua invokes it
---automatically) already wires up whatever config.toml has bound.
---@param opts table|nil
function M.setup(opts)
  if not opts then
    return
  end
  local merged = vim.tbl_deep_extend('force', M, opts)
  for k, v in pairs(merged) do
    M[k] = v
  end
end

---Path to Herdr's own config.toml (the single source of truth for which
---chords are bound to herdr-edge-nav's actions).
---@return string
function M.herdr_config_path()
  if vim.env.HERDR_CONFIG_PATH and vim.env.HERDR_CONFIG_PATH ~= '' then
    return vim.env.HERDR_CONFIG_PATH
  end
  return (vim.env.HOME or vim.fn.expand('~')) .. '/.config/herdr/config.toml'
end

---Path to herdr-edge-nav's own plugin conf (same file scripts/lib.sh reads
---via $HERDR_PLUGIN_CONFIG_DIR, falling back to the same default directory).
---@return string
function M.edge_nav_conf_path()
  if vim.env.HERDR_PLUGIN_CONFIG_DIR and vim.env.HERDR_PLUGIN_CONFIG_DIR ~= '' then
    return vim.env.HERDR_PLUGIN_CONFIG_DIR .. '/herdr-edge-nav.conf'
  end
  return (vim.env.HOME or vim.fn.expand('~'))
    .. '/.config/herdr/plugins/config/herdr-edge-nav/herdr-edge-nav.conf'
end

local function unquote(value)
  return value:match('^"(.-)"%s*$') or value:match("^'(.-)'%s*$") or value:match('^(%S+)')
end

---Scan config.toml for [[keys.command]] blocks bound to one of
---herdr-edge-nav's 8 actions (`type = "plugin_action"`, `command =
---"herdr-edge-nav.<action>"`). Only direct (non-prefix) chords make sense
---here — see README for that scope boundary.
---@return table<string, string> action_id -> herdr chord (e.g. "nav-left" -> "ctrl+left")
function M.read_action_keys()
  local f = io.open(M.herdr_config_path(), 'r')
  if not f then
    return {}
  end

  local result = {}
  local in_block, key, ctype, command = false, nil, nil, nil
  for line in f:lines() do
    local stripped = line:match('^%s*(.-)%s*$')
    if not stripped:match('^#') then
      if stripped == '[[keys.command]]' then
        in_block, key, ctype, command = true, nil, nil, nil
      elseif in_block and stripped:match('^%[') then
        in_block = false
      elseif in_block then
        local k = stripped:match('^key%s*=%s*(.+)$')
        if k then
          key = unquote(k)
        end
        local t = stripped:match('^type%s*=%s*(.+)$')
        if t then
          ctype = unquote(t)
        end
        local c = stripped:match('^command%s*=%s*(.+)$')
        if c then
          command = unquote(c)
          if ctype == 'plugin_action' and key and command then
            local action = command:match('^herdr%-edge%-nav%.(.+)$')
            if action then
              result[action] = key
            end
          end
        end
      end
    end
  end
  f:close()
  return result
end

-- Herdr modifier token -> Neovim keymap modifier prefix. `hyper` has no
-- Neovim keycode representation and is intentionally unsupported.
local MOD_TO_NVIM = {
  ctrl = 'C', control = 'C',
  shift = 'S',
  alt = 'M', option = 'M', meta = 'M',
  cmd = 'D', command = 'D', super = 'D',
}

-- Herdr special key name -> Neovim key name, mirroring the exact match arms
-- in Herdr's own `parse_key_combo` (src/config/keybinds.rs).
local SPECIAL_TO_NVIM = {
  space = 'Space',
  enter = 'CR', ['return'] = 'CR',
  esc = 'Esc', escape = 'Esc',
  tab = 'Tab',
  backspace = 'BS', bs = 'BS',
  left = 'Left', right = 'Right', up = 'Up', down = 'Down',
  minus = '-', comma = ',', period = '.', slash = '/', backslash = '\\',
  quote = "'", double_quote = '"', ['double-quote'] = '"',
  semicolon = ';', colon = ':', percent = '%', ampersand = '&',
  backtick = '`', plus = '+',
}

---Translate a Herdr chord (e.g. "ctrl+left", "alt+h", "ctrl+alt+h") into
---Neovim keymap LHS notation (e.g. "<C-Left>", "<M-h>", "<C-M-h>"). Returns
---nil for anything unparseable (e.g. a `hyper` modifier, or a malformed
---chord) so the caller can skip binding it rather than error.
---@param chord string|nil
---@return string|nil
function M.herdr_key_to_nvim(chord)
  if type(chord) ~= 'string' or chord == '' then
    return nil
  end

  local mods, key_token = {}, nil
  for part in chord:gmatch('[^+]+') do
    local lower = part:lower()
    if lower == 'hyper' then
      return nil
    end
    local mod = MOD_TO_NVIM[lower]
    if mod then
      mods[#mods + 1] = mod
    elseif key_token == nil then
      key_token = part
    else
      return nil -- malformed: more than one non-modifier token
    end
  end
  if not key_token then
    return nil
  end

  local lower_key = key_token:lower()
  local key, is_named
  if lower_key:match('^f%d+$') then
    key, is_named = lower_key:upper(), true
  elseif SPECIAL_TO_NVIM[lower_key] then
    key, is_named = SPECIAL_TO_NVIM[lower_key], true
  elseif #key_token == 1 and key_token:match('%u') then
    -- A bare uppercase letter implies Shift, mirroring Herdr's own parser.
    mods[#mods + 1] = 'S'
    key, is_named = key_token:lower(), false
  else
    key, is_named = key_token, false
  end

  if #mods == 0 then
    return is_named and ('<' .. key .. '>') or key
  end
  return '<' .. table.concat(mods, '-') .. '-' .. key .. '>'
end

---Read herdr-edge-nav.conf's edge-crossing policy: `traverse-tabs`,
---`traverse-workspace`, `wrap` (same keys scripts/lib.sh's config_get already
---resolves) plus the Neovim-only `unzoom-on-nav`. Populates M in place;
---missing/unreadable file keeps the built-in defaults.
function M.read_edge_nav_conf()
  local f = io.open(M.edge_nav_conf_path(), 'r')
  if not f then
    return
  end
  for line in f:lines() do
    local k, v = line:match('^%s*([%w%-_]+)%s*=%s*([^%s#]+)')
    if k and v then
      if k == 'traverse-tabs' then
        M.traverse_tabs = (v ~= 'false')
      elseif k == 'traverse-workspace' then
        M.traverse_workspace = (v ~= 'false')
      elseif k == 'wrap' then
        M.wrap = (v ~= 'false')
      elseif k == 'unzoom-on-nav' then
        M.unzoom_on_nav = (v ~= 'false')
      end
    end
  end
  f:close()
end

return M
