package settingscli

import (
	"bytes"
	"encoding/json"
	"fmt"

	"github.com/Below-Z3R0/b3l0w-cli/internal/plugins/settings"
)

// writeRawJSON emite un objeto JSON ya serializado (el que devuelve el CLI)
// sin reescribirlo, para que el contrato de la tienda sea exactamente el del
// comando de b3l0w subyacente.
func (app *app) writeRawJSON(raw json.RawMessage) int {
	trimmed := bytes.TrimSpace(raw)
	if len(trimmed) == 0 {
		return app.fail(settings.Usagef("respuesta vacía del CLI"))
	}
	if _, err := fmt.Fprintln(app.out, string(trimmed)); err != nil {
		fmt.Fprintln(app.err, "error de salida:", err)
		return settings.ExitUsage
	}
	return settings.ExitOK
}

// runCatalog despacha `settings catalog apps|plugins|services|system` y las
// mutaciones `catalog install|uninstall <name> [--yes]`.
func (app *app) runCatalog(args []string) int {
	if len(args) == 0 {
		return app.usageErr("falta el subcomando de catalog")
	}
	command, rest := args[0], args[1:]
	switch command {
	case "apps", "plugins", "services", "system":
		if len(parseArgs(rest).pos) != 0 {
			return app.usageErr(fmt.Sprintf("uso: b3l0w settings catalog %s", command))
		}
		raw, err := app.backend.Catalog(command)
		if err != nil {
			return app.fail(err)
		}
		return app.writeRawJSON(raw)
	case "install", "uninstall":
		flags := parseArgs(rest, "yes")
		if len(flags.pos) != 1 {
			return app.usageErr(fmt.Sprintf("uso: b3l0w settings catalog %s <name> [--yes]", command))
		}
		if err := flags.missingErr(); err != nil {
			return app.fail(settings.Usagef("%v", err))
		}
		var result settings.StoreAction
		var err error
		if command == "install" {
			result, err = app.backend.CatalogInstall(flags.pos[0], flags.bools["yes"])
		} else {
			result, err = app.backend.CatalogUninstall(flags.pos[0], flags.bools["yes"])
		}
		if err != nil {
			return app.fail(err)
		}
		return app.writeJSON(result)
	default:
		return app.usageErr(fmt.Sprintf("subcomando de catalog desconocido: %s", command))
	}
}

// runUpdate despacha `settings update check|status|doctor|channel [name]`.
func (app *app) runUpdate(args []string) int {
	if len(args) == 0 {
		return app.usageErr("falta el subcomando de update")
	}
	command, rest := args[0], args[1:]
	switch command {
	case "check", "status", "doctor":
		if len(parseArgs(rest).pos) != 0 {
			return app.usageErr(fmt.Sprintf("uso: b3l0w settings update %s", command))
		}
		var raw json.RawMessage
		var err error
		switch command {
		case "check":
			raw, err = app.backend.UpdateCheck()
		case "status":
			raw, err = app.backend.UpdateStatus()
		default:
			raw, err = app.backend.UpdateDoctor()
		}
		if err != nil {
			return app.fail(err)
		}
		return app.writeRawJSON(raw)
	case "channel":
		flags := parseArgs(rest)
		if len(flags.pos) > 1 {
			return app.usageErr("uso: b3l0w settings update channel [stable|edge]")
		}
		if err := flags.missingErr(); err != nil {
			return app.fail(settings.Usagef("%v", err))
		}
		name := ""
		if len(flags.pos) == 1 {
			name = flags.pos[0]
		}
		raw, err := app.backend.UpdateChannel(name)
		if err != nil {
			return app.fail(err)
		}
		return app.writeRawJSON(raw)
	default:
		return app.usageErr(fmt.Sprintf("subcomando de update desconocido: %s", command))
	}
}
