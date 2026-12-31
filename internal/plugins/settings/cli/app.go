// Package settingscli arma los comandos de `b3l0w settings`. El parseo de
// argumentos y los shapes JSON viven acá; el dominio (TOML, presets, IPC) está
// en el paquete settings.
package settingscli

import (
	"encoding/json"
	"fmt"
	"io"
	"os"

	"github.com/Below-Z3R0/b3l0w-cli/internal/plugins/settings"
)

// app es el contexto del CLI: streams y backend. Los streams son interfaces y
// no los globals para que los tests lean exactamente lo que ve el usuario.
type app struct {
	out     io.Writer
	err     io.Writer
	backend *settings.Backend
}

// Run despacha un subcomando y devuelve el código de salida. La app se arma en
// cada llamada: los tests reemplazan os.Stdout/os.Stderr antes de llamar.
func Run(args []string) int {
	return newApp(os.Stdout, os.Stderr, settings.New()).run(args)
}

func newApp(out, errOut io.Writer, backend *settings.Backend) *app {
	return &app{out: out, err: errOut, backend: backend}
}

func (app *app) run(args []string) int {
	if len(args) == 0 {
		return app.usageErr("falta el comando")
	}
	command, rest := args[0], args[1:]
	switch command {
	case "help", "-h", "--help":
		fmt.Fprint(app.err, usage)
		return settings.ExitOK
	case "doctor":
		return app.runDoctor(rest)
	case "umbriel":
		return app.runUmbriel(rest)
	case "noctalia":
		return app.runNoctalia(rest)
	case "preset":
		return app.runPreset(rest)
	case "backup":
		return app.runBackup(rest)
	case "trial":
		return app.runTrial(rest)
	case "catalog":
		return app.runCatalog(rest)
	case "update":
		return app.runUpdate(rest)
	default:
		return app.usageErr(fmt.Sprintf("comando desconocido: %s", command))
	}
}

// writeJSON emite un valor en stdout. Sin escape de HTML: el TOML de un preset
// no puede salir con \u003c.
func (app *app) writeJSON(value any) int {
	encoder := json.NewEncoder(app.out)
	encoder.SetEscapeHTML(false)
	if err := encoder.Encode(value); err != nil {
		fmt.Fprintln(app.err, "error de salida:", err)
		return settings.ExitUsage
	}
	return settings.ExitOK
}

// fail emite {"ok":false,"error":...} en stdout y el texto en stderr, con el
// código del contrato (1 uso/IO, 2 validación/conflicto).
func (app *app) fail(err error) int {
	if err == nil {
		err = settings.Usagef("error desconocido")
	}
	code := app.writeJSON(map[string]any{"ok": false, "error": err.Error()})
	if code != settings.ExitOK {
		return code
	}
	fmt.Fprintln(app.err, "error:", err)
	return settings.CodeOf(err)
}

func (app *app) usageErr(message string) int {
	fmt.Fprintln(app.err, message)
	fmt.Fprint(app.err, usage)
	_ = app.writeJSON(map[string]any{"ok": false, "error": message})
	return settings.ExitUsage
}

func (app *app) runDoctor(args []string) int {
	if len(args) > 0 {
		return app.usageErr("doctor no acepta argumentos")
	}
	return app.writeJSON(app.backend.Doctor())
}

