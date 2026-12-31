package settings

import (
	"encoding/json"
	"fmt"
	"os"
	"path/filepath"
	"regexp"
	"strconv"
	"strings"

	toml "github.com/pelletier/go-toml/v2"
)

// parseTOML decodifica un documento en un mapa anidado. Un archivo vacío es un
// documento vacío, no un error: los archivos de dominio se crean así.
func parseTOML(content string) (map[string]any, error) {
	doc := map[string]any{}
	if strings.TrimSpace(content) == "" {
		return doc, nil
	}
	if err := toml.Unmarshal([]byte(content), &doc); err != nil {
		return nil, err
	}
	return doc, nil
}

// writeAtomic escribe con temporal en el mismo directorio + rename. Un panel
// que lee mientras el backend escribe nunca ve un archivo a medias.
func writeAtomic(path string, data []byte) error {
	dir := filepath.Dir(path)
	if err := os.MkdirAll(dir, 0o755); err != nil {
		return err
	}
	tmp, err := os.CreateTemp(dir, filepath.Base(path)+".*.tmp")
	if err != nil {
		return err
	}
	name := tmp.Name()
	cleanup := func() { _ = os.Remove(name) }
	if _, err := tmp.Write(data); err != nil {
		_ = tmp.Close()
		cleanup()
		return err
	}
	if err := tmp.Close(); err != nil {
		cleanup()
		return err
	}
	if err := os.Chmod(name, 0o644); err != nil {
		cleanup()
		return err
	}
	if err := os.Rename(name, path); err != nil {
		cleanup()
		return err
	}
	return nil
}

// readFileOrEmpty devuelve el contenido y si el archivo existía. Un archivo
// ausente no es error: se crea al primer `set`.
func readFileOrEmpty(path string) (string, bool, error) {
	raw, err := os.ReadFile(path)
	if err != nil {
		if os.IsNotExist(err) {
			return "", false, nil
		}
		return "", false, err
	}
	return string(raw), true, nil
}

// normalizeHeader devuelve el nombre de tabla de una línea `[x]` o `[[x]]`.
func normalizeHeader(line string) (string, bool) {
	trimmed := strings.TrimSpace(line)
	if !strings.HasPrefix(trimmed, "[") {
		return "", false
	}
	if strings.HasPrefix(trimmed, "[[") {
		end := strings.Index(trimmed, "]]")
		if end < 0 {
			return "", false
		}
		return strings.TrimSpace(trimmed[2:end]), true
	}
	end := strings.Index(trimmed, "]")
	if end < 0 {
		return "", false
	}
	return strings.TrimSpace(trimmed[1:end]), true
}

// splitKeySegments parsea una ruta TOML separando segmentos citados:
// `keybinds."Mod+Return"` y `[output."eDP-1"]` dan los segmentos reales, sin
// comillas. Es la única forma de comparar claves: `lineKey` con Trim rompía
// `keybinds."Mod+Return"` en `keybinds."Mod+Return`.
func splitKeySegments(key string) []string {
	segments := []string{}
	var current strings.Builder
	var quote byte
	flush := func() {
		segments = append(segments, current.String())
		current.Reset()
	}
	for index := 0; index < len(key); index++ {
		char := key[index]
		if quote != 0 {
			if quote == '"' && char == '\\' && index+1 < len(key) {
				index++
				current.WriteByte(key[index])
				continue
			}
			if char == quote {
				quote = 0
				continue
			}
			current.WriteByte(char)
			continue
		}
		switch char {
		case '"', '\'':
			quote = char
		case '.':
			flush()
		case ' ', '	':
			// Espacios fuera de comillas no son parte de la clave.
		default:
			current.WriteByte(char)
		}
	}
	flush()
	return segments
}

func sameSegments(left, right []string) bool {
	if len(left) != len(right) {
		return false
	}
	for index := range left {
		if left[index] != right[index] {
			return false
		}
	}
	return true
}

var bareKey = regexp.MustCompile(`^[A-Za-z0-9_-]+$`)

// formatKeySegment cita un segmento que no es bare key. Sin esto,
// `Mod+Return` se escribía sin comillas y el TOML quedaba inválido.
func formatKeySegment(segment string) string {
	if bareKey.MatchString(segment) {
		return segment
	}
	return strconv.Quote(segment)
}

