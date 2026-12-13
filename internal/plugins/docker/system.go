package docker

import (
	"bufio"
	"context"
	"encoding/json"
	"fmt"
	"strings"
)

// DiskRow es una fila de `docker system df`.
type DiskRow struct {
	Type        string `json:"type"`
	Total       int    `json:"total"`
	Active      int    `json:"active"`
	Size        string `json:"size"`
	Reclaimable string `json:"reclaimable"`
}

// DiskUsage devuelve el espacio que ocupa y el que se puede recuperar.
//
// B3: `df` corría `docker system df` DOS veces por llamada (una con --format
// para las filas y otra en texto para la última línea): con el daemon lento
// eran dos esperas y la segunda podía tirar el df entero. Ahora se corre una
// sola vez con `--format json` y el total sale de las mismas filas.
func DiskUsage(ctx context.Context, run Runner) ([]DiskRow, string, error) {
	run = runnerDe(run)
	raw, err := run(ctx, "system", "df", "--format", "{{json .}}")
	if err != nil {
		return nil, "", err
	}
	// Slice vacío, nunca nil: en JSON un nil sale `null` y el plugin hace
	// `#payload.rows` sobre null (D14).
	filas, err := parseDiskRows(raw)
	if err != nil {
		return filas, "", err
	}
	// El total sale de las mismas filas: la suma de lo recuperable. Con la
	// segunda lectura eliminada, un fallo de la segunda ya no puede tirar el
	// df entero (B3).
	return filas, totalRecuperable(filas), nil
}

// parseDiskRows lee las filas de `docker system df --format json`.
//
// Docker escribe un objeto JSON por línea; podman escribe un arreglo. Se
// aceptan las dos formas.
func parseDiskRows(raw string) ([]DiskRow, error) {
	filas := []DiskRow{}
	limpio := strings.TrimSpace(raw)
	if limpio == "" {
		return filas, nil
	}
	agregar := func(tipo string, total, activos int, size, reclaimable string) {
		filas = append(filas, DiskRow{
			Type: tipo, Total: total, Active: activos,
			Size: size, Reclaimable: limpiarReclaimable(reclaimable),
		})
	}
	if strings.HasPrefix(limpio, "[") {
		var lista []struct {
			Type        string     `json:"Type"`
			Total       flexEntero `json:"Total"`
			TotalCount  flexEntero `json:"TotalCount"`
			Active      flexEntero `json:"Active"`
			Size        flexTamano `json:"Size"`
			Reclaimable string     `json:"Reclaimable"`
		}
		if err := json.Unmarshal([]byte(limpio), &lista); err != nil {
			return filas, err
		}
		for _, row := range lista {
			total := int(row.TotalCount)
			if total == 0 {
				total = int(row.Total)
			}
			agregar(row.Type, total, int(row.Active), string(row.Size), row.Reclaimable)
		}
		return filas, nil
	}
	scanner := bufio.NewScanner(strings.NewReader(raw))
	for scanner.Scan() {
		linea := strings.TrimSpace(scanner.Text())
		if linea == "" || !strings.HasPrefix(linea, "{") {
			continue
		}
		// Ojo: `docker system df --format json` manda TotalCount y Active
		// como STRING ("4"), no como número: con int el unmarshal falla y la
		// fila se descarta en silencio.
		var row struct {
			Type        string     `json:"Type"`
			TotalCount  flexEntero `json:"TotalCount"`
			Active      flexEntero `json:"Active"`
			Size        flexTamano `json:"Size"`
			Reclaimable string     `json:"Reclaimable"`
		}
		if err := json.Unmarshal([]byte(linea), &row); err != nil {
			continue
		}
		agregar(row.Type, int(row.TotalCount), int(row.Active), string(row.Size), row.Reclaimable)
	}
	return filas, scanner.Err()
}

// totalRecuperable suma lo que se puede recuperar de todas las filas.
func totalRecuperable(filas []DiskRow) string {
	var total int64
	for _, fila := range filas {
		total += bytesDeTamano(limpiarReclaimable(fila.Reclaimable))
	}
	return humanBytes(total)
}

// limpiarReclaimable quita el porcentaje entre paréntesis: "1.017MB (0%)".
func limpiarReclaimable(valor string) string {
	if idx := strings.Index(valor, " ("); idx > 0 {
		return valor[:idx]
	}
	return valor
}

func ultimaLinea(texto string) string {
	lineas := strings.Split(strings.TrimSpace(texto), "\n")
	if len(lineas) == 0 {
		return ""
	}
	return strings.TrimSpace(lineas[len(lineas)-1])
}

// PruneTargets son los prune que acepta el CLI.
var PruneTargets = map[string][]string{
	"containers": {"container", "prune", "-f"},
	"images":     {"image", "prune", "-f"},
	"volumes":    {"volume", "prune", "-f"},
	"builder":    {"builder", "prune", "-f"},
	"system":     {"system", "prune", "-f"},
}

// Prune borra lo que no está en uso. `what` tiene que estar en PruneTargets:
// un valor fuera de la lista no se traduce a un comando.
func Prune(ctx context.Context, run Runner, what string) (Action, error) {
	args, ok := PruneTargets[what]
	if !ok {
		msg := fmt.Sprintf("prune inválido %q: containers, images, volumes, builder o system", what)
		return Action{OK: false, Output: msg}, fmt.Errorf("%s", msg)
	}
	return ejecutar(ctx, run, args...)
}
