package settings

import (
	"bytes"
	"encoding/json"
	"regexp"
	"strings"
	"time"
)

// La tienda y las actualizaciones del backend de settings: leen el catálogo
// del CLI por su contrato --json y mutan solo a través de `b3l0w install` /
// `b3l0w uninstall` con argv separado. Nunca se llama a pacman, docker ni
// sudo, y no hay shell de por medio.

const (
	catalogTimeout = 2 * time.Minute
	actionTimeout  = 10 * time.Minute
)

// catalogArgs traduce el nombre del catálogo al subcomando del CLI. El shape
// devuelto es el mismo que el del `--json` correspondiente de b3l0w.
var catalogArgs = map[string][]string{
	"apps":     {"list"},
	"plugins":  {"plugins", "list"},
	"services": {"services", "list"},
	"system":   {"system"},
}

// Catalog devuelve el JSON del catálogo pedido (apps, plugins, services o
// system) tal cual lo emite `b3l0w ... --json`.
func (b *Backend) Catalog(kind string) (json.RawMessage, error) {
	args, ok := catalogArgs[kind]
	if !ok {
		return nil, Usagef("catálogo desconocido: %q (usá apps, plugins, services o system)", kind)
	}
	return b.runCLIJSON(catalogTimeout, args...)
}

// UpdateCheck envuelve `b3l0w update --check --json`.
func (b *Backend) UpdateCheck() (json.RawMessage, error) {
	return b.runCLIJSON(catalogTimeout, "update", "--check")
}

// UpdateStatus envuelve `b3l0w status --json`.
func (b *Backend) UpdateStatus() (json.RawMessage, error) {
	return b.runCLIJSON(catalogTimeout, "status")
}

// UpdateDoctor envuelve `b3l0w doctor --json`.
func (b *Backend) UpdateDoctor() (json.RawMessage, error) {
	return b.runCLIJSON(catalogTimeout, "doctor")
}

// UpdateChannel lee el canal actual o, si name no está vacío, lo cambia con
// `b3l0w channel <name> --json`. Solo acepta stable o edge.
func (b *Backend) UpdateChannel(name string) (json.RawMessage, error) {
	if name == "" {
		return b.runCLIJSON(catalogTimeout, "channel")
	}
	if name != "stable" && name != "edge" {
		return nil, Conflictf("canal inválido: %q (usá stable o edge)", name)
	}
	return b.runCLIJSON(catalogTimeout, "channel", name)
}

// StoreAction es la respuesta de catalog install/uninstall.
type StoreAction struct {
	OK     bool   `json:"ok"`
	Action string `json:"action"`
	Name   string `json:"name"`
	Output string `json:"output,omitempty"`
}

// storeName valida el nombre antes de pasarlo como argv: nada que empiece con
// guion (sería un flag del CLI) ni caracteres de shell o rutas.
var storeName = regexp.MustCompile(`^[a-z0-9][a-z0-9._-]*$`)

func validStoreName(name string) error {
	if !storeName.MatchString(name) {
		return Conflictf("nombre inválido: %q", name)
	}
	if name == "system" {
		return Conflictf("system se instala con `b3l0w install system`, no desde la tienda")
	}
	return nil
}

// CatalogInstall instala un programa desde el catálogo. Exige confirmación
// explícita (--yes) del panel: es una mutación y no corre por accidente.
// Invoca `b3l0w install <name>` sin shell.
func (b *Backend) CatalogInstall(name string, yes bool) (StoreAction, error) {
	return b.catalogAction("install", name, yes)
}

// CatalogUninstall desinstala un programa del catálogo, con las mismas reglas
// que CatalogInstall: --yes obligatorio y argv separado.
func (b *Backend) CatalogUninstall(name string, yes bool) (StoreAction, error) {
	return b.catalogAction("uninstall", name, yes)
}

func (b *Backend) catalogAction(action, name string, yes bool) (StoreAction, error) {
	result := StoreAction{OK: true, Action: action, Name: name}
	if err := validStoreName(name); err != nil {
		return StoreAction{Action: action, Name: name}, err
	}
	if !yes {
		return StoreAction{Action: action, Name: name},
			Conflictf("confirmación requerida: pasá --yes para %s %s", action, name)
	}
	bin := b.B3L0WBin
	if bin == "" {
		bin = "b3l0w"
	}
	stdout, stderr, err := runBinary(bin, actionTimeout, action, name)
	if err != nil {
		message := strings.TrimSpace(stderr)
		if message == "" {
			message = strings.TrimSpace(stdout)
		}
		if message == "" {
			message = err.Error()
		}
		return StoreAction{Action: action, Name: name},
			Usagef("b3l0w %s %s: %s", action, name, firstLine(message))
	}
	result.Output = strings.TrimSpace(stdout)
	return result, nil
}

// runCLIJSON ejecuta `b3l0w <args...> --json` con argv separado y devuelve el
// objeto JSON ya validado. Cualquier salida que no sea un objeto JSON es un
// error de uso: el panel no parsea tablas humanas.
func (b *Backend) runCLIJSON(timeout time.Duration, args ...string) (json.RawMessage, error) {
	bin := b.B3L0WBin
	if bin == "" {
		bin = "b3l0w"
	}
	full := append(append([]string{}, args...), "--json")
	stdout, stderr, err := runBinary(bin, timeout, full...)
	label := "b3l0w " + strings.Join(args, " ")
	if err != nil {
		message := strings.TrimSpace(stderr)
		if message == "" {
			message = strings.TrimSpace(stdout)
		}
		if message == "" {
			message = err.Error()
		}
		return nil, Usagef("%s: %s", label, firstLine(message))
	}
	trimmed := bytes.TrimSpace([]byte(stdout))
	if len(trimmed) == 0 {
		return nil, Usagef("%s: sin salida JSON", label)
	}
	var probe map[string]json.RawMessage
	if err := json.Unmarshal(trimmed, &probe); err != nil {
		return nil, Usagef("%s: JSON inválido: %v", label, err)
	}
	if probe == nil {
		return nil, Usagef("%s: se esperaba un objeto JSON", label)
	}
	return json.RawMessage(trimmed), nil
}
