package ytmusic

import (
	"math"
	"sort"
	"strconv"
	"strings"
)

// ── helpers de JSON genérico ─────────────────────────────────────────────
//
// innertube no tiene esquema: la forma cambia entre shelves, y un struct fijo
// se rompe en silencio (campos en cero). Se camina el árbol y se extraen los
// renderers que conocemos.

func asMap(value any) map[string]any {
	if table, ok := value.(map[string]any); ok {
		return table
	}
	return nil
}

func asSlice(value any) []any {
	if list, ok := value.([]any); ok {
		return list
	}
	return nil
}

func asString(value any) string {
	if text, ok := value.(string); ok {
		return text
	}
	return ""
}

// asInt convierte un número de innertube a entero, con techo.
//
// La red manda `float64`: `int(1e30)` es indefinido en Go y en amd64 queda en
// el entero MÍNIMO (un entero negativo gigante). NaN e Inf tampoco entran.
// Lo que no cabe se devuelve como 0: "sin valor declarado" (T2).
func asInt(value any) int {
	switch typed := value.(type) {
	case float64:
		if math.IsNaN(typed) || math.IsInf(typed, 0) {
			return 0
		}
		// 2^63 no entra en el int: el `int(...)` de Go da el entero mínimo.
		const exclusive = float64(1 << 63)
		if typed >= exclusive || typed <= -exclusive {
			return 0
		}
		return int(typed)
	case int:
		return typed
	case string:
		n, _ := strconv.Atoi(typed)
		return n
	}
	return 0
}

// textOf aplana cualquiera de las tres formas en que llega un texto:
// {runs:[{text}]}, {simpleText} o un string pelado.
func textOf(value any) string {
	switch typed := value.(type) {
	case string:
		return typed
	case map[string]any:
		if content := asString(typed["content"]); content != "" {
			return content
		}
		if simple := asString(typed["simpleText"]); simple != "" {
			return simple
		}
		if runs := asSlice(typed["runs"]); runs != nil {
			var out strings.Builder
			for _, run := range runs {
				out.WriteString(asString(asMap(run)["text"]))
			}
			return out.String()
		}
	}
	return ""
}

// findRenderer devuelve el primer sub-mapa que tenga la clave pedida.
// Recorre las claves ordenadas: el orden de un map de Go es aleatorio y con
// varios candidatos el token de continuación (o el videoId) cambiaba entre
// llamadas al mismo payload (Y3).
func findRenderer(root any, key string) map[string]any {
	switch typed := root.(type) {
	case map[string]any:
		if inner, ok := typed[key].(map[string]any); ok {
			return inner
		}
		keys := make([]string, 0, len(typed))
		for name := range typed {
			keys = append(keys, name)
		}
		sort.Strings(keys)
		for _, name := range keys {
			if found := findRenderer(typed[name], key); found != nil {
				return found
			}
		}
	case []any:
		for _, value := range typed {
			if found := findRenderer(value, key); found != nil {
				return found
			}
		}
	}
	return nil
}

// collectRenderers junta TODOS los sub-mapas con la clave pedida, en orden de
// aparición (que es el orden de la lista en pantalla).
func collectRenderers(root any, key string, out *[]map[string]any) {
	switch typed := root.(type) {
	case map[string]any:
		if inner, ok := typed[key].(map[string]any); ok {
			*out = append(*out, inner)
		}
		// Se recorren las claves ordenadas para que la extracción sea estable
		// entre llamadas: el orden de un map de Go no lo es.
		keys := make([]string, 0, len(typed))
		for name := range typed {
			keys = append(keys, name)
		}
		sort.Strings(keys)
		for _, name := range keys {
			collectRenderers(typed[name], key, out)
		}
	case []any:
		for _, value := range typed {
			collectRenderers(value, key, out)
		}
	}
}
