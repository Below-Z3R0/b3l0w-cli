package main

import (
	"fmt"
	"strconv"
	"strings"

	"github.com/Below-Z3R0/b3l0w-cli/internal/channel"
	"github.com/Below-Z3R0/b3l0w-cli/internal/config"
	"github.com/Below-Z3R0/b3l0w-cli/internal/snapshots"
	"github.com/Below-Z3R0/b3l0w-cli/internal/update"
	"github.com/Below-Z3R0/b3l0w-cli/kit/output"
)

// Los comandos de actualizacion: el update general, el chequeo y el
// canal del escritorio.
func updateCommand(args []string) int {
	opts := update.Options{}
	for _, arg := range args {
		if strings.HasPrefix(arg, "--dotfiles-dir=") {
			opts.DotfilesDir = strings.TrimPrefix(arg, "--dotfiles-dir=")
			continue
		}
		if strings.HasPrefix(arg, "--keep=") {
			n, err := strconv.Atoi(strings.TrimPrefix(arg, "--keep="))
			if err != nil || n < 1 {
				output.Fail("--keep debe ser un entero positivo")
				return 1
			}
			opts.Keep = n
			continue
		}
		switch arg {
		case "--system":
			opts.System = true
		case "--programs":
			opts.Programs = true
		case "--check":
			opts.Check = true
		case "--yes", "-y":
			opts.Yes = true
		case "--dotfiles":
			opts.Dotfiles = true
		case "--desktop":
			opts.Desktop = true
		case "--plugins":
			opts.Plugins = true
		case "--services":
			opts.Services = true
		case "--dry-run":
			opts.DryRun = true
		case "--force":
			opts.Force = true
		case "--adopt":
			opts.Adopt = true
		case "--self":
			opts.Self = true
		case "-h", "--help":
			fmt.Println("uso: b3l0w update [--self] [--system|--programs|--plugins|--services|--dotfiles] [--check] [--yes] [--dry-run] [--force]")
			return 0
		default:
			output.Fail(fmt.Sprintf("opción desconocida: %s", arg))
			return 1
		}
	}
	if opts.System && opts.Programs {
		output.Fail("--system y --programs son excluyentes; sin banderas se hacen las dos")
		return 1
	}
	return withManifest(func(m *config.Manifest) int { return update.Run(m, opts) })
}

// parseCheckArgs interpreta los flags de `b3l0w check`.
//
// `--yes`/`-y` se leen con presente() pero parsearFlags los deja en
// desconocidos (no están en banderaConValor): sin el filtro de acá,
// `b3l0w check --yes` fallaba siempre con "flag desconocido: --yes" y
// la poda de snapshots nunca se podía saltear el prompt.
func parseCheckArgs(args []string) (keep int, yes bool, errMsg string) {
	keep = 20
	f := parsearFlags(args)
	if v := f.valor("--keep"); v != "" {
		n, err := strconv.Atoi(v)
		if err != nil || n < 1 {
			return 0, false, "--keep debe ser un entero positivo"
		}
		keep = n
	}
	yes = f.presente("--yes") || f.presente("-y")
	for _, d := range f.desconocidos {
		if d == "--yes" || d == "-y" {
			continue
		}
		return 0, false, "flag desconocido: " + d
	}
	return keep, yes, ""
}

func checkCommand(args []string) int {
	keep, yes, errMsg := parseCheckArgs(args)
	if errMsg != "" {
		output.Fail(errMsg)
		return 1
	}
	code := withManifest(func(m *config.Manifest) int {
		return update.Run(m, update.Options{Check: true})
	})
	if code != 0 {
		return code
	}
	return snapshots.Report(keep, yes)
}

func channelCommand(args []string) int {
	if len(args) == 0 {
		fmt.Printf("canal: %s\n", channel.Current())
		return 0
	}
	if err := channel.Set(args[0]); err != nil {
		output.Fail(err.Error())
		return 1
	}
	output.Ok("canal: " + args[0])
	return 0
}
