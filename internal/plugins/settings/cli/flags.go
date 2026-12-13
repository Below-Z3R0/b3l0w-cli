package settingscli

import (
	"fmt"
	"sort"
	"strings"
)

// flags parsea argumentos aceptando banderas en cualquier posición: el paquete
// flag de Go corta en el primer posicional y `set key true --file=x` perdería
// el --file en silencio.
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
		// Un flag que espera valor y no lo tiene no es una bandera: se marca
		// como faltante. Sin esto `--file` sin valor caía al default y el
		// cambio se escribía en el archivo de otro dominio.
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

// missingErr devuelve el error del primer flag que esperaba valor y no lo tuvo.
func (f flags) missingErr() error {
	if len(f.missing) == 0 {
		return nil
	}
	names := make([]string, 0, len(f.missing))
	for name := range f.missing {
		names = append(names, name)
	}
	sort.Strings(names)
	return fmt.Errorf("falta el valor de --%s", names[0])
}