func (app *app) runUmbriel(args []string) int {
	if len(args) == 0 {
		return app.usageErr("falta el subcomando de umbriel")
	}
	command, rest := args[0], args[1:]
	switch command {
	case "schema":
		flags := parseArgs(rest, "refresh")
		raw, err := app.backend.UmbrielSchema(flags.bools["refresh"])
		if err != nil {
			return app.fail(err)
		}
		if _, err := fmt.Fprintln(app.out, string(raw)); err != nil {
			fmt.Fprintln(app.err, "error de salida:", err)
			return settings.ExitUsage
		}
		return settings.ExitOK
	case "snapshot":
		if len(rest) != 0 {
			return app.usageErr("uso: b3l0w settings umbriel snapshot")
		}
		result, err := app.backend.UmbrielSnapshot()
		if err != nil {
			return app.fail(err)
		}
		return app.writeJSON(result)
	case "get":
		flags := parseArgs(rest)
		if len(flags.pos) != 1 {
			return app.usageErr("uso: b3l0w settings umbriel get <key>")
		}
		result, err := app.backend.UmbrielGet(flags.pos[0])
		if err != nil {
			return app.fail(err)
		}
		return app.writeJSON(result)
	case "set":
		flags := parseArgs(rest)
		if len(flags.pos) != 2 {
			return app.usageErr("uso: b3l0w settings umbriel set <key> <json-value> [--file=<dominio>]")
		}
		if err := flags.missingErr(); err != nil {
			return app.fail(settings.Usagef("%v", err))
		}
		result, err := app.backend.UmbrielSet(flags.pos[0], flags.pos[1], flags.value("file", ""))
		if err != nil {
			return app.fail(err)
		}
		return app.writeJSON(result)
	case "unset":
		flags := parseArgs(rest)
		if len(flags.pos) != 1 {
			return app.usageErr("uso: b3l0w settings umbriel unset <key>")
		}
		result, err := app.backend.UmbrielUnset(flags.pos[0])
		if err != nil {
			return app.fail(err)
		}
		return app.writeJSON(result)
	case "validate":
		result, err := app.backend.UmbrielValidate()
		if code := app.writeJSON(result); code != settings.ExitOK {
			return code
		}
		if err != nil {
			fmt.Fprintln(app.err, "error:", err)
			return settings.CodeOf(err)
		}
		return settings.ExitOK
	case "init":
		result, err := app.backend.UmbrielInit()
		if err != nil {
			return app.fail(err)
		}
		return app.writeJSON(result)
	default:
		return app.usageErr(fmt.Sprintf("subcomando de umbriel desconocido: %s", command))
	}
}

func (app *app) runNoctalia(args []string) int {
	if len(args) == 0 {
		return app.usageErr("falta el subcomando de noctalia")
	}
	command, rest := args[0], args[1:]
	switch command {
	case "get":
		flags := parseArgs(rest)
		if len(flags.pos) != 1 {
			return app.usageErr("uso: b3l0w settings noctalia get <key>")
		}
		result, err := app.backend.NoctaliaGet(flags.pos[0])
		if err != nil {
			return app.fail(err)
		}
		return app.writeJSON(result)
	case "set":
		flags := parseArgs(rest)
		if len(flags.pos) != 2 {
			return app.usageErr("uso: b3l0w settings noctalia set <key> <json-value>")
		}
		result, err := app.backend.NoctaliaSet(flags.pos[0], flags.pos[1])
		if err != nil {
			return app.fail(err)
		}
		return app.writeJSON(result)
	case "export":
		flags := parseArgs(rest, "sanitized", "json")
		if len(flags.pos) != 0 {
			return app.usageErr("uso: b3l0w settings noctalia export [--sanitized] [--json]")
		}
		if flags.bools["json"] {
			doc, err := app.backend.NoctaliaExportDoc(flags.bools["sanitized"])
			if err != nil {
				return app.fail(err)
			}
			return app.writeJSON(map[string]any{"config": doc})
		}
		content, err := app.backend.NoctaliaExport(flags.bools["sanitized"])
		if err != nil {
			return app.fail(err)
		}
		return app.writeJSON(map[string]any{"toml": content})
	default:
		return app.usageErr(fmt.Sprintf("subcomando de noctalia desconocido: %s", command))
	}
}