func formatKeyPath(segments []string) string {
	parts := make([]string, 0, len(segments))
	for _, segment := range segments {
		parts = append(parts, formatKeySegment(segment))
	}
	return strings.Join(parts, ".")
}

// lineKeySegments devuelve los segmentos de la clave de una línea
// `clave = valor`. Conserva la información de citado vía segmentos.
func lineKeySegments(line string) ([]string, bool) {
	trimmed := strings.TrimSpace(line)
	if trimmed == "" || strings.HasPrefix(trimmed, "#") || strings.HasPrefix(trimmed, "[") {
		return nil, false
	}
	equal := indexOutsideQuotes(trimmed, '=')
	if equal < 0 {
		return nil, false
	}
	key := strings.TrimSpace(trimmed[:equal])
	if key == "" {
		return nil, false
	}
	segments := splitKeySegments(key)
	if len(segments) == 0 || segments[len(segments)-1] == "" {
		return nil, false
	}
	return segments, true
}

// indexOutsideQuotes busca un byte fuera de comillas simples o dobles.
func indexOutsideQuotes(text string, target byte) int {
	var quote byte
	for index := 0; index < len(text); index++ {
		char := text[index]
		switch {
		case quote == 0 && (char == '"' || char == '\''):
			quote = char
		case quote != 0 && char == quote:
			quote = 0
		case quote == '"' && char == '\\':
			index++ // el siguiente byte es parte del escape
		case quote == 0 && char == target:
			return index
		}
	}
	return -1
}

// commentIndex devuelve el `#` que abre un comentario de fin de línea,
// ignorando los `#` dentro de strings (`url = "a#b"`).
func commentIndex(line string) int {
	equal := indexOutsideQuotes(line, '=')
	if equal < 0 {
		return -1
	}
	offset := indexOutsideQuotes(line[equal+1:], '#')
	if offset < 0 {
		return -1
	}
	return equal + 1 + offset
}

func leadingWhitespace(line string) string {
	return line[:len(line)-len(strings.TrimLeft(line, " \t"))]
}

// splitKey ya no se usa: la ruta se parte con splitKeySegments.

// isScalarValue dice si el valor se escribe en una sola línea: escalares y
// arrays de escalares (position = [0, 0]). Un array de tablas o un mapa van
// como bloque.
func isScalarValue(value any) bool {
	_, err := serializeInline(value)
	return err == nil
}

// serializeInline produce el literal TOML de un valor en una línea. Los strings
// van con comillas dobles y escapes: un `#` o un `"` dentro del valor no rompe
// el archivo. Los arrays de escalares se escriben inline.
func serializeInline(value any) (string, error) {
	switch typed := value.(type) {
	case bool:
		return strconv.FormatBool(typed), nil
	case string:
		return strconv.Quote(typed), nil
	case int:
		return strconv.Itoa(typed), nil
	case int64:
		return strconv.FormatInt(typed, 10), nil
	case float64:
		return strconv.FormatFloat(typed, 'g', -1, 64), nil
	case json.Number:
		return typed.String(), nil
	case []string:
		items := make([]string, 0, len(typed))
		for _, item := range typed {
			serialized, err := serializeInline(item)
			if err != nil {
				return "", err
			}
			items = append(items, serialized)
		}
		return "[" + strings.Join(items, ", ") + "]", nil
	case []any:
		items := make([]string, 0, len(typed))
		for _, item := range typed {
			serialized, err := serializeInline(item)
			if err != nil {
				return "", err
			}
			items = append(items, serialized)
		}
		return "[" + strings.Join(items, ", ") + "]", nil
	default:
		return "", Usagef("valor no escalar")
	}
}

// serializeScalar se mantiene como alias de serializeInline para no duplicar la
// tabla de escapes.
func serializeScalar(value any) (string, error) { return serializeInline(value) }

// findSection devuelve el rango [inicio, fin) de la tabla. Para la raíz el
// inicio es -1 y termina en el primer encabezado. Compara por segmentos: un
// encabezado `[output."eDP-1"]` matchea la tabla ["output","eDP-1"].
func findSection(lines []string, table []string) (int, int, bool) {
	if len(table) == 0 {
		for index, line := range lines {
			if _, ok := normalizeHeader(line); ok {
				return -1, index, true
			}
		}
		return -1, len(lines), true
	}
	start := -1
	for index, line := range lines {
		header, ok := normalizeHeader(line)
		if !ok {
			continue
		}
		if start < 0 {
			if sameSegments(splitKeySegments(header), table) {
				start = index
			}
			continue
		}
		return start, index, true
	}
	if start >= 0 {
		return start, len(lines), true
	}
	return 0, 0, false
}

