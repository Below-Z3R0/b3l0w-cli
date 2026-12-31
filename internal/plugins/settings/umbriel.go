package settings

import (
	"encoding/json"
	"fmt"
	"os"
	"path/filepath"
	"regexp"
	"sort"
	"strconv"
	"strings"
	"time"
)

// Option es una entrada de `umbriel config schema --json`. El schema es la
// fuente de verdad de tipos y rangos: acá no se hardcodea ninguna clave.
type Option struct {
	Path    string   `json:"path"`
	Type    string   `json:"type"`
	Min     *float64 `json:"min,omitempty"`
	Max     *float64 `json:"max,omitempty"`
	Default any      `json:"default,omitempty"`
	Format  string   `json:"format,omitempty"`
	// Values son los valores válidos de un enum: el schema los trae y sin
	// ellos el backend acepta cualquier string (H-03).
	Values []string `json:"values,omitempty"`
}

// Schema es el documento del binario, con la revisión como versión de cache.
type Schema struct {
	Version  string   `json:"version"`
	Revision string   `json:"revision"`
	Options  []Option `json:"options"`
}

var unsafeName = regexp.MustCompile(`[^A-Za-z0-9._-]+`)

// UmbrielSchema devuelve el schema cacheado por revisión. `--refresh` fuerza
// una corrida; sin él se usa el cache más nuevo, y si el binario falla el cache
// sigue sirviendo (el panel no se queda sin páginas porque Umbriel no corre).
func (b *Backend) UmbrielSchema(refresh bool) (json.RawMessage, error) {
	if !refresh {
		if cached, ok := b.latestSchema(); ok {
			return cached, nil
		}
	}
	stdout, stderr, err := runBinary(b.UmbrielBin, 5*time.Second, "config", "schema", "--json")
	if err != nil {
		if cached, ok := b.latestSchema(); ok {
			return cached, nil
		}
		message := strings.TrimSpace(stderr)
		if message == "" {
			message = err.Error()
		}
		return nil, Usagef("umbriel config schema: %s", firstLine(message))
	}
	raw := json.RawMessage(strings.TrimSpace(stdout))
	if !json.Valid(raw) {
		return nil, Usagef("umbriel config schema devolvió JSON inválido")
	}
	var schema Schema
	_ = json.Unmarshal(raw, &schema)
	name := "umbriel-" + unsafeName.ReplaceAllString(schema.Revision, "_") + ".json"
	if schema.Revision == "" {
		name = "umbriel-" + b.stamp() + ".json"
	}
	if err := os.MkdirAll(b.Paths.SchemaCacheDir(), 0o755); err == nil {
		_ = os.WriteFile(filepath.Join(b.Paths.SchemaCacheDir(), name), raw, 0o644)
	}
	return raw, nil
}

// latestSchema devuelve el cache más nuevo del directorio.
func (b *Backend) latestSchema() (json.RawMessage, bool) {
	entries, err := os.ReadDir(b.Paths.SchemaCacheDir())
	if err != nil {
		return nil, false
	}
	newest := ""
	var newestTime time.Time
	for _, entry := range entries {
		name := entry.Name()
		if entry.IsDir() || !strings.HasPrefix(name, "umbriel-") || !strings.HasSuffix(name, ".json") {
			continue
		}
		info, err := entry.Info()
		if err != nil {
			continue
		}
		if newest == "" || info.ModTime().After(newestTime) {
			newest = name
			newestTime = info.ModTime()
		}
	}
	if newest == "" {
		return nil, false
	}
	raw, err := os.ReadFile(filepath.Join(b.Paths.SchemaCacheDir(), newest))
	if err != nil || !json.Valid(raw) {
		return nil, false
	}
	return json.RawMessage(raw), true
}

// schemaOption busca la opción del schema que corresponde a la clave. Los
// patterns usan `<name>` como comodín de un segmento (`keybinds.<name>`,
// `output.<name>.position`); gana la opción más específica (más segmentos
// literales).
func (b *Backend) schemaOption(key string) (*Option, bool, error) {
	raw, err := b.UmbrielSchema(false)
	if err != nil {
		return nil, false, err
	}
	var schema Schema
	if err := json.Unmarshal(raw, &schema); err != nil {
		return nil, false, Usagef("schema cacheado ilegible: %v", err)
	}
	keySegments := splitKeySegments(key)
	var best *Option
	bestScore := -1
	for index := range schema.Options {
		option := &schema.Options[index]
		score := patternScore(keySegments, splitKeySegments(option.Path))
		if score > bestScore {
			best = option
			bestScore = score
		}
	}
	if best != nil {
		return best, true, nil
	}
	// Sin pattern exacto, una opción map contenedora sigue sirviendo para
	// aceptar claves hijas (global_shortcuts es map y sus hijos tienen su
	// propio pattern).
	var container *Option
	containerSegments := 0
	for index := range schema.Options {
		option := &schema.Options[index]
		if !strings.EqualFold(option.Type, "map") {
			continue
		}
		optionSegments := splitKeySegments(option.Path)
		if len(optionSegments) >= len(keySegments) || !sameSegments(keySegments[:len(optionSegments)], optionSegments) {
			continue
		}
		if len(optionSegments) > containerSegments {
			container = option
			containerSegments = len(optionSegments)
		}
	}
	return container, true, nil
}

// patternScore devuelve -1 si el pattern no matchea la clave; si matchea, más
// segmentos literales (y más profundidad) es más específico.
func patternScore(keySegments, pattern []string) int {
	if len(keySegments) != len(pattern) {
		return -1
	}
	literal := 0
	for index := range pattern {
		if pattern[index] == "<name>" {
			continue
		}
		if pattern[index] != keySegments[index] {
			return -1
		}
		literal++
	}
	return literal*100 + len(pattern)
}

var domainFiles = []string{
	"appearance.toml", "rules.toml", "keybinds.toml",
	"input.toml", "windows.toml", "general.toml",
}

// domainFileFor mapea un prefijo de clave a su archivo de dominio.
func domainFileFor(key string) string {
	type rule struct{ prefix, file string }
	rules := []rule{
		{"appearance.", "appearance.toml"},
		{"animation.", "appearance.toml"},
		{"effects.", "appearance.toml"},
		{"colors.", "appearance.toml"},
		{"window_rule", "rules.toml"},
		{"layer_rule", "rules.toml"},
		{"keybinds", "keybinds.toml"},
		{"global_shortcuts", "keybinds.toml"},
		{"input.", "input.toml"},
		{"layout.", "windows.toml"},
		{"workspace", "windows.toml"},
		{"scratchpad", "windows.toml"},
		{"overview.", "windows.toml"},
		// Dominios propios: sin regla caían en general.toml, que quedaba
		// como cajón de sastre (H-09).
		{"hot_corners.", "hot_corners.toml"},
		{"workspaces.", "workspaces.toml"},
		{"events.", "events.toml"},
		{"screencast.", "screencast.toml"},
	}
	for _, entry := range rules {
		if key != entry.prefix && !strings.HasPrefix(key, entry.prefix) {
			continue
		}
		if strings.HasSuffix(entry.prefix, ".") || key == entry.prefix || strings.HasPrefix(key, entry.prefix+".") {
			return entry.file
		}
	}
	return "general.toml"
}

