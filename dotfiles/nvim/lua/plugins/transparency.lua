-- Transparencia total: ningun fondo en ninguna vista.
--
-- La idea (sacada de xiyaowong/transparent.nvim, el estandar de la
-- comunidad): recorrer los highlight groups, leer el color actual y volver a
-- escribirlo con bg = NONE, conservando el fg. Se repite varias veces porque
-- los plugins (snacks, lazy, mason, octo) redefinen sus grupos con autocmds
-- despues de que arranca Neovim.
--
-- `clear_prefix` recorre todos los grupos que empiezan con ese nombre, asi no
-- hay que listar uno por uno a mano.

return {
  {
    "xiyaowong/transparent.nvim",
    lazy = false,
    priority = 1000,
    init = function()
      -- Sin esto el plugin arranca apagado y `clear()` no hace nada.
      vim.g.transparent_enabled = true
    end,
    opts = {
      extra_groups = {
        -- Ventanas flotantes y menus
        "NormalFloat",
        "FloatBorder",
        "FloatTitle",
        "Pmenu",
        "PmenuSel",
        "PmenuSbar",
        "PmenuThumb",
        "WinBar",
        "WinBarNC",
        -- Barras
        "StatusLine",
        "StatusLineNC",
        "TabLine",
        "TabLineSel",
        "TabLineFill",
        -- Explorer y pickers de snacks
        "SnacksExplorerNormal",
        "SnacksExplorerTitle",
        "SnacksPickerNormal",
        "SnacksPickerBorder",
        "SnacksPickerTitle",
        "SnacksPickerPrompt",
        "SnacksPickerMatch",
        -- Notificaciones y entrada de comandos
        "SnacksNotifierNormal",
        "SnacksNotifierTitle",
        "SnacksInputNormal",
        "SnacksInputBorder",
      },
      exclude_groups = {},
    },
    config = function(_, opts)
      local transparent = require("transparent")
      transparent.setup(opts)
      -- Un prefijo cubre todos los grupos de ese plugin, incluso los que se
      -- crean al abrirlo por primera vez.
      for _, prefix in ipairs({
        "Snacks",
        "Lazy",
        "Mason",
        "Octo",
        "Trouble",
        "Noice",
        "WhichKey",
        "Notify",
        "BufferLine",
        "RenderMarkdown",
        "BlinkCmp",
        "Cmp",
        "Telescope",
        "Fidget",
      }) do
        transparent.clear_prefix(prefix)
      end

      -- Las ventanas de snacks se pintan al abrirlas, despues de los pases
      -- programados del plugin. Este autocmd las limpia en el momento.
      vim.api.nvim_create_autocmd("User", {
        pattern = { "SnacksPicker", "SnacksExplorer", "SnacksNotifier", "SnacksInput" },
        callback = function()
          require("transparent").clear()
        end,
      })
      vim.api.nvim_create_autocmd({ "BufWinEnter", "WinNew" }, {
        callback = function()
          vim.schedule(function()
            require("transparent").clear()
          end)
        end,
      })
    end,
  },
}
