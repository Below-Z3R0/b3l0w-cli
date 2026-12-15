-- Autocmds are automatically loaded on the VeryLazy event
-- Default autocmds that are always set: https://github.com/LazyVim/LazyVim/blob/main/lua/lazyvim/config/autocmds.lua
--
-- Add any additional autocmds here

-- Neovim 0.11+ habilita los servidores con vim.lsp.enable(), y LazyVim lo
-- hace cuando carga su modulo lsp. Con varios extras importados ese modulo
-- no siempre llega a habilitarlos todos, asi que los habilitamos aca: es
-- idempotente y engancha tambien los buffers ya abiertos.
local servers = {
  "gopls",
  "ts_ls",
  "pyright",
  "jsonls",
  "yamlls",
  "taplo",
  "dockerls",
  "marksman",
  "lua_ls",
}

vim.api.nvim_create_autocmd({ "FileType", "BufReadPost" }, {
  callback = function()
    vim.lsp.enable(servers)
  end,
})

-- Markdown: wrap y linebreak para prosa. `conceallevel` lo maneja
-- render-markdown via `win_options` (una sola fuente de verdad).
vim.api.nvim_create_autocmd("FileType", {
  pattern = { "markdown", "markdown.mdx" },
  callback = function()
    vim.opt_local.wrap = true
    vim.opt_local.linebreak = true
  end,
})

-- Colores de markdown (titulos, links, codigo inline). Ver el archivo: toma
-- los colores del tema en vez de hardcodear hex.
require("config.markdown-highlights")
-- with `vim.api.nvim_create_autocmd`
--
-- Or remove existing autocmds by their group name (which is prefixed with `lazyvim_` for the defaults)
-- e.g. vim.api.nvim_del_augroup_by_name("lazyvim_wrap_spell")
