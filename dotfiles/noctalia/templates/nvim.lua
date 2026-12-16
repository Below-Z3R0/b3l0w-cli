-- Generado por Noctalia en cada cambio de tema. No editar a mano.
--
-- Fondo solido con el mismo color que kitty: con el wallpaper detras, los
-- parrafos y las tablas se perdian. Los flotantes usan surface_container.
local function h(group, opts)
  vim.api.nvim_set_hl(0, group, opts)
end

local bg = "NONE"

-- Limpia lo que haya dejado el colorscheme anterior (tokyonight) para no
-- mezclar dos paletas en los grupos que no tocamos.
vim.cmd("highlight clear")
vim.g.colors_name = "noctalia"

h("Normal", { fg = "{{ colors.on_surface.dark.hex }}", bg = bg })
h("NormalNC", { fg = "{{ colors.on_surface.dark.hex }}", bg = bg })
-- Los flotantes los transparenta transparent.nvim; aca solo el color base.
h("NormalFloat", { fg = "{{ colors.on_surface.dark.hex }}", bg = bg })
h("FloatBorder", { fg = "{{ colors.outline.dark.hex }}", bg = bg })
h("WinSeparator", { fg = "{{ colors.outline_variant.dark.hex }}", bg = bg })

h("Comment", { fg = "{{ colors.on_surface_variant.dark.hex }}", italic = true })
h("Keyword", { fg = "{{ colors.primary.dark.hex }}" })
h("Statement", { fg = "{{ colors.primary.dark.hex }}" })
h("Conditional", { fg = "{{ colors.primary.dark.hex }}" })
h("Repeat", { fg = "{{ colors.primary.dark.hex }}" })
h("Function", { fg = "{{ colors.secondary.dark.hex }}" })
h("String", { fg = "{{ colors.tertiary.dark.hex }}" })
h("Number", { fg = "{{ colors.tertiary.dark.hex }}" })
h("Boolean", { fg = "{{ colors.tertiary.dark.hex }}" })
h("Constant", { fg = "{{ colors.tertiary.dark.hex }}" })
h("Type", { fg = "{{ colors.primary_container.dark.hex }}" })
h("Identifier", { fg = "{{ colors.on_surface.dark.hex }}" })
h("Operator", { fg = "{{ colors.on_surface_variant.dark.hex }}" })
h("Delimiter", { fg = "{{ colors.on_surface_variant.dark.hex }}" })
h("Special", { fg = "{{ colors.secondary.dark.hex }}" })
h("PreProc", { fg = "{{ colors.secondary.dark.hex }}" })

h("Error", { fg = "{{ colors.error.dark.hex }}" })
h("ErrorMsg", { fg = "{{ colors.error.dark.hex }}" })
h("WarningMsg", { fg = "{{ colors.tertiary.dark.hex }}" })
h("DiagnosticError", { fg = "{{ colors.error.dark.hex }}" })
h("DiagnosticWarn", { fg = "{{ colors.tertiary.dark.hex }}" })
h("DiagnosticInfo", { fg = "{{ colors.secondary.dark.hex }}" })
h("DiagnosticHint", { fg = "{{ colors.on_surface_variant.dark.hex }}" })

h("Visual", { bg = "{{ colors.surface_container_high.dark.hex }}", blend = 45 })
h("CursorLine", { bg = "{{ colors.surface_container_low.dark.hex }}", blend = 55 })
h("CursorLineNr", { fg = "{{ colors.primary.dark.hex }}", bold = true })
h("LineNr", { fg = "{{ colors.on_surface_variant.dark.hex }}", bg = bg })
h("SignColumn", { bg = bg })
h("EndOfBuffer", { fg = bg, bg = bg })
h("Folded", { fg = "{{ colors.on_surface_variant.dark.hex }}", bg = "{{ colors.surface_container_low.dark.hex }}" })

-- Pmenu tambien sin fondo: lo limpia transparent.nvim.
h("Pmenu", { fg = "{{ colors.on_surface.dark.hex }}", bg = bg })
h("PmenuSel", { fg = "{{ colors.on_primary_container.dark.hex }}", bg = "{{ colors.primary_container.dark.hex }}" })
h("PmenuSbar", { bg = "{{ colors.surface_container.dark.hex }}" })
h("PmenuThumb", { bg = "{{ colors.outline_variant.dark.hex }}" })

