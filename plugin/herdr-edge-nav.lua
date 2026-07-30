-- herdr-edge-nav plugin bootstrap.
-- Installing the plugin is enough -- no setup() call required. Outside a
-- Herdr session this is a complete no-op (zero keymaps, zero subprocess
-- calls). Inside one, it reads whichever chords are bound to
-- herdr-edge-nav's actions in ~/.config/herdr/config.toml and wires up
-- matching Neovim keymaps automatically.

if vim.g.loaded_herdr_edge_nav then
  return
end
vim.g.loaded_herdr_edge_nav = true

if vim.env.HERDR_ENV ~= '1' then
  return
end

require('herdr-edge-nav').setup()
