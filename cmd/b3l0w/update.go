package main

import (
	"errors"
	"fmt"
	"strconv"
	"strings"

	"github.com/Below-Z3R0/b3l0w-cli/internal/config"
	"github.com/Below-Z3R0/b3l0w-cli/internal/snapshots"
	"github.com/Below-Z3R0/b3l0w-cli/internal/update"
	"github.com/Below-Z3R0/b3l0w-cli/kit/output"
)

// Los comandos de actualizacion: el update general, el chequeo y el
// canal del escritorio.
func updateCommand(args []string) int {
	opts := update.Options{}
	jsonOut := false
	for _, arg := range args {
		if strings.HasPrefix(arg, "--dotfiles-dir=") {
			opts.DotfilesDir = strings.TrimPrefix(arg, "--dotfiles-dir=")
			continue
		}
		if strings.HasPrefix(arg, "--keep=") {
			if n, err := strconv.Atoi(strings.TrimPrefix(arg, "--keep=")); err == nil && n > 0 {
				opts.Keep = n
			}
			continue
		}
		switch arg {
		case "--system":
			opts.System = true
		case "--programs":
			opts.Programs = true
		case "--check":
			opts.Check = true
		case "--json":
			jsonOut = true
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
	if jsonOut {
		if !opts.Check {
			return jsonFail(errors.New("--json solo está soportado con --check"))
		}
		return withManifest(updateCheckJSON)
	}
	return withManifest(func(m *config.Manifest) int { return update.Run(m, opts) })
}

func checkCommand(args []string) int {
	keep := 20
	yes := false
	f := parsearFlags(args)
	if v := f.valor("--keep"); v != "" {
		n, err := strconv.Atoi(v)
		if err != nil || n < 1 {
			output.Fail("--keep debe ser un entero positivo")
			return 1
		}
		keep = n
	}
	yes = f.presente("--yes") || f.presente("-y")
	for _, d := range f.desconocidos {
		output.Fail("flag desconocido: " + d)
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