// domainPath resuelve el archivo destino; `--file` lo fuerza (validado, sin
// traversal).
func (b *Backend) domainPath(key, override string) (string, string, error) {
	name := domainFileFor(key)
	if override != "" {
		name = strings.TrimPrefix(override, "b3l0w/")
		if !strings.HasSuffix(name, ".toml") {
			name += ".toml"
		}
	}
	clean := filepath.Clean(name)
	if filepath.IsAbs(clean) || clean == ".." || strings.HasPrefix(clean, ".."+string(filepath.Separator)) {
		return "", "", Usagef("archivo de dominio inválido: %q", override)
	}
	return filepath.Join(b.Paths.DomainDir(), clean), filepath.ToSlash(filepath.Join("b3l0w", clean)), nil
}

// GetResult es la salida de `umbriel get`.
type GetResult struct {
	Key     string `json:"key"`
	Value   any    `json:"value"`
	Type    string `json:"type"`
	Default any    `json:"default,omitempty"`
	Source  string `json:"source"`
}

// UmbrielGet lee el valor efectivo: config.toml más sus includes
// (`[include].files` y `[include.optional].files`), en orden, último gana. Una
// clave escrita en un archivo pero ausente del schema devuelve su valor; una
// clave que no está en ningún archivo devuelve el default del schema.
func (b *Backend) UmbrielGet(key string) (GetResult, error) {
	if key == "" {
		return GetResult{}, Usagef("falta la clave")
	}
	option, _, _ := b.schemaOption(key)
	sources, err := b.effectiveSources()
	if err != nil {
		return GetResult{}, err
	}
	result := GetResult{Key: key}
	found := false
	for _, source := range sources {
		content, exists, err := readFileOrEmpty(source.Path)
		if err != nil {
			return GetResult{}, Usagef("leyendo %s: %v", source.Relative, err)
		}
		if !exists {
			continue
		}
		doc, err := parseTOML(content)
		if err != nil {
			return GetResult{}, Conflictf("%s no es TOML válido: %v", source.Relative, err)
		}
		if value, ok := lookupPath(doc, key); ok {
			result.Value = value
			result.Source = source.Relative
			found = true
		}
	}
	if !found {
		if option == nil || option.Default == nil {
			return GetResult{}, Usagef("clave desconocida o sin valor: %s", key)
		}
		result.Value = option.Default
		result.Source = "default"
	}
	if option != nil {
		result.Type = option.Type
		result.Default = option.Default
	} else {
		result.Type = inferType(result.Value)
	}
	return result, nil
}

// SnapshotEntry es un valor efectivo escalar de Umbriel. `Source` es el archivo
// que aportó el valor o `default`; `Orphan` marca una clave que ya no está en
// el schema pero sigue escrita en un TOML (se preserva, nunca se borra).
type SnapshotEntry struct {
	Value   any    `json:"value"`
	Type    string `json:"type"`
	Default any    `json:"default,omitempty"`
	Source  string `json:"source"`
	Orphan  bool   `json:"orphan,omitempty"`
}

// SnapshotResult es la salida de `umbriel snapshot`: todos los escalares en una
// sola corrida, con la revisión del schema como versión de cache.
type SnapshotResult struct {
	Revision string                   `json:"revision"`
	Count    int                      `json:"count"`
	Values   map[string]SnapshotEntry `json:"values"`
}

// snapshotScalarTypes son los tipos del schema que el panel B2 pinta como
// controles simples. Tablas, arrays de tablas, mapas y los uniones de tipo son
// B3. Los arrays simples de strings y de floats también entran: son una lista
// editable y si no llegan al panel quedan inalcanzables (H-04).
var snapshotScalarTypes = map[string]bool{
	"bool": true, "enum": true, "int": true, "float": true,
	"string": true, "color": true, "int_or_string": true,
	"string_array": true, "float_array": true,
}

// snapshotTemplateTypes son los tipos que se publican aun cuando la ruta es
// una plantilla (`ventana[]`): el panel las muestra en solo lectura bajo
// «Reglas y plantillas» (P11), así que perderlas las deja inalcanzables.
// Las plantillas de array no entran: `ventana[].tags` no es una lista
// editable, es la forma de un item.
var snapshotTemplateTypes = map[string]bool{
	"bool": true, "enum": true, "int": true, "float": true,
	"string": true, "color": true, "int_or_string": true,
}

// snapshotSkip son claves que el schema declara pero que no son un ajuste del
// usuario: los includes son la mecánica del plugin (agrega y saca archivos
// del include), no algo que el panel pueda escribir. Todo el subárbol
// `include.` queda afuera, no sólo los dos `files` que se conocían.
func snapshotSkip(path string) bool {
	return path == "include" || strings.HasPrefix(path, "include.")
}

// snapshotScalar dice si una opción del schema es un escalar publicable. Los
// patterns con `<name>` no son claves: se saltean enteros. Las plantillas
// (`ventana[]`) de tipo escalar sí se publican (son sólo lectura en el
// panel); las de array no, porque no son una lista editable (H-04).
func snapshotScalar(option Option) bool {
	if strings.ContainsAny(option.Path, "<>") {
		return false
	}
	if snapshotSkip(option.Path) {
		return false
	}
	kind := strings.ToLower(option.Type)
	if !snapshotScalarTypes[kind] {
		return false
	}
	if strings.Contains(option.Path, "[]") && !snapshotTemplateTypes[kind] {
		return false
	}
	return true
}

// snapshotKnown dice si el schema ya conoce la clave: ruta exacta, pattern
// `<name>` del mismo largo o hijo de un map contenedor. Es lo que separa una
// clave huérfana de una que el schema sigue declarando (aunque sea B3).
func snapshotKnown(options []Option, key string) bool {
	segments := splitKeySegments(key)
	for index := range options {
		if patternScore(segments, splitKeySegments(options[index].Path)) >= 0 {
			return true
		}
	}
	for index := range options {
		if !strings.EqualFold(options[index].Type, "map") {
			continue
		}
		optionSegments := splitKeySegments(options[index].Path)
		if len(optionSegments) < len(segments) && sameSegments(segments[:len(optionSegments)], optionSegments) {
			return true
		}
	}
	return false
}

// snapshotSource es un archivo ya parseado, con su nombre relativo.
type snapshotSource struct {
	relative string
	doc      map[string]any
}

