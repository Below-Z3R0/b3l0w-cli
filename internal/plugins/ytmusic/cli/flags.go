package ytmusiccli

import (
	"fmt"
	"strings"
)

// flags parsea argumentos aceptando banderas en cualquier posición: el paquete
// `flag` de Go corta en el primer posicional y `search "daft punk" --json`
// perdía el --json en silencio.
type flags struct {
	values map[string]string
	bools  map[string]bool
	pos    []string
}

func parseArgs(args []string, boolNames ...string) flags {
	isBool := make(map[string]bool, len(boolNames))
	for _, name := range boolNames {
		isBool[name] = true
	}
	out := flags{values: map[string]string{}, bools: map[string]bool{}}
	for index := 0; index < len(args); index++ {
		arg := args[index]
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
		out.bools[name] = true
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
