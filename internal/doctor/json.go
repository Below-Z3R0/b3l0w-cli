package doctor

import (
	"fmt"

	"github.com/Below-Z3R0/b3l0w-cli/internal/config"
	"github.com/Below-Z3R0/b3l0w-cli/internal/releases"
)

// CheckResult es un chequeo del doctor en forma JSON. Una misma familia de
// chequeo puede devolver varios resultados (por ejemplo un programa por
// línea): cada uno sale como una entrada propia.
type CheckResult struct {
	Name   string `json:"name"`
	OK     bool   `json:"ok"`
	Level  string `json:"level"`
	Detail string `json:"detail"`
}

// Collect corre los chequeos sin imprimir nada y devuelve el resultado
// estructurado y cuántos errores hubo. Los avisos no cuentan como error: el
// comando sale con 0 igual, como en Run.
func Collect(m *config.Manifest) ([]CheckResult, int) {
	return CollectWith(m, defaultEnv())
}

// CollectWith es Collect con un Env inyectado, para tests.
func CollectWith(m *config.Manifest, env *Env) ([]CheckResult, int) {
	out := []CheckResult{}
	errores := 0
	for _, c := range env.checks(m) {
		// La firma de releases imprime su propia sección en Render; para JSON
		// se consulta directo y no se llama a Run, así no ensucia stdout.
		if c.Name == "firmas" {
			for _, st := range releases.Check(m) {
				ok := false
				level := "ok"
				detail := ""
				switch {
				case st.Err != "":
					level = "warn"
					detail = fmt.Sprintf("%s: no se pudo consultar (%s)", st.Name, st.Err)
				case st.Signed:
					ok = true
					detail = fmt.Sprintf("%s: firmado (%s)", st.Name, st.Tag)
				default:
					level = "error"
					errores++
					detail = fmt.Sprintf("%s: SIN FIRMA (%s)", st.Name, st.Tag)
				}
				out = append(out, CheckResult{Name: c.Name, OK: ok, Level: level, Detail: detail})
			}
			continue
		}
		results, extra := c.Run()
		for _, r := range results {
			level := "ok"
			ok := true
			switch r.Level {
			case LevelError:
				level = "error"
				ok = false
				errores++
			case LevelWarn:
				level = "warn"
			}
			out = append(out, CheckResult{Name: c.Name, OK: ok, Level: level, Detail: r.Message})
		}
		if extra > 0 {
			errores += extra
			out = append(out, CheckResult{
				Name:   c.Name,
				OK:     false,
				Level:  "error",
				Detail: fmt.Sprintf("%d chequeos fallaron", extra),
			})
		}
	}
	return out, errores
}
