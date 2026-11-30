package wecli

import (
	"encoding/json"
	"fmt"
	"os"
	"strings"

	"github.com/Below-Z3R0/b3l0w-cli/internal/plugins/we"
)

// stopResponse es la forma del JSON de `we stop`: la lista va siempre, aunque
// esté vacía, para que el plugin no tenga que distinguir `null` de `[]`.
type stopResponse struct {
	OK      bool         `json:"ok"`
	Stopped []we.Stopped `json:"stopped"`
	// Swept son los procesos barridos sin pidfile: el barrido también baja
	// huérfanos, y decirlo evita el "nada que detener" con el escritorio limpio
	// a costa de haber matado N procesos (RB1).
	Swept int `json:"swept"`
}

// cmdStop baja los procesos de las salidas pedidas.
//
//	uso: b3l0w we stop [--output eDP-1]... [--json]
func cmdStop(args []string) int {
	outputs := make([]string, 0)
	asJSON := false
	for i := 0; i < len(args); i++ {
		a := args[i]
		// value lee el valor del flag actual. Un token que empieza con "-" no
		// es un valor: `--output --json` no puede tomar --json como salida
		// (BUG-4). Sólo --video-options acepta opciones de mpv con guion.
		value := func(aceptaGuion bool) (string, bool) {
			if _, after, found := strings.Cut(a, "="); found {
				return after, true
			}
			if i+1 < len(args) {
				siguiente := args[i+1]
				if !aceptaGuion && strings.HasPrefix(siguiente, "-") {
					return "", false
				}
				i++
				return siguiente, true
			}
			return "", false
		}
		switch {
		case a == "-h" || a == "--help":
			fmt.Println("uso: b3l0w we stop [--output eDP-1]... [--json]")
			return 0
		case a == "--json":
			asJSON = true
		case a == "--output" || strings.HasPrefix(a, "--output="):
			v, ok := value(false)
			if !ok {
				return fail("--output necesita un valor")
			}
			outputs = append(outputs, v)
		default:
			// Sin salidas, `stop` barre todo: una ruta suelta es un error de
			// tipeo, no una salida.
			return fail("opción desconocida: %s", a)
		}
	}

	res, err := we.Stop(outputs)
	if err != nil {
		return fail("%v", err)
	}
	stopped := res.Stopped
	if stopped == nil {
		stopped = make([]we.Stopped, 0)
	}
	if asJSON {
		enc := json.NewEncoder(os.Stdout)
		if err := enc.Encode(stopResponse{OK: true, Stopped: stopped, Swept: res.Swept}); err != nil {
			return fail("serializar: %v", err)
		}
		return 0
	}
	if len(stopped) == 0 && res.Swept == 0 {
		fmt.Println("nada que detener")
		return 0
	}
	for _, st := range stopped {
		fmt.Printf("detenido %s (pid %d)\n", st.Output, st.PID)
	}
	if res.Swept > 0 {
		fmt.Printf("barridos %d sin pidfile\n", res.Swept)
	}
	return 0
}