// UmbrielSnapshot devuelve todos los valores efectivos escalares en un solo
// proceso: schema cacheado una vez, cada TOML parseado una vez y precedencia
// último-gana sobre `config.toml` + includes. No escribe config.
func (b *Backend) UmbrielSnapshot() (SnapshotResult, error) {
	raw, err := b.UmbrielSchema(false)
	if err != nil {
		return SnapshotResult{}, err
	}
	var schema Schema
	if err := json.Unmarshal(raw, &schema); err != nil {
		return SnapshotResult{}, Usagef("schema cacheado ilegible: %v", err)
	}
	sources, err := b.effectiveSources()
	if err != nil {
		return SnapshotResult{}, err
	}
	docs := make([]snapshotSource, 0, len(sources))
	for _, source := range sources {
		content, exists, err := readFileOrEmpty(source.Path)
		if err != nil {
			return SnapshotResult{}, Usagef("leyendo %s: %v", source.Relative, err)
		}
		if !exists {
			continue
		}
		doc, err := parseTOML(content)
		if err != nil {
			return SnapshotResult{}, Conflictf("%s no es TOML válido: %v", source.Relative, err)
		}
		docs = append(docs, snapshotSource{relative: source.Relative, doc: doc})
	}

	result := SnapshotResult{Revision: schema.Revision, Values: map[string]SnapshotEntry{}}
	for _, option := range schema.Options {
		if !snapshotScalar(option) {
			continue
		}
		entry := SnapshotEntry{Value: option.Default, Type: option.Type, Default: option.Default, Source: "default"}
		for _, doc := range docs {
			if value, ok := lookupPath(doc.doc, option.Path); ok {
				entry.Value = value
				entry.Source = doc.relative
			}
		}
		result.Values[option.Path] = entry
	}

	// Claves escalares escritas en un TOML que el schema ya no declara: se
	// devuelven como huérfanas con su tipo inferido y source real, para que el
	// panel las muestre en vez de esconderlas.
	for _, doc := range docs {
		flat := map[string]any{}
		flatten("", doc.doc, flat)
		for key, value := range flat {
			if existing, done := result.Values[key]; done && !existing.Orphan {
				continue
			}
			kind := inferType(value)
			if !snapshotScalarTypes[kind] || snapshotKnown(schema.Options, key) {
				continue
			}
			result.Values[key] = SnapshotEntry{Value: value, Type: kind, Source: doc.relative, Orphan: true}
		}
	}
	result.Count = len(result.Values)
	return result, nil
}

// configSource es un archivo que Umbriel lee, con la ruta que se informa en
// `source` (relativa a la raíz de Umbriel).
type configSource struct {
	Path     string
	Relative string
}

// effectiveSources arma la lista real de archivos: config.toml primero y
// después sus includes en orden. Los includes ausentes se saltean
// (optional) sin error.
func (b *Backend) effectiveSources() ([]configSource, error) {
	root := filepath.Join(b.Paths.UmbrielDir, "config.toml")
	content, existed, err := readFileOrEmpty(root)
	if err != nil {
		return nil, Usagef("leyendo config.toml: %v", err)
	}
	if !existed {
		return nil, nil
	}
	doc, err := parseTOML(content)
	if err != nil {
		return nil, Conflictf("config.toml de Umbriel no es TOML válido: %v", err)
	}
	sources := []configSource{{Path: root, Relative: "config.toml"}}
	seen := map[string]bool{root: true}
	for _, field := range []string{"include.files", "include.optional.files"} {
		for _, name := range includeList(doc, field) {
			path := expandConfigPath(b.Paths.UmbrielDir, name)
			if seen[path] || !fileExists(path) {
				continue
			}
			seen[path] = true
			sources = append(sources, configSource{Path: path, Relative: configRelative(b.Paths.UmbrielDir, path)})
		}
	}
	return sources, nil
}

// includeList normaliza el array de includes a []string.
func includeList(doc map[string]any, field string) []string {
	value, ok := lookupPath(doc, field)
	if !ok {
		return nil
	}
	switch typed := value.(type) {
	case []any:
		names := make([]string, 0, len(typed))
		for _, item := range typed {
			if name, ok := item.(string); ok {
				names = append(names, name)
			}
		}
		return names
	case []string:
		return typed
	}
	return nil
}

// expandConfigPath expande ~ y $VAR/${VAR} y resuelve relativo a la raíz de
// Umbriel, que es como Umbriel lee los includes.
func expandConfigPath(base, name string) string {
	name = os.ExpandEnv(name)
	if name == "~" || strings.HasPrefix(name, "~/") {
		if home, err := os.UserHomeDir(); err == nil {
			name = filepath.Join(home, strings.TrimPrefix(name, "~"))
		}
	}
	if filepath.IsAbs(name) {
		return filepath.Clean(name)
	}
	return filepath.Clean(filepath.Join(base, name))
}

func configRelative(base, path string) string {
	relative, err := filepath.Rel(base, path)
	if err != nil || strings.HasPrefix(relative, "..") {
		return filepath.ToSlash(path)
	}
	return filepath.ToSlash(relative)
}

func inferType(value any) string {
	switch value.(type) {
	case bool:
		return "bool"
	case int, int64:
		return "int"
	case float64:
		return "float"
	case string:
		return "string"
	case map[string]any:
		return "map"
	case []any:
		return "array"
	}
	return "unknown"
}

// SetResult es la salida de `umbriel set`.
type SetResult struct {
	OK       bool   `json:"ok"`
	Key      string `json:"key"`
	File     string `json:"file"`
	Backup   string `json:"backup,omitempty"`
	Reloaded bool   `json:"reloaded"`
}

// UmbrielSet valida contra el schema, escribe de forma atómica y sólo recarga si
// `umbriel config validate` acepta el resultado. Si no, restaura el estado
// anterior byte a byte: ni el archivo de dominio ni el `include` quedan
// colgando (H-02).
func (b *Backend) UmbrielSet(key, rawJSON, fileFlag string) (SetResult, error) {
	if key == "" {
		return SetResult{}, Usagef("falta la clave")
	}
	value, err := decodeJSONValue(rawJSON)
	if err != nil {
		return SetResult{}, Usagef("valor JSON inválido para %s: %v", key, err)
	}
	option, loaded, _ := b.schemaOption(key)
	if option != nil {
		if err := checkValue(*option, value); err != nil {
			return SetResult{}, err
		}
	} else if loaded {
		return SetResult{}, Conflictf("clave desconocida en el schema: %s", key)
	}
	path, relative, err := b.domainPath(key, fileFlag)
	if err != nil {
		return SetResult{}, err
	}
	// Estado previo: config.toml y el archivo de dominio, para poder volver
	// atrás byte a byte si la config queda inválida.
	rootPath := filepath.Join(b.Paths.UmbrielDir, "config.toml")
	rootBefore, rootExisted, err := readFileOrEmpty(rootPath)
	if err != nil {
		return SetResult{}, Usagef("leyendo config.toml: %v", err)
	}
	content, existed, err := readFileOrEmpty(path)
	if err != nil {
		return SetResult{}, Usagef("leyendo %s: %v", relative, err)
	}
	domainDir := filepath.Dir(path)
	domainDirExisted := fileExists(domainDir)
	// El parche se calcula antes de tocar el disco: si la clave o el valor no
	// se pueden serializar, se sale sin haber modificado nada (H-02).
	patched, err := patchTOMLValue(content, key, value)
	if err != nil {
		return SetResult{}, err
	}
	// El archivo de dominio tiene que estar incluido: si no, validate pasa
	// igual y el valor no tiene efecto. El include del plugin va al final de
	// la lista para que su escritura gane (H-01).
	// A partir de acá se toca el disco: cualquier error tiene que dejar la
	// config como estaba, include incluido (H-02).
	restore := func() {
		_ = b.restoreFile(rootPath, rootBefore, rootExisted)
	}
	if _, err := b.ensureInclude(relative); err != nil {
		return SetResult{}, err
	}
	var backupID string
	if existed {
		backupID, err = b.BackupFiles(path)
		if err != nil {
			restore()
			return SetResult{}, err
		}
	}
	if err := writeAtomic(path, []byte(patched)); err != nil {
		// El include ya quedó: se deshace para no dejar un include colgando.
		restore()
		return SetResult{}, Usagef("escribiendo %s: %v", relative, err)
	}
	validate, err := b.UmbrielValidate()
	if err != nil {
		if restoreErr := b.rollbackSet(rootPath, rootBefore, rootExisted, path, content, existed, domainDirExisted); restoreErr != nil {
			return SetResult{}, Usagef("config inválida y no se pudo restaurar: %v", restoreErr)
		}
		detail := diagnosticsSummary(validate.Diagnostics)
		if detail == "" {
			detail = err.Error()
		}
		return SetResult{}, Conflictf("config inválida después de escribir %s: %s", relative, detail)
	}
	reloaded := false
	if _, _, err := runBinary(b.UmbrielBin, 5*time.Second, "msg", "config-reload"); err == nil {
		reloaded = true
	}
	return SetResult{OK: true, Key: key, File: path, Backup: backupID, Reloaded: reloaded}, nil
}

