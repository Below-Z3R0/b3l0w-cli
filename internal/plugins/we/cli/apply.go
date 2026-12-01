package wecli

import (
	"context"
	"encoding/json"
	"fmt"
	"os"
	"strconv"
	"strings"
	"time"

	"github.com/Below-Z3R0/b3l0w-cli/internal/plugins/we"
)

// cmdApply lanza el motor o mpvpaper para una salida y deja su pidfile. Una
// escena partial/unsupported se resuelve sola al MP4 de compatibilidad.
//
//	uso: b3l0w we apply --kind engine --id 123 --output eDP-1 [--opts JSON] [--props JSON]
//	     b3l0w we apply --kind video --file V --output eDP-1 [--no-video-loop] [--video-options TXT]
//	     b3l0w we apply --kind mpv --id 123 --output eDP-1
func cmdApply(args []string) int {
	req := we.ApplyRequest{
		Kind: we.KindEngine,
		Ctx:  context.Background(),
		// loop, mute y hwdec arrancan encendidos: son los defaults del plugin.
		Video: we.VideoOptions{Loop: true, Mute: true, Hwdec: true},
	}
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
			fmt.Println("uso: b3l0w we apply --output SALIDA [--kind engine|video|mpv] [--id ID] [--file RUTA] [--opts JSON] [--props JSON] [--wait-ms N] [--json]")
			return 0
		case a == "--json":
			asJSON = true
		case a == "--kind" || strings.HasPrefix(a, "--kind="):
			v, ok := value(false)
			if !ok {
				return fail("--kind necesita un valor")
			}
			kind := strings.ToLower(strings.TrimSpace(v))
			if kind != we.KindEngine && kind != we.KindVideo && kind != we.KindMpv {
				return fail("--kind inválido: %s (engine|video|mpv)", v)
			}
			req.Kind = kind
		case a == "--id" || strings.HasPrefix(a, "--id="):
			v, ok := value(false)
			if !ok {
				return fail("--id necesita un valor")
			}
			req.ID = v
		case a == "--file" || strings.HasPrefix(a, "--file="):
			v, ok := value(false)
			if !ok {
				return fail("--file necesita un valor")
			}
			req.File = v
		case a == "--output" || strings.HasPrefix(a, "--output="):
			v, ok := value(false)
			if !ok {
				return fail("--output necesita un valor")
			}
			req.Output = v
		case a == "--opts" || strings.HasPrefix(a, "--opts="):
			v, ok := value(false)
			if !ok {
				return fail("--opts necesita un objeto JSON")
			}
			opts, err := parseObject(v)
			if err != nil {
				return fail("--opts: %v", err)
			}
			req.Opts = opts
		case a == "--props" || strings.HasPrefix(a, "--props="):
			v, ok := value(false)
			if !ok {
				return fail("--props necesita un objeto JSON")
			}
			props, err := parseObject(v)
			if err != nil {
				return fail("--props: %v", err)
			}
			req.Props = props
		case a == "--wait-ms" || strings.HasPrefix(a, "--wait-ms="):
			v, ok := value(false)
			if !ok {
				return fail("--wait-ms necesita un valor")
			}
			ms, err := strconv.Atoi(strings.TrimSpace(v))
			if err != nil || ms < 0 || ms > 60000 {
				return fail("--wait-ms fuera de rango: %s (0-60000; 0 = default)", v)
			}
			req.Wait = time.Duration(ms) * time.Millisecond
		case a == "--video-loop":
			req.Video.Loop = true
		case a == "--no-video-loop":
			req.Video.Loop = false
		case a == "--video-mute":
			req.Video.Mute = true
		case a == "--no-video-mute":
			req.Video.Mute = false
		case a == "--video-hwdec":
			req.Video.Hwdec = true
		case a == "--no-video-hwdec":
			req.Video.Hwdec = false
		case a == "--video-options" || strings.HasPrefix(a, "--video-options="):
			v, ok := value(true)
			if !ok {
				return fail("--video-options necesita un valor")
			}
			req.Video.Extra = v
		default:
			return fail("opción desconocida: %s", a)
		}
	}

	res, err := we.Apply(req)
	if err != nil {
		return fail("%v", err)
	}
	// El estado de compatibilidad sale del log recién escrito: list/status
	// lo leen del índice, no del proceso.
	if res.Kind == we.KindEngine && res.PID > 0 {
		if _, err := we.RecordCompat(res.ID, res.Output); err != nil && !asJSON {
			fmt.Fprintf(os.Stderr, "b3l0w we: no pude registrar compat: %v\n", err)
		}
	}
	if len(res.Warnings) > 0 && !asJSON {
		fmt.Fprintf(os.Stderr, "b3l0w we: opciones descartadas: %s\n", strings.Join(res.Warnings, ", "))
	}
	// La conversión fallida no rompe el apply: la escena va por el motor y el
	// motivo se avisa por stderr (y queda en el log del proceso).
	for _, n := range res.Notices {
		fmt.Fprintf(os.Stderr, "b3l0w we: %s\n", n)
	}
	if asJSON {
		if err := emitJSON(res); err != nil {
			return fail("serializar: %v", err)
		}
		return 0
	}
	fmt.Printf("aplicado %s en %s (pid %d)\n", res.ID, res.Output, res.PID)
	return 0
}

// parseObject decodifica un objeto JSON de flags. Un array o un número no
// sirven: las opciones son pares clave/valor.
func parseObject(raw string) (map[string]any, error) {
	var obj map[string]any
	if err := json.Unmarshal([]byte(raw), &obj); err != nil {
		return nil, fmt.Errorf("JSON inválido: %w", err)
	}
	if obj == nil {
		return nil, fmt.Errorf("se esperaba un objeto {\"...\": ...}")
	}
	return obj, nil
}

// emitJSON escribe un solo documento JSON en stdout.
func emitJSON(v any) error {
	enc := json.NewEncoder(os.Stdout)
	return enc.Encode(v)
}