func (app *app) runPreset(args []string) int {
	if len(args) == 0 {
		return app.usageErr("falta el subcomando de preset")
	}
	command, rest := args[0], args[1:]
	switch command {
	case "list":
		if len(parseArgs(rest).pos) != 0 {
			return app.usageErr("uso: b3l0w settings preset list")
		}
		presets, err := app.backend.PresetList()
		if err != nil {
			return app.fail(err)
		}
		return app.writeJSON(map[string]any{"presets": presets})
	case "show":
		flags := parseArgs(rest)
		if len(flags.pos) != 1 {
			return app.usageErr("uso: b3l0w settings preset show <id>")
		}
		result, err := app.backend.PresetShow(flags.pos[0])
		if err != nil {
			return app.fail(err)
		}
		return app.writeJSON(result)
	case "apply":
		flags := parseArgs(rest, "keep-overrides")
		if len(flags.pos) != 1 {
			return app.usageErr("uso: b3l0w settings preset apply <id> [--keep-overrides]")
		}
		result, err := app.backend.PresetApply(flags.pos[0], flags.bools["keep-overrides"])
		if err != nil {
			return app.fail(err)
		}
		return app.writeJSON(result)
	case "save":
		flags := parseArgs(rest)
		if len(flags.pos) != 1 {
			return app.usageErr("uso: b3l0w settings preset save <name>")
		}
		result, err := app.backend.PresetSave(flags.pos[0])
		if err != nil {
			return app.fail(err)
		}
		return app.writeJSON(result)
	case "delete":
		flags := parseArgs(rest)
		if len(flags.pos) != 1 {
			return app.usageErr("uso: b3l0w settings preset delete <id>")
		}
		result, err := app.backend.PresetDelete(flags.pos[0])
		if err != nil {
			return app.fail(err)
		}
		return app.writeJSON(result)
	default:
		return app.usageErr(fmt.Sprintf("subcomando de preset desconocido: %s", command))
	}
}

func (app *app) runBackup(args []string) int {
	if len(args) == 0 {
		return app.usageErr("falta el subcomando de backup")
	}
	command, rest := args[0], args[1:]
	switch command {
	case "list":
		if len(parseArgs(rest).pos) != 0 {
			return app.usageErr("uso: b3l0w settings backup list")
		}
		backups, err := app.backend.BackupList()
		if err != nil {
			return app.fail(err)
		}
		return app.writeJSON(map[string]any{"backups": backups})
	case "restore":
		flags := parseArgs(rest)
		if len(flags.pos) != 1 {
			return app.usageErr("uso: b3l0w settings backup restore <id>")
		}
		result, err := app.backend.BackupRestore(flags.pos[0])
		if err != nil {
			return app.fail(err)
		}
		return app.writeJSON(result)
	default:
		return app.usageErr(fmt.Sprintf("subcomando de backup desconocido: %s", command))
	}
}

// runTrial despacha `settings trial get|set|clear`. El JSON del trial viaja
// como un único argumento (argv separado, sin shell) para que un `previous`
// con comillas o saltos de línea no se rompa.
func (app *app) runTrial(args []string) int {
	if len(args) == 0 {
		return app.usageErr("falta el subcomando de trial")
	}
	command, rest := args[0], args[1:]
	switch command {
	case "get":
		if len(parseArgs(rest).pos) != 0 {
			return app.usageErr("uso: b3l0w settings trial get")
		}
		trial, err := app.backend.TrialGet()
		if err != nil {
			return app.fail(err)
		}
		if trial == nil {
			return app.writeJSON(map[string]any{"trial": nil})
		}
		return app.writeJSON(map[string]any{"trial": trial})
	case "set":
		flags := parseArgs(rest)
		if len(flags.pos) != 1 {
			return app.usageErr("uso: b3l0w settings trial set <json>")
		}
		if err := app.backend.TrialSet(flags.pos[0]); err != nil {
			return app.fail(err)
		}
		return app.writeJSON(map[string]any{"ok": true})
	case "clear":
		if len(parseArgs(rest).pos) != 0 {
			return app.usageErr("uso: b3l0w settings trial clear")
		}
		if err := app.backend.TrialClear(); err != nil {
			return app.fail(err)
		}
		return app.writeJSON(map[string]any{"ok": true})
	default:
		return app.usageErr(fmt.Sprintf("subcomando de trial desconocido: %s", command))
	}
}
