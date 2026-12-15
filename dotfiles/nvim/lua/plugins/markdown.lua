-- Markdown: sin fondo en los headings y sin la regla de largo de linea.
--
-- render-markdown dibuja una barra de color detras de cada heading; sobre un
-- fondo claro se ve como un resaltador roto. Con border y sin background se
-- lee bien. MD013 (line-length) molesta en las tablas y en la chuleta.
return {
  {
    "MeanderingProgrammer/render-markdown.nvim",
    opts = {
      -- El preset "obsidian" imita la UI de Obsidian: oculta el marcado y
      -- dibuja los titulos. Sin preset el plugin no dibuja nada.
      preset = "obsidian",
      heading = {
        -- `backgrounds` NO es un booleano: es `string[]`, la lista de grupos
        -- cuyo color de fondo se usa por nivel (`clamp` por level). Poner
        -- `false` hace que el plugin arme `{ fg, false }` en virt_text y nvim
        -- rechaza el extmark ("Invalid 'hl_group'"), con lo que el heading
        -- entero desaparece y el `#` queda a la vista. Un grupo sin bg
        -- (`Normal`, transparente en este setup) da heading limpio.
        backgrounds = { "Normal" },
        -- Linea de borde arriba y abajo del titulo, en el color del nivel.
        -- OJO: `border_prefix = true` reintroduce el bug del array
        -- `{ fg, false }` ("Invalid 'hl_group'") y el titulo desaparece.
        border = true,
        width = "block",
        sign = true,
        icons = { "󰲡 ", "󰲣 ", "󰲥 ", "󰲧 ", "󰲩 ", "󰲫 " },
        left_pad = 1,
        right_pad = 1,
      },
      code = {
        -- "language" = sin fondo pero CON icono y nombre del lenguaje. Con
        -- "normal" el plugin apaga `language = false` y los bloques quedan
        -- todos iguales, sin decir que lenguaje son.
        style = "language",
        border = "none",
        left_pad = 1,
        right_pad = 1,
        language_pad = 1,
      },
      pipe_table = {
        enabled = true,
        -- Bordes redondeados (╭┬╮├┼┤╰┴╯) en vez de la tabla pelada.
        preset = "round",
        cell = "padded",
        grid = false,
      },
      bullet = { enabled = true },
      quote = { enabled = true },
      -- Modo lectura vs edición:
      --   render ON  -> titulos limpios; el marcado del `#` reaparece solo en
      --                 la linea del cursor cuando entras a insert, como el
      --                 live preview de Obsidian.
      --   render OFF -> conceallevel 0, se ve todo crudo para editar.
      win_options = {
        conceallevel = { default = 0, rendered = 3 },
        concealcursor = { default = "", rendered = "n" },
      },
    },
  },
  {
    "mfussenegger/nvim-lint",
    opts = {
      linters = {
        markdownlint = {
          args = { "--disable", "MD013", "--" },
        },
      },
    },
  },
}