// UnsetResult es la salida de `umbriel unset`. `removed` dice si la clave
// estaba en un archivo del plugin: si no estaba, el comando es idempotente y
// sale con 0 igual (H-05).
type UnsetResult struct {
	OK       bool   `json:"ok"`
	Key      string `json:"key"`
	File     string `json:"file,omitempty"`
	Backup   string `json:"backup,omitempty"`
	Removed  bool   `json:"removed"`
	Reloaded bool   `json:"reloaded"`
}

// unsetTarget es un archivo del plugin del que hay que borrar la clave.
type unsetTarget struct {
	path    string
	content string
	patched string
	deleted bool
}

// UmbrielUnset borra la clave del archivo de dominio del plugin. El reset del
// panel lo usa en vez de escribir el default: si no, el default queda fijado
// en el archivo del usuario y la fila nunca vuelve a "source: default" (H-05).
//
// Borra sólo la línea de la clave: el resto del archivo (comentarios, orden,
// claves desconocidas y secciones vacías) queda intacto. Si el archivo queda
// sin claves se borra y se saca su entrada del include. Si la clave no está en
// ningún archivo del plugin no hace nada y sale con 0 (idempotente).
func (b *Backend) UmbrielUnset(key string) (UnsetResult, error) {
	result := UnsetResult{Key: key}
	if key == "" {
		return result, Usagef("falta la clave")
	}
	if strings.Contains(key, "[]") {
		return result, Conflictf("%s es una plantilla del schema: no se puede borrar", key)
	}
	files, err := b.pluginFiles()
	if err != nil {
		return result, err
	}
	targets := []unsetTarget{}
	for _, path := range files {
		content, existed, err := readFileOrEmpty(path)
		if err != nil {
			return result, Usagef("leyendo %s: %v", path, err)
		}
		if !existed {
			continue
		}
		doc, err := parseTOML(content)
		if err != nil {
			return result, Conflictf("%s no es TOML válido: %v", filepath.Base(path), err)
		}
		if _, ok := lookupPath(doc, key); !ok {
			continue
		}
		patched, removed, err := removeTOMLKey(content, key)
		if err != nil {
			return result, err
		}
		if !removed {
			continue
		}
		targets = append(targets, unsetTarget{path: path, content: content, patched: patched})
	}
	if len(targets) == 0 {
		// Idempotente: la clave no estaba en ningún archivo del plugin.
		result.OK = true
		return result, nil
	}

	// Estado previo de config.toml: si algo falla, el include vuelve a estar
	// como estaba (H-05).
	rootPath := filepath.Join(b.Paths.UmbrielDir, "config.toml")
	rootBefore, rootExisted, err := readFileOrEmpty(rootPath)
	if err != nil {
		return result, Usagef("leyendo config.toml: %v", err)
	}
	// Un archivo sin claves se borra: dejarlo sería un include de un archivo
	// vacío.
	for index := range targets {
		doc, err := parseTOML(targets[index].patched)
		if err != nil {
			return result, Conflictf("%s no queda como TOML válido: %v", filepath.Base(targets[index].path), err)
		}
		leaves := map[string]any{}
		flatten("", doc, leaves)
		targets[index].deleted = len(leaves) == 0
	}
	backupPaths := []string{}
	for _, target := range targets {
		backupPaths = append(backupPaths, target.path)
	}
	if rootExisted {
		backupPaths = append(backupPaths, rootPath)
	}
	backupID, err := b.BackupFiles(backupPaths...)
	if err != nil {
		return result, err
	}
	restore := func() {
		for _, target := range targets {
			_ = writeAtomic(target.path, []byte(target.content))
		}
		_ = b.restoreFile(rootPath, rootBefore, rootExisted)
	}
	// 1. Los archivos de dominio: se reescriben o se borran.
	for _, target := range targets {
		if target.deleted {
			if err := os.Remove(target.path); err != nil && !os.IsNotExist(err) {
				restore()
				return result, Usagef("borrando %s: %v", filepath.Base(target.path), err)
			}
			continue
		}
		if err := writeAtomic(target.path, []byte(target.patched)); err != nil {
			restore()
			return result, Usagef("escribiendo %s: %v", filepath.Base(target.path), err)
		}
	}
	// 2. El include de los archivos borrados.
	updated := rootBefore
	if !rootExisted {
		updated = "[include]\nfiles = []\n\n[include.optional]\nfiles = []\n"
	}
	includeChanged := false
	for _, target := range targets {
		if !target.deleted {
			continue
		}
		relative := configRelative(b.Paths.UmbrielDir, target.path)
		next, ok := removeIncludeName(updated, relative)
		if ok {
			updated = next
			includeChanged = true
		}
	}
	if includeChanged {
		if err := writeAtomic(rootPath, []byte(updated)); err != nil {
			restore()
			return result, Usagef("escribiendo config.toml: %v", err)
		}
	}
	// 3. Validar: si la config queda inválida, se restaura todo.
	validate, err := b.UmbrielValidate()
	if err != nil {
		restore()
		detail := diagnosticsSummary(validate.Diagnostics)
		if detail == "" {
			detail = err.Error()
		}
		return result, Conflictf("config inválida después de borrar %s: %s", key, detail)
	}
	reloaded := false
	if _, _, err := runBinary(b.UmbrielBin, 5*time.Second, "msg", "config-reload"); err == nil {
		reloaded = true
	}
	result.OK = true
	result.Removed = true
	result.File = targets[len(targets)-1].path
	result.Backup = backupID
	result.Reloaded = reloaded
	return result, nil
}

