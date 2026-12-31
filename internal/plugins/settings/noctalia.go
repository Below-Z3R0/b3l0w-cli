package settings

import (
	"encoding/json"
	"regexp"
	"strings"
	"time"

	toml "github.com/pelletier/go-toml/v2"
)

// NoctaliaValue es la salida de `noctalia get`.
type NoctaliaValue struct {
	Key   string `json:"key"`
	Value any    `json:"value"`
}

// NoctaliaSetResult es la salida de `noctalia set`. `persisted` dice si el
// valor quedó escrito en el settings.toml del state (la persistencia la
// garantiza el backend, no el IPC) y `reloaded` si Noctalia tomó el cambio en
// vivo. `warning` explica el aviso cuando el IPC falla pero el archivo quedó
// escrito (H-06).
type NoctaliaSetResult struct {
	OK        bool   `json:"ok"`
	Key       string `json:"key"`
	Value     any    `json:"value"`
	File      string `json:"file,omitempty"`
	Backup    string `json:"backup,omitempty"`
	Persisted bool   `json:"persisted"`
	Reloaded  bool   `json:"reloaded"`
	Warning   string `json:"warning,omitempty"`
}

// NoctaliaGet lee por IPC. La respuesta del binario es texto: se intenta JSON
// (bool/número/objeto) y si no, queda como string tal cual.
func (b *Backend) NoctaliaGet(key string) (NoctaliaValue, error) {
	if key == "" {
		return NoctaliaValue{}, Usagef("falta la clave")
	}
	stdout, stderr, err := runBinary(b.NoctaliaBin, 5*time.Second, "msg", "config-get", key)
	if err != nil {
		message := strings.TrimSpace(stderr)
		if message == "" {
			message = err.Error()
		}
		return NoctaliaValue{}, Usagef("noctalia config-get %s: %s", key, firstLine(message))
	}
	raw := strings.TrimSpace(stdout)
	var value any = raw
	if raw != "" && json.Unmarshal([]byte(raw), &value) != nil {
		// Noctalia imprime strings TOML con comillas simples ('light'): no
		// es JSON válido y el panel recibía el valor con comillas.
		if unquoted, ok := unquoteSingle(raw); ok {
			value = unquoted
		} else {
			value = raw
		}
	}
	return NoctaliaValue{Key: key, Value: value}, nil
}

// unquoteSingle saca una capa de comillas simples y desescapa \\ y \'.
func unquoteSingle(raw string) (string, bool) {
	if len(raw) < 2 || raw[0] != '\'' || raw[len(raw)-1] != '\'' {
		return "", false
	}
	inner := raw[1 : len(raw)-1]
	var out strings.Builder
	for index := 0; index < len(inner); index++ {
		if inner[index] == '\\' && index+1 < len(inner) {
			index++
			out.WriteByte(inner[index])
			continue
		}
		out.WriteByte(inner[index])
	}
	return out.String(), true
}

// NoctaliaSet escribe el valor en el settings.toml del state (atómico, con
// backup) y además lo manda por IPC con los argumentos separados. Un string va
// tal cual (sin comillas); el resto va como JSON compacto.
//
// La persistencia la garantiza el backend, no el IPC: `noctalia msg
// config-set` sólo garantiza el runtime. Si el IPC falla pero el archivo
// quedó escrito, el comando sale con ok:true, `reloaded:false` y un aviso:
// el ajuste persiste y se aplica en el próximo arranque (H-06). Si la
// escritura del archivo falla, no se toca el IPC y el comando sale con error.
func (b *Backend) NoctaliaSet(key, rawJSON string) (NoctaliaSetResult, error) {
	if key == "" {
		return NoctaliaSetResult{}, Usagef("falta la clave")
	}
	value, err := decodeJSONValue(rawJSON)
	if err != nil {
		return NoctaliaSetResult{}, Usagef("valor JSON inválido para %s: %v", key, err)
	}
	backupID, err := b.persistNoctaliaValue(key, value)
	if err != nil {
		return NoctaliaSetResult{}, err
	}
	result := NoctaliaSetResult{
		OK:        true,
		Key:       key,
		Value:     value,
		File:      b.Paths.NoctaliaState,
		Backup:    backupID,
		Persisted: true,
	}
	argument := strings.TrimSpace(rawJSON)
	if text, ok := value.(string); ok {
		argument = text
	} else if canonical, err := json.Marshal(value); err == nil {
		argument = string(canonical)
	}
	if _, stderr, err := runBinary(b.NoctaliaBin, 5*time.Second, "msg", "config-set", key, argument); err != nil {
		result.Warning = "el valor quedó escrito en settings.toml pero Noctalia no lo aplicó en vivo: " + firstLine(errorMessage(stderr, err))
		return result, nil
	}
	if _, stderr, err := runBinary(b.NoctaliaBin, 5*time.Second, "msg", "config-reload"); err != nil {
		result.Warning = "el valor quedó escrito en settings.toml pero Noctalia no recargó la config: " + firstLine(errorMessage(stderr, err))
		return result, nil
	}
	result.Reloaded = true
	return result, nil
}

