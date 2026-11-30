package wecli

import (
	"encoding/json"
	"fmt"
	"os"
	"strings"

	"github.com/Below-Z3R0/b3l0w-cli/internal/plugins/we"
)

// statusResponse es la forma del JSON de `we status`. `ok` es aditivo y va
// siempre: distingue "corrí y no hay nada" de "no pude leer el estado" (RB4).
type statusResponse struct {
	OK    bool            `json:"ok"`
	Items []we.ProcStatus `json:"items"`
}

// cmdStatus reporta qué hay corriendo por salida.
//
//	uso: b3l0w we status [--output eDP-1] [--json]
func cmdStatus(args []string) int {
	outputs := make([]string, 0)
	asJSON := false
	for i := 0; i < len(args); i++ {
		a := args[i]
		value := func() (string, bool) {
			if _, after, found := strings.Cut(a, "="); found {
				return after, true
			}
			if i+1 < len(args) {
				i++
				return args[i], true
			}
			return "", false
		}
		switch {
		case a == "-h" || a == "--help":
			fmt.Println("uso: b3l0w we status [--output eDP-1]... [--json]")
			return 0
		case a == "--json":
			asJSON = true
		case a == "--output" || strings.HasPrefix(a, "--output="):
			v, ok := value()
			if !ok {
				return fail("--output necesita un valor")
			}
			outputs = append(outputs, v)
		default:
			return fail("opción desconocida: %s", a)
		}
	}

	items, err := we.Status(outputs)
	if err != nil {
		return fail("%v", err)
	}
	if items == nil {
		items = make([]we.ProcStatus, 0)
	}
	if asJSON {
		enc := json.NewEncoder(os.Stdout)
		if err := enc.Encode(statusResponse{OK: true, Items: items}); err != nil {
			return fail("serializar: %v", err)
		}
		return 0
	}
	if len(items) == 0 {
		fmt.Println("no hay wallpapers aplicados")
		return 0
	}
	for _, it := range items {
		estado := "muerto"
		if it.Alive {
			estado = "vivo"
		}
		fmt.Printf("%s  %s  pid %d  id %s  %s  log %s\n", it.Output, it.Kind, it.PID, it.ID, estado, it.Log)
	}
	return 0
}
