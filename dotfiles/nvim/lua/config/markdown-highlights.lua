-- Colores de markdown para el render.
--
-- El colorscheme de Noctalia no define los grupos de treesitter de markdown
-- (`@markup.heading.1`, `@markup.link`, etc.), asi que los titulos, links y
-- codigo inline se veian del mismo blanco que el texto y el render quedaba
-- plano. Aca se definen tomando el color de los grupos que render-markdown ya
-- calcula desde el tema (`RenderMarkdownH1`..`H6`, `RenderMarkdownLink`,
-- `RenderMarkdownQuote`), en vez de hardcodear hex: si cambia la paleta o el
-- modo claro/oscuro, esto la sigue.
local M = {}

local function fg(nombre)
  local hl = vim.api.nvim_get_hl(0, { name = nombre })
  return hl.fg
end

local function set(grupo, opts)
  vim.api.nvim_set_hl(0, grupo, opts)
end

function M.apply()
  -- render-markdown define sus grupos al configurarse. Si todavia no existen,
  -- `fg()` devuelve nil y setear un grupo sin color lo deja vacio: se sale y
  -- se reintenta en el proximo FileType.
  local base = fg("RenderMarkdownH1")
  if not base then
    return
  end

  -- Titulos: un color por nivel, en negrita. Es lo que separa un .md legible
  -- de uno que se ve como texto plano.
  local niveles = { "H1", "H2", "H3", "H4", "H5", "H6" }
  for i, nivel in ipairs(niveles) do
    set("@markup.heading." .. i, { fg = fg("RenderMarkdown" .. nivel) or base, bold = true })
  end
  set("@markup.heading", { fg = base, bold = true })

  -- Enfasis
  set("@markup.strong", { bold = true })
  set("@markup.italic", { italic = true })
  set("@markup.strikethrough", { fg = fg("RenderMarkdownQuote"), strikethrough = true })

  -- Links: el texto en color de link y subrayado, la URL en gris.
  set("@markup.link", { fg = fg("RenderMarkdownLink"), underline = true })
  set("@markup.link.label", { fg = fg("RenderMarkdownLink") })
  set("@markup.link.url", { fg = fg("RenderMarkdownQuote"), underline = true })

  -- Codigo inline: mismo color que los bullets, que ya es el acento del tema.
  set("@markup.raw", { fg = fg("RenderMarkdownBullet") })
  set("@markup.raw.markdown_inline", { fg = fg("RenderMarkdownBullet") })

  -- Citas y listas
  set("@markup.quote", { fg = fg("RenderMarkdownQuote"), italic = true })
  set("@markup.list", { fg = fg("RenderMarkdownBullet") })
end

-- Los highlights se recalculan cuando cambia el colorscheme; sin esto, cambiar
-- de modo en Noctalia dejaba los titulos con el color del tema anterior.
-- El FileType es el que realmente funciona: es el momento en que el plugin ya
-- definio sus grupos.
vim.api.nvim_create_autocmd("ColorScheme", {
  callback = function()
    M.apply()
  end,
})

vim.api.nvim_create_autocmd("FileType", {
  pattern = "markdown",
  callback = function()
    M.apply()
  end,
})

M.apply()

return M
