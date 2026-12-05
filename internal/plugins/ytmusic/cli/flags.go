package ytmusiccli

import (
	"fmt"
	"sort"
	"strings"
)

// flags parsea argumentos aceptando banderas en cualquier posición: el paquete
// `flag` de Go corta en el primer posicional y `search "daft punk" --json`
// perdía el --json en silencio.
type flags struct {
	values  map[string]string
	bools   map[string]bool
	missing map[string]bool
	pos     []string
}

func parseArgs(args []string, boolNames ...string) flags {
	isBool := make(map[string]bool, len(boolNames))
	for _, name := range boolNames {
		isBool[name] = true
	}
	out := flags{values: map[string]string{}, bools: map[string]bool{}, missing: map[string]bool{}}
	for index := 0; index < len(args); index++ {
		arg := args[index]
		if arg == "--" {
			// Separador: no es una bandera.
			continue
		}
		if !strings.HasPrefix(arg, "--") {
			out.pos = append(out.pos, arg)
			continue
		}
		name := strings.TrimPrefix(arg, "--")
		if equal := strings.Index(name, "="); equal >= 0 {
			out.values[name[:equal]] = name[equal+1:]
			continue
		}
		if isBool[name] {
			out.bools[name] = true
			continue
		}
		if index+1 < len(args) && !strings.HasPrefix(args[index+1], "--") {
			out.values[name] = args[index+1]
			index++
			continue
		}
		// Un flag que espera un valor y no lo tiene NO es una bandera: se
		// marca como faltante y el comando falla. Antes quedaba como bool
		// y el valor caía al default: `--data-dir` sin valor leía el
		// estado REAL del usuario (T12).
		out.missing[name] = true
	}
	return out
}

func (f flags) value(name, fallback string) string {
	if value, ok := f.values[name]; ok && value != "" {
		return value
	}
	return fallback
}

// number lee un flag numérico. Un valor que no se puede parsear, un cero o un
// negativo caen al default: un `--limit -1` no puede significar dos cosas
// distintas según el comando (Y14).
func (f flags) number(name string, fallback int) int {
	raw, ok := f.values[name]
	if !ok {
		return fallback
	}
	value := 0
	fmt.Sscanf(raw, "%d", &value)
	if value <= 0 {
		return fallback
	}
	return value
}

// missingErr devuelve el error del primer flag que esperaba un valor y no lo
// tuvo. Sin valor, el comando usaría el default (el state dir real del
// usuario) y el error aparecería más tarde y en otro lugar (T12).
func (f flags) missingErr() error {
	nombres := make([]string, 0, len(f.missing))
	for nombre := range f.missing {
		nombres = append(nombres, nombre)
	}
	if len(nombres) == 0 {
		return nil
	}
	sort.Strings(nombres)
	return fmt.Errorf("falta el valor de --%s", nombres[0])
}