func insertLine(lines []string, index int, line string) []string {
	out := make([]string, 0, len(lines)+1)
	out = append(out, lines[:index]...)
	out = append(out, line)
	out = append(out, lines[index:]...)
	return out
}

// patchScalar reemplaza SOLO la línea de la clave dentro de su tabla. Todo lo
// demás —comentarios, orden, indentación, claves desconocidas y el token
// citado original (`"Mod+Return"`)— queda intacto. Es la regla dura del
// contrato: un cambio escalar nunca reescribe el archivo.
func patchScalar(content, key string, value any) (string, error) {
	segments := splitKeySegments(key)
	if len(segments) == 0 || segments[len(segments)-1] == "" {
		return "", Usagef("clave inválida: %q", key)
	}
	leaf := segments[len(segments)-1]
	table := segments[:len(segments)-1]
	serialized, err := serializeInline(value)
	if err != nil {
		return "", err
	}
	lines := strings.Split(content, "\n")
	// Una clave no puede ser valor inline y tabla a la vez: si ya existe un
	// bloque con ese path (`[keybinds."Mod+T"]`), se borra entero antes de
	// escribir la línea. Si no, TOML falla con "cannot redefine existing
	// table".
	if start, stop, ok := findBlockRange(lines, segments); ok {
		lines = append(lines[:start], lines[stop:]...)
	}
	start, end, found := findSection(lines, table)
	if found {
		from := 0
		if start >= 0 {
			from = start + 1
		}
		for index := from; index < end; index++ {
			lineSegments, ok := lineKeySegments(lines[index])
			if !ok || !matchesLineKey(lineSegments, segments, leaf) {
				continue
			}
			original := lines[index]
			equal := indexOutsideQuotes(original, '=')
			if equal < 0 {
				continue
			}
			// Se conserva el token de clave tal cual estaba (con o sin
			// comillas) y sólo se reemplaza el valor.
			originalKey := strings.TrimRight(original[:equal], " 	")
			comment := ""
			if position := commentIndex(original); position >= 0 {
				comment = " " + strings.TrimSpace(original[position:])
			}
			lines[index] = originalKey + " = " + serialized + comment
			return strings.Join(lines, "\n"), nil
		}
		if start >= 0 {
			insertAt := start + 1
			for index := end - 1; index > start; index-- {
				if strings.TrimSpace(lines[index]) != "" {
					insertAt = index + 1
					break
				}
			}
			lines = insertLine(lines, insertAt, formatKeySegment(leaf)+" = "+serialized)
			return strings.Join(lines, "\n"), nil
		}
		// Raíz: se inserta al final del bloque raíz (antes del primer
		// encabezado).
		lines = insertLine(lines, end, formatKeyPath(segments)+" = "+serialized)
		return strings.Join(lines, "\n"), nil
	}
	trimmed := strings.TrimRight(strings.Join(lines, "\n"), "\n")
	if trimmed != "" {
		trimmed += "\n\n"
	}
	return trimmed + "[" + formatKeyPath(table) + "]\n" +
		formatKeySegment(leaf) + " = " + serialized + "\n", nil
}

// matchesLineKey acepta la clave escrita completa (`a.b.c = 1`) o la hoja
// dentro de su tabla (`c = 1`).
func matchesLineKey(lineSegments, wantSegments []string, leaf string) bool {
	if sameSegments(lineSegments, wantSegments) {
		return true
	}
	return len(lineSegments) == 1 && lineSegments[0] == leaf
}

// isPrefixSegments dice si header es la clave o una subtabla suya.
func isPrefixSegments(header, key []string) bool {
	if len(header) < len(key) {
		return false
	}
	return sameSegments(header[:len(key)], key)
}

// findBlockRange devuelve [start, stop) de todas las tablas cuyo header es la
// clave o una subtabla suya, con su cuerpo. Es lo que hay que borrar antes de
// convertir una tabla en un valor inline.
func findBlockRange(lines []string, key []string) (int, int, bool) {
	start := -1
	for index, line := range lines {
		header, ok := normalizeHeader(line)
		if !ok {
			continue
		}
		headerSegments := splitKeySegments(header)
		if start < 0 {
			if isPrefixSegments(headerSegments, key) {
				start = index
			}
			continue
		}
		if !isPrefixSegments(headerSegments, key) {
			return start, index, true
		}
	}
	if start >= 0 {
		return start, len(lines), true
	}
	return 0, 0, false
}

