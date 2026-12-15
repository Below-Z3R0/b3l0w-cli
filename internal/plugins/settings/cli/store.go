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
		if err := flags.missingErr(); err != nil {
			return app.fail(settings.Usagef("%v", err))
		}
		kind, name, err := catalogTarget(command, flags.pos)
		if err != nil {
			return app.fail(err)
		}
		var result settings.StoreAction
		if command == "install" {
			result, err = app.backend.CatalogInstall(kind, name, flags.bools["yes"])
		} else {
			result, err = app.backend.CatalogUninstall(kind, name, flags.bools["yes"])
		}
		if err != nil {
			return app.fail(err)
		}
		return app.writeJSON(result)
	default:
		return app.usageErr(fmt.Sprintf("subcomando de catalog desconocido: %s", command))
	}
}

// catalogTarget saca el tipo y el nombre del item de los posicionales.
//
// Contrato nuevo: `catalog install <tipo> <nombre>`, con tipo en
// apps|plugins|services. Contrato viejo: `catalog install <nombre>` (un solo
// posicional) era de programas, así que un nombre suelto se trata como apps.
func catalogTarget(command string, pos []string) (string, string, error) {
	uso := fmt.Sprintf("uso: b3l0w settings catalog %s <tipo> <nombre> [--yes]", command)
	if len(pos) == 0 || len(pos) > 2 {
		return "", "", settings.Usagef("%s", uso)
	}
	if pos[0] == "system" {
		return "", "", settings.Conflictf("system no se instala desde la tienda: usá `b3l0w install system`")
	}
	if len(pos) == 2 {
		if !settings.ValidStoreKind(pos[0]) {
			return "", "", settings.Usagef("tipo de catálogo desconocido: %q (usá apps, plugins o services)", pos[0])
		}
		return pos[0], pos[1], nil
	}
	if settings.ValidStoreKind(pos[0]) {
		return "", "", settings.Usagef("falta el nombre: %s", uso)
	}
	return "apps", pos[0], nil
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
