package settings

import (
	"encoding/json"
	"fmt"
	"os"
	"path/filepath"
	"regexp"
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
		{"global_shortcuts.", "keybinds.toml"},
		{"input.", "input.toml"},
		{"layout.", "windows.toml"},
		{"workspace", "windows.toml"},
		{"scratchpad", "windows.toml"},
		{"overview.", "windows.toml"},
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
// controles simples. Tablas, arrays, mapas y los uniones de tipo son B3.
var snapshotScalarTypes = map[string]bool{
	"bool": true, "enum": true, "int": true, "float": true,
	"string": true, "color": true, "int_or_string": true,
}

// snapshotScalar dice si una opción del schema es un escalar concreto. Los
// patterns con `<name>` no son claves: se saltean enteros.
func snapshotScalar(option Option) bool {
	if strings.ContainsAny(option.Path, "<>") {
		return false
	}
	return snapshotScalarTypes[strings.ToLower(option.Type)]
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
// `umbriel config validate` acepta el resultado. Si no, restaura el backup:
// nunca se deja la config rota.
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
	// El archivo de dominio tiene que estar incluido: si no, validate pasa
	// igual y el valor no tiene efecto.
	if _, err := b.ensureInclude(relative); err != nil {
		return SetResult{}, err
	}
	content, existed, err := readFileOrEmpty(path)
	if err != nil {
		return SetResult{}, Usagef("leyendo %s: %v", relative, err)
	}
	patched, err := patchTOMLValue(content, key, value)
	if err != nil {
		return SetResult{}, err
	}
	var backupID string
	if existed {
		backupID, err = b.BackupFiles(path)
		if err != nil {
			return SetResult{}, err
		}
	}
	if err := writeAtomic(path, []byte(patched)); err != nil {
		return SetResult{}, Usagef("escribiendo %s: %v", relative, err)
	}
	if _, err := b.UmbrielValidate(); err != nil {
		if restoreErr := b.restoreBackup(path, backupID, existed); restoreErr != nil {
			return SetResult{}, Usagef("config inválida y no se pudo restaurar: %v", restoreErr)
		}
		return SetResult{}, Conflictf("config inválida después de escribir %s: %v", relative, err)
	}
	reloaded := false
	if _, _, err := runBinary(b.UmbrielBin, 5*time.Second, "msg", "config-reload"); err == nil {
		reloaded = true
	}
	return SetResult{OK: true, Key: key, File: path, Backup: backupID, Reloaded: reloaded}, nil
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
	case "string", "enum":
		if _, ok := value.(string); !ok {
			return Conflictf("%s espera string, llegó %s", option.Path, inferType(value))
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
		return checkArray(option, value, func(item any) bool {
			_, ok := asFloat(item)
			return ok
		})
	case "string_array":
		return checkArray(option, value, func(item any) bool {
			_, ok := item.(string)
			return ok
		})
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
	stdout, stderr, err := runBinary(b.UmbrielBin, 5*time.Second, "config", "validate", "--json")
	diagnostics := parseDiagnostics(stdout, stderr)
	if err != nil {
		message := strings.TrimSpace(stderr)
		if message == "" {
			message = "config inválida"
		}
		return ValidateResult{OK: false, Diagnostics: diagnostics}, Conflictf("%s", firstLine(message))
	}
	return ValidateResult{OK: true, Diagnostics: diagnostics}, nil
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

// ensureInclude agrega `relative` a [include.optional].files si no está en
// ningún include, con backup de config.toml cuando existía. Es idempotente:
// el segundo set no toca nada.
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
	for _, field := range []string{"include.files", "include.optional.files"} {
		for _, name := range includeList(doc, field) {
			if name == relative {
				return false, nil
			}
		}
	}
	updated, added, _ := addIncludeFiles(content, []string{relative})
	if len(added) == 0 {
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

// addIncludeFiles agrega nombres al array `files` de [include.optional].
func addIncludeFiles(content string, want []string) (string, []string, []string) {
	added := []string{}
	skipped := []string{}
	lines := strings.Split(content, "\n")
	sectionStart := -1
	for index, line := range lines {
		if header, ok := normalizeHeader(line); ok && header == "include.optional" {
			sectionStart = index
			break
		}
	}
	if sectionStart < 0 {
		trimmed := strings.TrimRight(content, "\n")
		if trimmed != "" {
			trimmed += "\n\n"
		}
		return trimmed + "[include.optional]\nfiles = [" + quoteList(want) + "]\n", want, skipped
	}
	sectionEnd := len(lines)
	for index := sectionStart + 1; index < len(lines); index++ {
		if _, ok := normalizeHeader(lines[index]); ok {
			sectionEnd = index
			break
		}
	}
	start := -1
	for index := sectionStart + 1; index < sectionEnd; index++ {
		if keySegments, ok := lineKeySegments(lines[index]); ok && len(keySegments) == 1 && keySegments[0] == "files" {
			start = index
			break
		}
	}
	if start < 0 {
		insertAt := sectionStart + 1
		for index := sectionEnd - 1; index > sectionStart; index-- {
			if strings.TrimSpace(lines[index]) != "" {
				insertAt = index + 1
				break
			}
		}
		lines = insertLine(lines, insertAt, "files = ["+quoteList(want)+"]")
		return strings.Join(lines, "\n"), want, skipped
	}
	joined := strings.Join(lines[start:sectionEnd], "\n")
	open := strings.Index(joined, "[")
	if open < 0 {
		lines[start] = "files = [" + quoteList(want) + "]"
		return strings.Join(lines, "\n"), want, skipped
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
		lines[start] = "files = [" + quoteList(want) + "]"
		return strings.Join(lines, "\n"), want, skipped
	}
	existing := parseQuotedList(joined[open+1 : closeIndex])
	consumed := strings.Count(joined[:closeIndex], "\n") + 1
	seen := map[string]bool{}
	merged := make([]string, 0, len(existing)+len(want))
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
	if len(added) == 0 {
		return content, added, skipped
	}
	out := make([]string, 0, len(lines)+1)
	out = append(out, lines[:start]...)
	out = append(out, "files = ["+quoteList(merged)+"]")
	out = append(out, lines[start+consumed:]...)
	return strings.Join(out, "\n"), added, skipped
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