// findValueLine devuelve la línea `clave = valor` de una ruta completa,
// considerando la tabla en la que está escrita. Es la forma de encontrar el
// valor inline antes de convertirlo en tabla.
func findValueLine(lines []string, segments []string) int {
	var current []string
	for index, line := range lines {
		if header, ok := normalizeHeader(line); ok {
			current = splitKeySegments(header)
			continue
		}
		lineSegments, ok := lineKeySegments(line)
		if !ok {
			continue
		}
		full := make([]string, 0, len(current)+len(lineSegments))
		full = append(full, current...)
		full = append(full, lineSegments...)
		if sameSegments(full, segments) {
			return index
		}
	}
	return -1
}

// stripParentHeader quita el encabezado del padre del bloque serializado:
// cuando `[keybinds]` ya existe, insertar el bloque completo duplicaría la
// tabla. El resultado empieza en `[keybinds."Mod+T"]`.
func stripParentHeader(block string, parent []string) string {
	lines := strings.Split(block, "\n")
	if len(lines) == 0 {
		return block
	}
	header, ok := normalizeHeader(lines[0])
	if !ok || !sameSegments(splitKeySegments(header), parent) {
		return block
	}
	lines = lines[1:]
	if len(lines) > 0 && strings.TrimSpace(lines[0]) == "" {
		lines = lines[1:]
	}
	return strings.Join(lines, "\n")
}

// patchBlock serializa el bloque completo con go-toml/v2 y reemplaza el
// existente. Arma la ruta anidada real: escribir `output.eDP-1` produce
// `[output."eDP-1"]`, no una tabla llamada `output.eDP-1`. Si el padre ya
// existe, inserta sólo el bloque hijo al final de su sección (sin repetir el
// header del padre) y borra la línea inline previa. Los comentarios internos
// del bloque se pierden: es el precio de editar listas y está avisado en el
// README.
func patchBlock(content, key string, value any) (string, error) {
	segments := splitKeySegments(key)
	if len(segments) == 0 || segments[len(segments)-1] == "" {
		return "", Usagef("clave inválida: %q", key)
	}
	doc := map[string]any{}
	cursor := doc
	for index := 0; index < len(segments)-1; index++ {
		next := map[string]any{}
		cursor[segments[index]] = next
		cursor = next
	}
	cursor[segments[len(segments)-1]] = value
	raw, err := toml.Marshal(doc)
	if err != nil {
		return "", Conflictf("serializando %s: %v", key, err)
	}
	block := strings.TrimRight(string(raw), "\n")
	parent := segments[:len(segments)-1]

	lines := strings.Split(content, "\n")
	// Un valor inline con el mismo path no puede convivir con la tabla.
	if index := findValueLine(lines, segments); index >= 0 {
		lines = append(lines[:index], lines[index+1:]...)
	}
	parentStart, parentEnd, parentFound := 0, 0, false
	if len(parent) > 0 {
		parentStart, parentEnd, parentFound = findSection(lines, parent)
	}
	child := block
	if parentFound {
		child = stripParentHeader(block, parent)
	}
	if start, stop, ok := findBlockRange(lines, segments); ok {
		out := make([]string, 0, len(lines)+len(strings.Split(child, "\n")))
		out = append(out, lines[:start]...)
		out = append(out, strings.Split(child, "\n")...)
		out = append(out, lines[stop:]...)
		return strings.Join(out, "\n"), nil
	}
	if parentFound {
		insertAt := parentEnd
		for index := parentEnd - 1; index > parentStart; index-- {
			if strings.TrimSpace(lines[index]) != "" {
				insertAt = index + 1
				break
			}
		}
		blockLines := strings.Split(child, "\n")
		out := make([]string, 0, len(lines)+len(blockLines)+1)
		out = append(out, lines[:insertAt]...)
		if insertAt > 0 && strings.TrimSpace(lines[insertAt-1]) != "" {
			out = append(out, "")
		}
		out = append(out, blockLines...)
		out = append(out, lines[insertAt:]...)
		return strings.Join(out, "\n"), nil
	}
	trimmed := strings.TrimRight(strings.Join(lines, "\n"), "\n")
	if trimmed != "" {
		trimmed += "\n\n"
	}
	return trimmed + block + "\n", nil
}