// pluginFiles devuelve los archivos de dominio del plugin en el orden en que
// Umbriel los lee: los incluidos en config.toml y, después, los que están en
// el directorio del plugin pero no incluidos (no tienen efecto, pero se
// limpian igual).
func (b *Backend) pluginFiles() ([]string, error) {
	sources, err := b.effectiveSources()
	if err != nil {
		return nil, err
	}
	ordered := []string{}
	seen := map[string]bool{}
	for _, source := range sources {
		if !isPluginInclude(source.Relative) {
			continue
		}
		if seen[source.Path] {
			continue
		}
		seen[source.Path] = true
		ordered = append(ordered, source.Path)
	}
	entries, err := os.ReadDir(b.Paths.DomainDir())
	if err != nil {
		if os.IsNotExist(err) {
			return ordered, nil
		}
		return nil, Usagef("leyendo %s: %v", b.Paths.DomainDir(), err)
	}
	names := []string{}
	for _, entry := range entries {
		if entry.IsDir() || !strings.HasSuffix(entry.Name(), ".toml") {
			continue
		}
		names = append(names, entry.Name())
	}
	sort.Strings(names)
	for _, name := range names {
		path := filepath.Join(b.Paths.DomainDir(), name)
		if seen[path] {
			continue
		}
		seen[path] = true
		ordered = append(ordered, path)
	}
	return ordered, nil
}

// removeIncludeName saca un archivo de las listas de include del config.toml
// sin tocar el resto del archivo. Si la sección no existe, no hace nada: no
// se crea una lista vacía donde no la había.
func removeIncludeName(content, name string) (string, bool) {
	updated := content
	changed := false
	for _, section := range []string{"include", "include.optional"} {
		doc, err := parseTOML(updated)
		if err != nil {
			return content, false
		}
		lines := strings.Split(updated, "\n")
		sectionStart, _, _, _, _ := scanIncludeFiles(lines, section)
		if sectionStart < 0 {
			continue
		}
		names := includeList(doc, section+".files")
		filtered := []string{}
		found := false
		for _, item := range names {
			if item == name {
				found = true
				continue
			}
			filtered = append(filtered, item)
		}
		if !found {
			continue
		}
		next, ok := setIncludeFiles(updated, section, filtered)
		if !ok {
			continue
		}
		updated = next
		changed = true
	}
	return updated, changed
}

// rollbackSet deja la config como estaba antes del set: config.toml byte a
// byte (así el include agregado también se cae) y el archivo de dominio con
// su contenido previo, o borrado si lo creó esta llamada (H-02).
func (b *Backend) rollbackSet(rootPath, rootBefore string, rootExisted bool, path, content string, existed, domainDirExisted bool) error {
	if err := b.restoreFile(rootPath, rootBefore, rootExisted); err != nil {
		return err
	}
	if existed {
		return writeAtomic(path, []byte(content))
	}
	if err := os.Remove(path); err != nil && !os.IsNotExist(err) {
		return err
	}
	if !domainDirExisted {
		// El directorio lo creó esta llamada: si quedó vacío, se va con él.
		_ = os.Remove(filepath.Dir(path))
	}
	return nil
}

// restoreFile devuelve un archivo a su contenido previo; si no existía, lo
// borra.
func (b *Backend) restoreFile(path, before string, existed bool) error {
	if existed {
		return writeAtomic(path, []byte(before))
	}
	if err := os.Remove(path); err != nil && !os.IsNotExist(err) {
		return err
	}
	return nil
}

// restoreBackup devuelve el archivo a su estado previo. Si no existía, lo
// borra: el `set` no debe dejar un archivo nuevo con una config inválida.
func (b *Backend) restoreBackup(path, backupID string, existed bool) error {
	if !existed {
		if err := os.Remove(path); err != nil && !os.IsNotExist(err) {
			return err
		}
		return nil
	}
	data, err := os.ReadFile(filepath.Join(b.Paths.BackupsDir(), backupID, filepath.Base(path)))
	if err != nil {
		return err
	}
	return writeAtomic(path, data)
}

// diagnosticsSummary resume los diagnósticos de la validación en una línea
// legible: el error tiene que decir qué está mal, no "config inválida"
// genérico (H-03).
func diagnosticsSummary(diagnostics []any) string {
	messages := []string{}
	for _, item := range diagnostics {
		switch typed := item.(type) {
		case string:
			if trimmed := strings.TrimSpace(typed); trimmed != "" {
				messages = append(messages, trimmed)
			}
		case map[string]any:
			message, _ := typed["message"].(string)
			message = strings.TrimSpace(message)
			if message == "" {
				continue
			}
			messages = append(messages, diagnosticLabel(typed, message))
		}
	}
	return strings.Join(messages, "; ")
}

// diagnosticLabel arma la etiqueta de un diagnóstico: severidad, mensaje y
// dónde está. El error tiene que decir qué está mal y en qué archivo, no
// "config inválida" a secas (H-03).
func diagnosticLabel(diagnostic map[string]any, message string) string {
	label := message
	severity, _ := diagnostic["severity"].(string)
	if severity = strings.TrimSpace(severity); severity != "" {
		label = severity + ": " + label
	}
	if location := diagnosticLocation(diagnostic); location != "" {
		label += " (" + location + ")"
	}
	return label
}

// diagnosticLocation arma "archivo:línea" del diagnóstico: el usuario tiene
// que poder abrir el archivo donde quedó el valor inválido.
func diagnosticLocation(diagnostic map[string]any) string {
	file, _ := diagnostic["file"].(string)
	file = strings.TrimSpace(file)
	if file == "" {
		return ""
	}
	line := ""
	switch typed := diagnostic["line"].(type) {
	case float64:
		line = strconv.Itoa(int(typed))
	case int:
		line = strconv.Itoa(typed)
	case json.Number:
		line = typed.String()
	}
	if line == "" {
		return file
	}
	return file + ":" + line
}

// decodeJSONValue parsea el valor JSON del argumento conservando enteros.
func decodeJSONValue(raw string) (any, error) {
	decoder := json.NewDecoder(strings.NewReader(raw))
	decoder.UseNumber()
	var value any
	if err := decoder.Decode(&value); err != nil {
		return nil, err
	}
	return normalizeJSON(value), nil
}

func normalizeJSON(value any) any {
	switch typed := value.(type) {
	case json.Number:
		if integer, err := typed.Int64(); err == nil {
			return integer
		}
		if number, err := typed.Float64(); err == nil {
			return number
		}
		return typed.String()
	case map[string]any:
		for key, child := range typed {
			typed[key] = normalizeJSON(child)
		}
		return typed
	case []any:
		for index, child := range typed {
			typed[index] = normalizeJSON(child)
		}
		return typed
	}
	return value
}

