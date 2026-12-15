-- Formateo: quien formatea cada tipo de archivo.
--
-- LazyVim ya trae conform con lua/fish/sh. Esto agrega el resto del stack:
-- Biome para TypeScript/JavaScript/JSON (es el que usan los proyectos) y
-- Prettier para lo que Biome no cubre (CSS, markdown, YAML, HTML).
--
-- Los binarios los instala Mason y LazyVim los pone en el PATH.

return {
  {
    "stevearc/conform.nvim",
    opts = {
      formatters_by_ft = {
        typescript = { "biome" },
        typescriptreact = { "biome" },
        javascript = { "biome" },
        javascriptreact = { "biome" },
        json = { "biome" },
        jsonc = { "biome" },
        css = { "prettier" },
        scss = { "prettier" },
        html = { "prettier" },
        markdown = { "prettier" },
        yaml = { "prettier" },
        toml = { "taplo" },
      },
    },
  },
}
