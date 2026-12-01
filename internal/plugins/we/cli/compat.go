package wecli

// Comandos de compatibilidad: estado, conversión one-time a MP4 y limpieza.

import (
	"context"
	"fmt"
	"os"
	"strconv"
	"strings"

	"github.com/Below-Z3R0/b3l0w-cli/internal/plugins/we"
)

const compatUsage = `uso: b3l0w we compat <comando>

  status <id> [--json]                            estado de compatibilidad
  ensure <id> [--force] [--duration N] [--json]   convierte la escena a MP4
  clean --id ID | --orphans [--json]              borra MP4, sidecar e índice

Opciones de ensure:
  --force            reconvierte aunque el MP4 y el sidecar estén frescos
  --duration N       segundos de clip (1-600; default: preview o 30 s)
`

func cmdCompat(args []string) int {
	if len(args) == 0 {
		fmt.Print(compatUsage)
		return 0
	}
	switch args[0] {
	case "-h", "--help", "help":
		fmt.Print(compatUsage)
		return 0
	case "status":
		return compatStatus(args[1:])
	case "ensure":
		return compatEnsure(args[1:])
	case "clean":
		return compatClean(args[1:])
	}
	return fail("subcomando desconocido: %s (status|ensure|clean)", args[0])
}

// compatStatus reporta estado, MP4 y sidecar de un id.
func compatStatus(args []string) int {
	asJSON, id := false, ""
	for _, a := range args {
		switch {
		case a == "-h" || a == "--help":
			fmt.Println("uso: b3l0w we compat status <id> [--json]")
			return 0
		case a == "--json":
			asJSON = true
		case strings.HasPrefix(a, "-"):
			return fail("opción desconocida: %s", a)
		case id == "":
			id = a
		default:
			return fail("sobra el argumento: %s", a)
		}
	}
	if id == "" {
		return fail("falta el id")
	}
	st, err := we.CompatStatusFor(id)
	if err != nil {
		return fail("%v", err)
	}
	if asJSON {
		if err := emitJSON(st); err != nil {
			return fail("serializar: %v", err)
		}
		return 0
	}
	video := "—"
	if st.Video != "" {
		video = st.Video
	}
	fmt.Printf("%s  estado: %s  video: %s\n", st.ID, st.State, video)
	if st.Exists {
		fmt.Printf("caché: %v  fresca: %v\n", st.Exists, st.Fresh)
	}
	if st.Converting {
		fmt.Println("conversión en curso")
	}
	return 0
}

// compatEnsure convierte la escena si hace falta y publica el contrato JSON.
func compatEnsure(args []string) int {
	asJSON, force := false, false
	duration, id := 0, ""
	for i := 0; i < len(args); i++ {
		a := args[i]
		value := func() (string, bool) {
			if _, after, found := strings.Cut(a, "="); found {
				return after, true
			}
			if i+1 < len(args) {
				if strings.HasPrefix(args[i+1], "-") {
					return "", false
				}
				i++
				return args[i], true
			}
			return "", false
		}
		switch {
		case a == "-h" || a == "--help":
			fmt.Println("uso: b3l0w we compat ensure <id> [--force] [--duration N] [--json]")
			return 0
		case a == "--json":
			asJSON = true
		case a == "--force":
			force = true
		case a == "--duration" || strings.HasPrefix(a, "--duration="):
			v, ok := value()
			if !ok {
				return fail("--duration necesita un valor")
			}
			n, err := strconv.Atoi(strings.TrimSpace(v))
			if err != nil || n < 1 || n > 600 {
				return fail("--duration fuera de rango: %s (1-600 segundos)", v)
			}
			duration = n
		case strings.HasPrefix(a, "-"):
			return fail("opción desconocida: %s", a)
		case id == "":
			id = a
		default:
			return fail("sobra el argumento: %s", a)
		}
	}
	if id == "" {
		return fail("falta el id")
	}
	items, _, err := catalog("")
	if err != nil {
		return fail("%v", err)
	}
	item, err := we.Find(items, id)
	if err != nil {
		return fail("%v", err)
	}
	if !asJSON {
		fmt.Fprintf(os.Stderr, "convirtiendo %s (%s)…\n", item.ID, item.Title)
	}
	res, err := we.Convert(context.Background(), item, we.ConvertOptions{Duration: duration, Force: force})
	if err != nil {
		return fail("%v", err)
	}
	if asJSON {
		resp := struct {
			OK bool `json:"ok"`
			we.ConvertResult
		}{OK: true, ConvertResult: res}
		if err := emitJSON(resp); err != nil {
			return fail("serializar: %v", err)
		}
		return 0
	}
	accion := "convertido"
	if res.Skipped {
		accion = "en caché"
	}
	fmt.Printf("%s %s (%s) estado %s %.2fs\n", res.ID, accion, res.Video, res.State, res.Elapsed)
	return 0
}

// compatClean borra MP4+sidecar por id o los huérfanos del catálogo.
func compatClean(args []string) int {
	asJSON, orphans := false, false
	ids := make([]string, 0)
	for i := 0; i < len(args); i++ {
		a := args[i]
		value := func() (string, bool) {
			if _, after, found := strings.Cut(a, "="); found {
				return after, true
			}
			if i+1 < len(args) {
				if strings.HasPrefix(args[i+1], "-") {
					return "", false
				}
				i++
				return args[i], true
			}
			return "", false
		}
		switch {
		case a == "-h" || a == "--help":
			fmt.Println("uso: b3l0w we compat clean [--id ID]... [--orphans] [--json]")
			return 0
		case a == "--json":
			asJSON = true
		case a == "--orphans":
			orphans = true
		case a == "--id" || strings.HasPrefix(a, "--id="):
			v, ok := value()
			if !ok {
				return fail("--id necesita un valor")
			}
			ids = append(ids, v)
		default:
			return fail("opción desconocida: %s", a)
		}
	}
	if orphans && len(ids) > 0 {
		return fail("usá --id o --orphans, no los dos")
	}
	if !orphans && len(ids) == 0 {
		return fail("falta --id ID o --orphans")
	}

	removed := make([]string, 0)
	if orphans {
		items, _, err := catalog("")
		if err != nil {
			return fail("%v", err)
		}
		keep := make(map[string]bool, len(items))
		for _, it := range items {
			keep[it.ID] = true
		}
		paths, err := we.CleanCompatOrphans(keep)
		if err != nil {
			return fail("%v", err)
		}
		removed = paths
	} else {
		for _, id := range ids {
			paths, err := we.CleanCompat(id)
			if err != nil {
				return fail("%v", err)
			}
			removed = append(removed, paths...)
		}
	}

	if asJSON {
		resp := struct {
			OK      bool     `json:"ok"`
			Removed []string `json:"removed"`
		}{OK: true, Removed: removed}
		if err := emitJSON(resp); err != nil {
			return fail("serializar: %v", err)
		}
		return 0
	}
	if len(removed) == 0 {
		fmt.Println("nada que borrar")
		return 0
	}
	for _, p := range removed {
		fmt.Println(p)
	}
	return 0
}