// checkValue contrasta el valor contra el tipo del schema y sus rangos.
func checkValue(option Option, value any) error {
	kind := strings.ToLower(option.Type)
	switch kind {
	case "bool":
		if _, ok := value.(bool); !ok {
			return Conflictf("%s espera bool, llegó %s", option.Path, inferType(value))
		}
	case "int":
		number, ok := asFloat(value)
		if !ok || number != float64(int64(number)) {
			return Conflictf("%s espera int, llegó %s", option.Path, inferType(value))
		}
		if err := checkRange(option, number); err != nil {
			return err
		}
	case "float", "number":
		number, ok := asFloat(value)
		if !ok {
			return Conflictf("%s espera número, llegó %s", option.Path, inferType(value))
		}
		if err := checkRange(option, number); err != nil {
			return err
		}
	case "string":
		if _, ok := value.(string); !ok {
			return Conflictf("%s espera string, llegó %s", option.Path, inferType(value))
		}
	case "enum":
		text, ok := value.(string)
		if !ok {
			return Conflictf("%s espera string, llegó %s", option.Path, inferType(value))
		}
		if err := checkEnumValue(option, text); err != nil {
			return err
		}
	case "enum_or_array":
		switch typed := value.(type) {
		case string:
			return checkEnumValue(option, typed)
		case []any:
			for index, item := range typed {
				text, ok := item.(string)
				if !ok {
					return Conflictf("%s[%d] espera string, llegó %s", option.Path, index, inferType(item))
				}
				if err := checkEnumValue(option, text); err != nil {
					return err
				}
			}
			return nil
		default:
			return Conflictf("%s espera string o array, llegó %s", option.Path, inferType(value))
		}
	case "string_or_table":
		if _, ok := value.(string); ok {
			return nil
		}
		if _, ok := value.(map[string]any); ok {
			return nil
		}
		return Conflictf("%s espera string o tabla, llegó %s", option.Path, inferType(value))
	case "float_or_table":
		if _, ok := asFloat(value); ok {
			return nil
		}
		if _, ok := value.(map[string]any); ok {
			return nil
		}
		return Conflictf("%s espera número o tabla, llegó %s", option.Path, inferType(value))
	case "int_array":
		return checkArray(option, value, func(item any) bool {
			number, ok := asFloat(item)
			return ok && number == float64(int64(number))
		})
	case "float_array":
		// El rango del schema aplica a cada elemento: `layout.extent_presets`
		// no acepta un 0.01 (min 0.1).
		if err := checkArray(option, value, func(item any) bool {
			_, ok := asFloat(item)
			return ok
		}); err != nil {
			return err
		}
		if len(option.Values) == 0 && option.Min == nil && option.Max == nil {
			return nil
		}
		items, _ := value.([]any)
		for index, item := range items {
			number, _ := asFloat(item)
			if option.Min != nil && number < *option.Min {
				return Conflictf("%s[%d]=%v está debajo del mínimo %v", option.Path, index, number, *option.Min)
			}
			if option.Max != nil && number > *option.Max {
				return Conflictf("%s[%d]=%v supera el máximo %v", option.Path, index, number, *option.Max)
			}
		}
		return nil
	case "string_array":
		// Un array de strings con `values` en el schema es una lista con
		// valores permitidos: `appearance.title_bar.buttons` sólo acepta
		// minimize/maximize/close. Sin esta comprobación el backend acepta
		// cualquier string y el compositor lo rechaza tarde (H-03/H-04).
		if err := checkArray(option, value, func(item any) bool {
			_, ok := item.(string)
			return ok
		}); err != nil {
			return err
		}
		if len(option.Values) == 0 {
			return nil
		}
		items, _ := value.([]any)
		for index, item := range items {
			text, _ := item.(string)
			if err := checkEnumValue(option, text); err != nil {
				return Conflictf("%s[%d]: %q no es un valor de %s (opciones: %s)",
					option.Path, index, text, option.Path, strings.Join(option.Values, ", "))
			}
		}
		return nil
	case "int_or_string_array":
		return checkArray(option, value, func(item any) bool {
			if _, ok := item.(string); ok {
				return true
			}
			number, ok := asFloat(item)
			return ok && number == float64(int64(number))
		})
	case "map", "table":
		if _, ok := value.(map[string]any); !ok {
			return Conflictf("%s espera tabla, llegó %s", option.Path, inferType(value))
		}
	case "array", "list", "array_of_tables":
		if _, ok := value.([]any); !ok {
			return Conflictf("%s espera array, llegó %s", option.Path, inferType(value))
		}
	}
	return nil
}

// checkEnumValue valida que el valor esté en la lista `values` del schema:
// sin esto el backend acepta cualquier string y el rechazo llega tarde y
// genérico (H-03).
func checkEnumValue(option Option, value string) error {
	if len(option.Values) == 0 {
		return nil
	}
	for _, allowed := range option.Values {
		if allowed == value {
			return nil
		}
	}
	return Conflictf("%q no es un valor de %s (opciones: %s)", value, option.Path, strings.Join(option.Values, ", "))
}

// checkArray valida un array elemento por elemento con el predicado del tipo.
func checkArray(option Option, value any, accept func(any) bool) error {
	items, ok := value.([]any)
	if !ok {
		return Conflictf("%s espera array, llegó %s", option.Path, inferType(value))
	}
	for index, item := range items {
		if !accept(item) {
			return Conflictf("%s[%d] = %v no es del tipo %s", option.Path, index, item, option.Type)
		}
	}
	return nil
}

func asFloat(value any) (float64, bool) {
	switch typed := value.(type) {
	case int:
		return float64(typed), true
	case int64:
		return float64(typed), true
	case float64:
		return typed, true
	}
	return 0, false
}

func checkRange(option Option, number float64) error {
	if option.Min != nil && number < *option.Min {
		return Conflictf("%s=%v está debajo del mínimo %v", option.Path, number, *option.Min)
	}
	if option.Max != nil && number > *option.Max {
		return Conflictf("%s=%v supera el máximo %v", option.Path, number, *option.Max)
	}
	return nil
}

// ValidateResult es la salida de `umbriel validate`.
type ValidateResult struct {
	OK          bool  `json:"ok"`
	Diagnostics []any `json:"diagnostics"`
}

// UmbrielValidate corre la validación real del compositor y normaliza los
// diagnósticos. Los slices van vacíos, nunca null.
func (b *Backend) UmbrielValidate() (ValidateResult, error) {
	stdout, stderr, err := b.runValidate()
	diagnostics := parseDiagnostics(stdout, stderr)
	// El compositor puede responder `valid: false` con exit 0: el backend no
	// puede dar por buena una config que Umbriel rechaza (H-03).
	if err == nil && validateReportsInvalid(stdout) {
		err = fmt.Errorf("config inválida")
	}
	if err != nil {
		message := strings.TrimSpace(stderr)
		if message == "" {
			// Sin stderr, el detalle está en los diagnostics: el error tiene
			// que decir qué está mal, no "config inválida" a secas (H-03).
			message = "config inválida"
			if detail := diagnosticsSummary(diagnostics); detail != "" {
				message += ": " + detail
			}
		}
		return ValidateResult{OK: false, Diagnostics: diagnostics}, Conflictf("%s", firstLine(message))
	}
	return ValidateResult{OK: true, Diagnostics: diagnostics}, nil
}