// persistNoctaliaValue escribe la clave en el settings.toml del state,
// preservando el resto del archivo (comentarios, orden y claves ajenas). Es el
// mismo patrón que PresetApply: backup antes de escribir y escritura atómica
// (H-06).
func (b *Backend) persistNoctaliaValue(key string, value any) (string, error) {
	content, existed, err := readFileOrEmpty(b.Paths.NoctaliaState)
	if err != nil {
		return "", Usagef("leyendo settings.toml: %v", err)
	}
	patched, err := patchTOMLValue(content, key, value)
	if err != nil {
		return "", err
	}
	if _, err := parseTOML(patched); err != nil {
		return "", Conflictf("el valor de %s no se puede escribir en settings.toml: %v", key, err)
	}
	backupID := ""
	if existed {
		backupID, err = b.BackupFiles(b.Paths.NoctaliaState)
		if err != nil {
			return "", err
		}
	}
	if err := writeAtomic(b.Paths.NoctaliaState, []byte(patched)); err != nil {
		return "", Usagef("escribiendo settings.toml: %v", err)
	}
	return backupID, nil
}

// errorMessage saca el motivo de un error de proceso: el stderr del binario
// si lo hay, si no el error de exec.
func errorMessage(stderr string, err error) string {
	message := strings.TrimSpace(stderr)
	if message == "" && err != nil {
		message = err.Error()
	}
	return message
}

// NoctaliaExport devuelve el TOML exportado por Noctalia. Con sanitized aplica
// la misma limpieza que `preset save`.
func (b *Backend) NoctaliaExport(sanitized bool) (string, error) {
	stdout, stderr, err := runBinary(b.NoctaliaBin, 5*time.Second, "config", "export")
	if err != nil {
		message := strings.TrimSpace(stderr)
		if message == "" {
			message = err.Error()
		}
		return "", Usagef("noctalia config export: %s", firstLine(message))
	}
	if !sanitized {
		return stdout, nil
	}
	doc, err := parseTOML(stdout)
	if err != nil {
		return "", Conflictf("el export de Noctalia no es TOML válido: %v", err)
	}
	raw, err := toml.Marshal(sanitizeDoc(doc))
	if err != nil {
		return "", Usagef("serializando export saneado: %v", err)
	}
	return string(raw), nil
}

// NoctaliaExportDoc devuelve el export ya parseado como documento (y saneado
// si se pide). Es lo que consume `export --json`.
func (b *Backend) NoctaliaExportDoc(sanitized bool) (map[string]any, error) {
	stdout, stderr, err := runBinary(b.NoctaliaBin, 5*time.Second, "config", "export")
	if err != nil {
		message := strings.TrimSpace(stderr)
		if message == "" {
			message = err.Error()
		}
		return nil, Usagef("noctalia config export: %s", firstLine(message))
	}
	doc, err := parseTOML(stdout)
	if err != nil {
		return nil, Conflictf("el export de Noctalia no es TOML válido: %v", err)
	}
	if sanitized {
		return sanitizeDoc(doc), nil
	}
	return doc, nil
}

var (
	// Segmentos explícitos con límites ^, _, -, .: `keybinds` y
	// `keyboard_layout` no son secretos, `client_secret` y `api_key` sí.
	secretKeyRe = regexp.MustCompile(`(?i)(^|[_.-])(secret|token|password|api_key|access_key|private_key|client_secret)($|[_.-])`)
	homePathRe  = regexp.MustCompile(`/home/[A-Za-z0-9._-]+`)
)

// sanitizeDoc quita de un documento Noctalia todo lo que es de la máquina o
// del usuario: [wallpaper], [calendar.account.*], [plugin_settings.*], claves
// con secret|token|key|password y valores con rutas /home/....
func sanitizeDoc(doc map[string]any) map[string]any {
	clean := make(map[string]any, len(doc))
	for key, value := range doc {
		switch {
		case key == "wallpaper", key == "plugin_settings":
			continue
		case secretKeyRe.MatchString(key):
			continue
		case key == "calendar":
			table, ok := value.(map[string]any)
			if !ok {
				continue
			}
			calendar := map[string]any{}
			for childKey, child := range table {
				if childKey == "account" || secretKeyRe.MatchString(childKey) {
					continue
				}
				if childClean, ok := sanitizeValue(child); ok {
					calendar[childKey] = childClean
				}
			}
			if len(calendar) > 0 {
				clean[key] = calendar
			}
		default:
			if childClean, ok := sanitizeValue(value); ok {
				clean[key] = childClean
			}
		}
	}
	return clean
}

func sanitizeValue(value any) (any, bool) {
	switch typed := value.(type) {
	case map[string]any:
		table := make(map[string]any, len(typed))
		for key, child := range typed {
			if secretKeyRe.MatchString(key) || key == "wallpaper" || key == "plugin_settings" {
				continue
			}
			if childClean, ok := sanitizeValue(child); ok {
				table[key] = childClean
			}
		}
		if len(table) == 0 {
			// Una tabla que sólo tenía secretos o rutas de la máquina no
			// aporta nada al preset.
			return nil, false
		}
		return table, true
	case []map[string]any:
		items := make([]any, 0, len(typed))
		for _, item := range typed {
			if itemClean, ok := sanitizeValue(item); ok {
				items = append(items, itemClean)
			}
		}
		return items, true
	case []any:
		items := make([]any, 0, len(typed))
		for _, item := range typed {
			if itemClean, ok := sanitizeValue(item); ok {
				items = append(items, itemClean)
			}
		}
		return items, true
	case []string:
		items := make([]any, 0, len(typed))
		for _, item := range typed {
			if !homePathRe.MatchString(item) {
				items = append(items, item)
			}
		}
		return items, true
	case string:
		if homePathRe.MatchString(typed) {
			return nil, false
		}
		return typed, true
	default:
		return value, true
	}
}