-- Statusline y pestañas sin fondo: el fondo lo pone kitty + el wallpaper.
h("StatusLine", { fg = "{{ colors.on_surface_variant.dark.hex }}", bg = bg })
h("StatusLineNC", { fg = "{{ colors.outline.dark.hex }}", bg = bg })
h("TabLine", { fg = "{{ colors.outline.dark.hex }}", bg = bg })
h("TabLineSel", { fg = "{{ colors.primary.dark.hex }}", bg = bg, bold = true, underline = true })

h("Search", { fg = "{{ colors.on_primary.dark.hex }}", bg = "{{ colors.primary.dark.hex }}" })
h("IncSearch", { fg = "{{ colors.on_primary.dark.hex }}", bg = "{{ colors.primary.dark.hex }}" })
h("MatchParen", { fg = "{{ colors.tertiary.dark.hex }}", bold = true })
h("Directory", { fg = "{{ colors.primary.dark.hex }}" })
h("Title", { fg = "{{ colors.primary.dark.hex }}", bold = true })
h("Todo", { fg = "{{ colors.tertiary.dark.hex }}", bold = true })

h("DiffAdd", { fg = "{{ colors.tertiary.dark.hex }}" })
h("DiffChange", { fg = "{{ colors.secondary.dark.hex }}" })
h("DiffDelete", { fg = "{{ colors.error.dark.hex }}" })
h("GitSignsAdd", { fg = "{{ colors.tertiary.dark.hex }}" })
h("GitSignsChange", { fg = "{{ colors.secondary.dark.hex }}" })
h("GitSignsDelete", { fg = "{{ colors.error.dark.hex }}" })

h("TelescopeNormal", { fg = "{{ colors.on_surface.dark.hex }}", bg = "{{ colors.surface_container.dark.hex }}" })
h("TelescopeBorder", { fg = "{{ colors.outline.dark.hex }}", bg = "{{ colors.surface_container.dark.hex }}" })
h("TelescopeSelection", { fg = "{{ colors.on_primary_container.dark.hex }}", bg = "{{ colors.primary_container.dark.hex }}" })

h("WhichKey", { fg = "{{ colors.primary.dark.hex }}" })
h("WhichKeyDesc", { fg = "{{ colors.on_surface.dark.hex }}" })

h("Cursor", { fg = bg, bg = "{{ colors.primary.dark.hex }}" })
h("CursorColumn", { bg = "{{ colors.surface_container_low.dark.hex }}" })
h("ColorColumn", { bg = "{{ colors.surface_container_low.dark.hex }}" })
h("MsgArea", { fg = "{{ colors.on_surface.dark.hex }}" })
h("Question", { fg = "{{ colors.primary.dark.hex }}" })
h("MoreMsg", { fg = "{{ colors.primary.dark.hex }}" })
h("ModeMsg", { fg = "{{ colors.primary.dark.hex }}" })
h("QuickFixLine", { bg = "{{ colors.surface_container_high.dark.hex }}" })
h("DiffText", { bg = "{{ colors.surface_container_high.dark.hex }}" })

-- render-markdown sin fondos: con transparencia cualquier bloque de color se
-- ve como una caja. Solo color de texto y bordes finos.
h("RenderMarkdownH1", { fg = "{{ colors.primary.dark.hex }}", bold = true })
h("RenderMarkdownH2", { fg = "{{ colors.secondary.dark.hex }}", bold = true })
h("RenderMarkdownH3", { fg = "{{ colors.tertiary.dark.hex }}", bold = true })
h("RenderMarkdownH4", { fg = "{{ colors.primary.dark.hex }}", bold = true })
h("RenderMarkdownH5", { fg = "{{ colors.secondary.dark.hex }}", bold = true })
h("RenderMarkdownH6", { fg = "{{ colors.tertiary.dark.hex }}", bold = true })
h("RenderMarkdownCode", { fg = "{{ colors.on_surface.dark.hex }}" })
h("RenderMarkdownCodeInline", { fg = "{{ colors.primary_container.dark.hex }}" })
h("RenderMarkdownTableHead", { fg = "{{ colors.primary.dark.hex }}", bold = true })
h("RenderMarkdownTableRow", { fg = "{{ colors.on_surface_variant.dark.hex }}" })
h("RenderMarkdownQuote", { fg = "{{ colors.on_surface_variant.dark.hex }}" })
h("RenderMarkdownBullet", { fg = "{{ colors.primary.dark.hex }}" })
h("RenderMarkdownLink", { fg = "{{ colors.primary.dark.hex }}", underline = true })
h("RenderMarkdownChecked", { fg = "{{ colors.tertiary.dark.hex }}" })
h("RenderMarkdownUnchecked", { fg = "{{ colors.on_surface_variant.dark.hex }}" })