// patchTOMLValue elige el pather según el tipo: escalar por línea, tabla o
// array por bloque.
func patchTOMLValue(content, key string, value any) (string, error) {
	if isScalarValue(value) {
		return patchScalar(content, key, value)
	}
	return patchBlock(content, key, value)
}

// removeTOMLKey borra la clave del contenido y devuelve el contenido nuevo y
// si la clave estaba. Preserva el resto del archivo: comentarios, orden,
// claves desconocidas y las secciones que quedan vacías (H-05). Si la clave
// nombra una tabla, se borra el bloque entero con su cuerpo.
func removeTOMLKey(content, key string) (string, bool, error) {
	segments := splitKeySegments(key)
	if len(segments) == 0 || segments[len(segments)-1] == "" {
		return content, false, Usagef("clave inválida: %q", key)
	}
	lines := strings.Split(content, "\n")
	out := make([]string, 0, len(lines))
	current := []string{}
	skipping := false
	removed := false
	for _, line := range lines {
		if header, ok := normalizeHeader(line); ok {
			headerSegments := splitKeySegments(header)
			// La clave nombra una tabla (o una subtabla): se borra el bloque.
			if len(headerSegments) >= len(segments) && sameSegments(headerSegments[:len(segments)], segments) {
				skipping = true
				removed = true
				current = headerSegments
				continue
			}
			skipping = false
			current = headerSegments
			out = append(out, line)
			continue
		}
		if skipping {
			continue
		}
		if lineSegments, ok := lineKeySegments(line); ok {
			full := make([]string, 0, len(current)+len(lineSegments))
			full = append(full, current...)
			full = append(full, lineSegments...)
			if sameSegments(full, segments) ||
				(len(full) > len(segments) && sameSegments(full[:len(segments)], segments)) {
				removed = true
				continue
			}
		}
		out = append(out, line)
	}
	return strings.Join(out, "\n"), removed, nil
}

// lookupPath busca una clave punteada en el documento usando segmentos TOML
// (respeta claves citadas). Prueba primero la clave restante entera para que
// las claves de keybinds con puntos no se partan mal.
func lookupPath(doc map[string]any, key string) (any, bool) {
	parts := splitKeySegments(key)
	if len(parts) == 0 || parts[len(parts)-1] == "" {
		return nil, false
	}
	var current any = doc
	for index := 0; index < len(parts); index++ {
		table, ok := current.(map[string]any)
		if !ok {
			return nil, false
		}
		rest := strings.Join(parts[index:], ".")
		if value, exists := table[rest]; exists {
			return value, true
		}
		value, exists := table[parts[index]]
		if !exists {
			return nil, false
		}
		current = value
	}
	return current, true
}

// setPath escribe una clave punteada creando las tablas intermedias.
func setPath(doc map[string]any, key string, value any) {
	parts := splitKeySegments(key)
	if len(parts) == 0 || parts[len(parts)-1] == "" {
		return
	}
	current := doc
	for index := 0; index < len(parts)-1; index++ {
		next, ok := current[parts[index]].(map[string]any)
		if !ok {
			next = map[string]any{}
			current[parts[index]] = next
		}
		current = next
	}
	current[parts[len(parts)-1]] = value
}

// flatten convierte un documento en hoja→valor con claves punteadas. Los
// arrays se tratan como hoja: un array de tablas se compara entero.
func flatten(prefix string, value any, out map[string]any) {
	if table, ok := value.(map[string]any); ok {
		for key, child := range table {
			name := key
			if prefix != "" {
				name = prefix + "." + key
			}
			flatten(name, child, out)
		}
		return
	}
	out[prefix] = value
}

// countLeaves cuenta las hojas de un documento (lo que muestra `preset show`).
func countLeaves(doc map[string]any) int {
	flat := map[string]any{}
	flatten("", doc, flat)
	return len(flat)
}

// canonicalJSON normaliza un valor para comparar overrides: un int que viene de
// TOML y el mismo número leído de JSON deben comparar iguales.
func canonicalJSON(value any) string {
	raw, err := json.Marshal(value)
	if err != nil {
		return fmt.Sprintf("%v", value)
	}
	return string(raw)
}
