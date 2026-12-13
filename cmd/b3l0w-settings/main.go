// b3l0w-settings es la extensión de ajustes de b3l0w: único escritor de la
// config de Umbriel y de los presets de Noctalia. El plugin de Noctalia la
// invoca como `b3l0w settings ...`.
package main

import (
	"os"

	settingscli "github.com/Below-Z3R0/b3l0w-cli/internal/plugins/settings/cli"
)

func main() { os.Exit(settingscli.Run(os.Args[1:])) }