// runValidate corre `umbriel config validate --json` sobre el config.toml que
// administra el backend. Con `-c` se valida el archivo exacto que se acaba
// de escribir: sin eso, con UMBRIEL_DIR apuntado a otro lado se validaría el
// config de otro lado y el rollback de H-02 no se dispararía nunca.
func (b *Backend) runValidate() (string, string, error) {
	stdout, stderr, err := runBinary(b.UmbrielBin, 5*time.Second, "config", "validate", "-c", b.validateConfigPath(), "--json")
	if err != nil && validateFlagUnsupported(stderr) {
		// Umbriel que no conoce `-c`: se valida el config por defecto.
		return runBinary(b.UmbrielBin, 5*time.Second, "config", "validate", "--json")
	}
	return stdout, stderr, err
}

// validateConfigPath es el config.toml de Umbriel que administra el backend.
func (b *Backend) validateConfigPath() string {
	return filepath.Join(b.Paths.UmbrielDir, "config.toml")
}

// validateFlagUnsupported dice si el binario no entiende el flag `-c`: en
// ese caso se reintenta sin él en vez de dar la validación por rota.
func validateFlagUnsupported(stderr string) bool {
	lowered := strings.ToLower(stderr)
	return strings.Contains(lowered, "unknown option") ||
		strings.Contains(lowered, "unknown flag") ||
		strings.Contains(lowered, "unexpected argument")
}

// validateReportsInvalid lee el `valid` del JSON de validación. Ausente no
// significa inválida: sólo un `false` explícito invalida la config.
func validateReportsInvalid(stdout string) bool {
	trimmed := strings.TrimSpace(stdout)
	if trimmed == "" {
		return false
	}
	var wrapper struct {
		Valid *bool `json:"valid"`
	}
	if json.Unmarshal([]byte(trimmed), &wrapper) != nil || wrapper.Valid == nil {
		return false
	}
	return !*wrapper.Valid
}

func parseDiagnostics(stdout, stderr string) []any {
	diagnostics := []any{}
	trimmed := strings.TrimSpace(stdout)
	if trimmed != "" {
		var wrapper struct {
			Diagnostics []any `json:"diagnostics"`
		}
		if json.Unmarshal([]byte(trimmed), &wrapper) == nil && wrapper.Diagnostics != nil {
			return wrapper.Diagnostics
		}
		var list []any
		if json.Unmarshal([]byte(trimmed), &list) == nil {
			return list
		}
	}
	for _, line := range strings.Split(strings.TrimSpace(stderr), "\n") {
		if line = strings.TrimSpace(line); line != "" {
			diagnostics = append(diagnostics, line)
		}
	}
	return diagnostics
}

// InitResult es la salida de `umbriel init`.
type InitResult struct {
	OK             bool     `json:"ok"`
	Created        []string `json:"created"`
	IncludeAdded   []string `json:"include_added"`
	IncludeSkipped []string `json:"include_skipped"`
}

// UmbrielInit crea los archivos por dominio y los suma a
// `[include.optional].files` sin duplicar ni reordenar lo existente.
func (b *Backend) UmbrielInit() (InitResult, error) {
	if err := os.MkdirAll(b.Paths.DomainDir(), 0o755); err != nil {
		return InitResult{}, Usagef("creando %s: %v", b.Paths.DomainDir(), err)
	}
	result := InitResult{
		OK:             true,
		Created:        []string{},
		IncludeAdded:   []string{},
		IncludeSkipped: []string{},
	}
	wanted := make([]string, 0, len(domainFiles))
	for _, name := range domainFiles {
		relative := "b3l0w/" + name
		wanted = append(wanted, relative)
		path := filepath.Join(b.Paths.DomainDir(), name)
		if fileExists(path) {
			continue
		}
		header := fmt.Sprintf("# b3l0w settings — %s\n# generado por `b3l0w settings umbriel init`\n", name)
		if err := writeAtomic(path, []byte(header)); err != nil {
			return InitResult{}, Usagef("creando %s: %v", relative, err)
		}
		result.Created = append(result.Created, relative)
	}

	rootPath := filepath.Join(b.Paths.UmbrielDir, "config.toml")
	content, existed, err := readFileOrEmpty(rootPath)
	if err != nil {
		return InitResult{}, Usagef("leyendo config.toml: %v", err)
	}
	if !existed {
		content = "[include]\nfiles = []\n\n[include.optional]\nfiles = []\n"
	}
	updated, added, skipped := addIncludeFiles(content, wanted)
	result.IncludeAdded = added
	result.IncludeSkipped = skipped
	if updated != content {
		if existed {
			if _, err := b.BackupFiles(rootPath); err != nil {
				return InitResult{}, err
			}
		}
		if err := writeAtomic(rootPath, []byte(updated)); err != nil {
			return InitResult{}, Usagef("escribiendo includes: %v", err)
		}
	}
	return result, nil
}

// ensureInclude deja el archivo de dominio incluido y con la última posición
// entre los includes: en Umbriel el último include gana, así que si el
// archivo del plugin queda antes que noctalia.toml lo que escribe el panel no
// se ve (H-01). Los archivos del plugin (b3l0w/*) quedan agrupados al final
// de la lista, y el que se está escribiendo en la última posición.
func (b *Backend) ensureInclude(relative string) (bool, error) {
	rootPath := filepath.Join(b.Paths.UmbrielDir, "config.toml")
	content, existed, err := readFileOrEmpty(rootPath)
	if err != nil {
		return false, Usagef("leyendo config.toml: %v", err)
	}
	if !existed {
		content = "[include]\nfiles = []\n\n[include.optional]\nfiles = []\n"
	}
	doc, err := parseTOML(content)
	if err != nil {
		return false, Conflictf("config.toml de Umbriel no es TOML válido: %v", err)
	}
	required := includeList(doc, "include.files")
	optional := includeList(doc, "include.optional.files")
	// Los archivos del plugin viven en la lista opcional: es la que se
	// aplica al final y así la escritura del panel gana (H-01).
	pluginFiles := pluginIncludes(optional)
	pluginFiles = append(pluginFiles, pluginIncludes(required)...)
	if !containsName(pluginFiles, relative) {
		pluginFiles = append(pluginFiles, relative)
	}
	newRequired := removePluginIncludes(required)
	newOptional := groupIncludes(removePluginIncludes(optional), pluginFiles, relative)
	updated := content
	if !sameIncludes(newRequired, required) {
		updated, _ = setIncludeFiles(updated, "include", newRequired)
	}
	if !sameIncludes(newOptional, optional) {
		updated, _ = setIncludeFiles(updated, "include.optional", newOptional)
	}
	if updated == content {
		return false, nil
	}
	if existed {
		if _, err := b.BackupFiles(rootPath); err != nil {
			return false, err
		}
	}
	if err := writeAtomic(rootPath, []byte(updated)); err != nil {
		return false, Usagef("escribiendo includes: %v", err)
	}
	return true, nil
}

// isPluginInclude dice si el include es un archivo de dominio del plugin.
func isPluginInclude(name string) bool {
	return strings.HasPrefix(filepath.ToSlash(name), "b3l0w/")
}

// pluginIncludes devuelve los archivos de dominio del plugin de una lista,
// en el orden en que aparecen.
func pluginIncludes(names []string) []string {
	found := []string{}
	for _, name := range names {
		if isPluginInclude(name) {
			found = append(found, name)
		}
	}
	return found
}

// removePluginIncludes saca de la lista los archivos de dominio del plugin.
func removePluginIncludes(names []string) []string {
	filtered := []string{}
	for _, name := range names {
		if isPluginInclude(name) {
			continue
		}
		filtered = append(filtered, name)
	}
	return filtered
}

// groupIncludes arma la lista de includes: los que no son del plugin primero,
// en su orden original, y después los del plugin, con `last` en la última
// posición. En Umbriel el último include gana, así que el archivo del plugin
// tiene que ir después de noctalia.toml (H-01).
func groupIncludes(others, plugin []string, last string) []string {
	ordered := make([]string, 0, len(others)+len(plugin))
	ordered = append(ordered, others...)
	group := make([]string, 0, len(plugin)+1)
	for _, name := range plugin {
		if name == last {
			continue
		}
		group = append(group, name)
	}
	if last != "" {
		group = append(group, last)
	}
	return append(ordered, group...)
}

// containsName dice si la lista tiene el nombre.
func containsName(names []string, name string) bool {
	for _, item := range names {
		if item == name {
			return true
		}
	}
	return false
}

// sameIncludes compara dos listas de includes.
func sameIncludes(a, b []string) bool {
	if len(a) != len(b) {
		return false
	}
	for index := range a {
		if a[index] != b[index] {
			return false
		}
	}
	return true
}

// addIncludeFiles agrega nombres al array `files` de [include.optional]. Los
// archivos del plugin quedan agrupados al final de la lista: el último
// include gana (H-01).
func addIncludeFiles(content string, want []string) (string, []string, []string) {
	added := []string{}
	skipped := []string{}
	lines := strings.Split(content, "\n")
	_, _, _, existing, _ := scanIncludeFiles(lines, "include.optional")
	merged := make([]string, 0, len(existing)+len(want))
	seen := map[string]bool{}
	for _, name := range existing {
		seen[name] = true
		merged = append(merged, name)
	}
	for _, name := range want {
		if seen[name] {
			skipped = append(skipped, name)
			continue
		}
		seen[name] = true
		merged = append(merged, name)
		added = append(added, name)
	}
	ordered := groupIncludes(removePluginIncludes(merged), pluginIncludes(merged), "")
	if len(added) == 0 && sameIncludes(ordered, existing) {
		return content, added, skipped
	}
	updated, _ := setIncludeFiles(content, "include.optional", ordered)
	return updated, added, skipped
}

// setIncludeFiles reescribe el array `files` de una sección de include con la
// lista dada. Si la sección no existe la agrega al final; si no tiene la
// clave `files`, la inserta. El resto del archivo (comentarios, orden, claves
// desconocidas) queda intacto.
func setIncludeFiles(content, section string, names []string) (string, bool) {
	lines := strings.Split(content, "\n")
	sectionStart, sectionEnd, filesIndex, _, consumed := scanIncludeFiles(lines, section)
	if sectionStart < 0 {
		trimmed := strings.TrimRight(content, "\n")
		if trimmed != "" {
			trimmed += "\n\n"
		}
		return trimmed + "[" + section + "]\nfiles = [" + quoteList(names) + "]\n", true
	}
	if filesIndex < 0 {
		insertAt := sectionStart + 1
		for index := sectionEnd - 1; index > sectionStart; index-- {
			if strings.TrimSpace(lines[index]) != "" {
				insertAt = index + 1
				break
			}
		}
		lines = insertLine(lines, insertAt, "files = ["+quoteList(names)+"]")
		return strings.Join(lines, "\n"), true
	}
	out := make([]string, 0, len(lines))
	out = append(out, lines[:filesIndex]...)
	out = append(out, "files = ["+quoteList(names)+"]")
	out = append(out, lines[filesIndex+consumed:]...)
	return strings.Join(out, "\n"), true
}

// scanIncludeFiles localiza la sección de include y su clave `files` dentro
// del contenido. Devuelve el índice de la primera línea de la sección, el de
// la línea siguiente (fin de la sección), el índice de la línea con `files`
// (-1 si no está), los nombres actuales del array y cuántas líneas ocupa ese
// array.
func scanIncludeFiles(lines []string, section string) (sectionStart, sectionEnd, filesIndex int, names []string, consumed int) {
	sectionStart = -1
	for index, line := range lines {
		if header, ok := normalizeHeader(line); ok && header == section {
			sectionStart = index
			break
		}
	}
	if sectionStart < 0 {
		return -1, -1, -1, nil, 0
	}
	sectionEnd = len(lines)
	for index := sectionStart + 1; index < len(lines); index++ {
		if _, ok := normalizeHeader(lines[index]); ok {
			sectionEnd = index
			break
		}
	}
	for index := sectionStart + 1; index < sectionEnd; index++ {
		keySegments, ok := lineKeySegments(lines[index])
		if ok && len(keySegments) == 1 && keySegments[0] == "files" {
			filesIndex = index
			break
		}
	}
	if filesIndex < 0 {
		return sectionStart, sectionEnd, filesIndex, nil, 0
	}
	joined := strings.Join(lines[filesIndex:sectionEnd], "\n")
	open := strings.Index(joined, "[")
	if open < 0 {
		return sectionStart, sectionEnd, filesIndex, nil, 1
	}
	depth := 0
	closeIndex := -1
	for index := open; index < len(joined); index++ {
		switch joined[index] {
		case '[':
			depth++
		case ']':
			depth--
			if depth == 0 {
				closeIndex = index
			}
		}
		if closeIndex >= 0 {
			break
		}
	}
	if closeIndex < 0 {
		return sectionStart, sectionEnd, filesIndex, nil, 1
	}
	return sectionStart, sectionEnd, filesIndex, parseQuotedList(joined[open+1 : closeIndex]), strings.Count(joined[:closeIndex], "\n") + 1
}

func quoteList(values []string) string {
	quoted := make([]string, 0, len(values))
	for _, value := range values {
		quoted = append(quoted, strconv.Quote(value))
	}
	return strings.Join(quoted, ", ")
}

// parseQuotedList separa una lista TOML de strings sin romper valores con
// comas adentro.
func parseQuotedList(inner string) []string {
	values := []string{}
	var current strings.Builder
	var quote byte
	for index := 0; index < len(inner); index++ {
		char := inner[index]
		switch {
		case quote == 0 && (char == '"' || char == '\''):
			quote = char
		case quote != 0 && char == quote:
			quote = 0
		case quote == 0 && char == ',':
			if value := strings.TrimSpace(current.String()); value != "" {
				values = append(values, value)
			}
			current.Reset()
		default:
			current.WriteByte(char)
		}
	}
	if value := strings.TrimSpace(current.String()); value != "" {
		values = append(values, value)
	}
	return values
}
