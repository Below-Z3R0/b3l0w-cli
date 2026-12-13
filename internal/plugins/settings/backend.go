package settings

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	"sort"
	"strings"
	"time"
)

// Códigos de salida del contrato. Todo comando termina con uno de estos.
const (
	ExitOK       = 0
	ExitUsage    = 1
	ExitConflict = 2
)

// Error es el error con código de salida. CodeOf decide qué exit usar.
type Error struct {
	Code    int
	Message string
}

func (e *Error) Error() string { return e.Message }

// Usagef marca un error de uso, IO o binario ausente (exit 1).
func Usagef(format string, args ...any) error {
	return &Error{Code: ExitUsage, Message: fmt.Sprintf(format, args...)}
}

// Conflictf marca una validación fallida o un conflicto (exit 2).
func Conflictf(format string, args ...any) error {
	return &Error{Code: ExitConflict, Message: fmt.Sprintf(format, args...)}
}

// CodeOf devuelve el exit code del error: 0 sin error, 2 si es conflicto, 1
// para todo lo demás. Sin esto un error de IO saldría como 2 y el panel
// mostraría "config inválida" en vez de "no se pudo escribir".
func CodeOf(err error) int {
	if err == nil {
		return ExitOK
	}
	var typed *Error
	if errors.As(err, &typed) {
		return typed.Code
	}
	return ExitUsage
}

// Paths son las raíces de estado. Los tests las reemplazan enteras con
// B3L0W_SETTINGS_*; nunca se hardcodea el HOME del usuario.
type Paths struct {
	StateDir       string // ~/.local/state/b3l0w/settings
	UmbrielDir     string // ~/.config/umbriel
	NoctaliaState  string // ~/.local/state/noctalia/settings.toml
	ShippedPresets string // presets shipped
}

func (p Paths) DomainDir() string      { return filepath.Join(p.UmbrielDir, "b3l0w") }
func (p Paths) UserPresetsDir() string { return filepath.Join(p.StateDir, "user") }
func (p Paths) BackupsDir() string     { return filepath.Join(p.StateDir, "backups") }
func (p Paths) SchemaCacheDir() string {
	return filepath.Join(p.StateDir, "schema-cache")
}

func envOr(name, fallback string) string {
	if value := os.Getenv(name); value != "" {
		return value
	}
	return fallback
}

// ResolvePaths arma las rutas desde el HOME y los overrides documentados en el
// README. Sin HOME cae al temporal: devolver "" dejaba todas las rutas
// relativas al CWD del proceso.
func ResolvePaths() Paths {
	home, err := os.UserHomeDir()
	if err != nil || home == "" {
		home = os.TempDir()
	}
	state := filepath.Join(home, ".local", "state", "b3l0w", "settings")
	if value := os.Getenv("B3L0W_SETTINGS_HOME"); value != "" {
		state = value
	}
	umbrielDir := filepath.Join(home, ".config", "umbriel")
	if value := os.Getenv("B3L0W_SETTINGS_UMBRIEL_DIR"); value != "" {
		umbrielDir = value
	}
	noctaliaState := filepath.Join(home, ".local", "state", "noctalia", "settings.toml")
	if value := os.Getenv("B3L0W_SETTINGS_NOCTALIA_STATE"); value != "" {
		noctaliaState = value
	}
	shipped := filepath.Join(state, "presets")
	if value := os.Getenv("B3L0W_SETTINGS_PRESETS_DIR"); value != "" {
		shipped = value
	}
	return Paths{
		StateDir:       state,
		UmbrielDir:     umbrielDir,
		NoctaliaState:  noctaliaState,
		ShippedPresets: shipped,
	}
}

// Backend es el dominio: paths, binarios y reloj. Los tests inyectan un reloj
// fijo para que el timestamp del backup sea predecible.
type Backend struct {
	Paths       Paths
	NoctaliaBin string
	UmbrielBin  string
	Now         func() time.Time
}

// New arma el backend real (binarios por PATH o por override de test).
func New() *Backend {
	return &Backend{
		Paths:       ResolvePaths(),
		NoctaliaBin: envOr("B3L0W_SETTINGS_NOCTALIA_BIN", "noctalia"),
		UmbrielBin:  envOr("B3L0W_SETTINGS_UMBRIEL_BIN", "umbriel"),
		Now:         time.Now,
	}
}

func (b *Backend) now() time.Time {
	if b.Now == nil {
		return time.Now()
	}
	return b.Now()
}

func (b *Backend) stamp() string { return b.now().Format("20060102-150405") }

// allowedBins es la allowlist de procesos. El backend nunca ejecuta otra cosa:
// nada de sh, bash, pacman ni docker desde acá.
var allowedBins = map[string]bool{"noctalia": true, "umbriel": true}

// runBinary ejecuta un binario con argumentos separados y timeout, y devuelve
// stdout y stderr. Sin shell: exec.Command(bin, args...).
func runBinary(bin string, timeout time.Duration, args ...string) (string, string, error) {
	base := filepath.Base(bin)
	if !allowedBins[base] {
		return "", "", Usagef("binario no permitido: %s", bin)
	}
	ctx, cancel := context.WithTimeout(context.Background(), timeout)
	defer cancel()
	cmd := exec.CommandContext(ctx, bin, args...)
	var stdout, stderr bytes.Buffer
	cmd.Stdout = &stdout
	cmd.Stderr = &stderr
	err := cmd.Run()
	if ctx.Err() == context.DeadlineExceeded {
		return stdout.String(), stderr.String(),
			Usagef("%s superó el timeout de %s", base, timeout)
	}
	return stdout.String(), stderr.String(), err
}

// Component es una dependencia del doctor: disponible, versión y error.
type Component struct {
	Available bool   `json:"available"`
	Version   string `json:"version,omitempty"`
	Error     string `json:"error,omitempty"`
}

// UmbrielComponent agrega si hay schema cacheado/legible.
type UmbrielComponent struct {
	Available bool   `json:"available"`
	Version   string `json:"version,omitempty"`
	Schema    bool   `json:"schema"`
	Error     string `json:"error,omitempty"`
}

// DoctorResult es la salida de `settings doctor`.
type DoctorResult struct {
	OK       bool             `json:"ok"`
	Noctalia Component        `json:"noctalia"`
	Umbriel  UmbrielComponent `json:"umbriel"`
	StateDir string           `json:"state_dir"`
}

var versionRe = regexp.MustCompile(`\d+\.\d+\.\d+`)

// Doctor sondea versiones y schema sin fallar: binarios ausentes dan
// available:false y exit 0, porque el panel usa el JSON para decidir qué
// páginas ofrecer.
func (b *Backend) Doctor() DoctorResult {
	result := DoctorResult{OK: true, StateDir: b.Paths.StateDir}

	stdout, stderr, err := runBinary(b.NoctaliaBin, 5*time.Second, "--version")
	result.Noctalia = componentFrom(stdout, stderr, err)

	stdout, stderr, err = runBinary(b.UmbrielBin, 5*time.Second, "--version")
	umbrielComponent := componentFrom(stdout, stderr, err)
	result.Umbriel = UmbrielComponent{
		Available: umbrielComponent.Available,
		Version:   umbrielComponent.Version,
		Error:     umbrielComponent.Error,
	}
	if result.Umbriel.Available {
		// El schema cuenta como disponible si ya está cacheado o si el binario
		// lo entrega ahora. No se re-ejecuta si hay cache: doctor se llama en
		// cada apertura del panel.
		if entries, err := os.ReadDir(b.Paths.SchemaCacheDir()); err == nil && len(entries) > 0 {
			result.Umbriel.Schema = true
		} else if _, err := b.UmbrielSchema(true); err == nil {
			result.Umbriel.Schema = true
		}
	}
	return result
}

func componentFrom(stdout, stderr string, err error) Component {
	if err != nil {
		message := strings.TrimSpace(stderr)
		if message == "" {
			message = err.Error()
		}
		return Component{Available: false, Error: firstLine(message)}
	}
	return Component{Available: true, Version: versionRe.FindString(stdout)}
}

func firstLine(text string) string {
	if index := strings.IndexByte(text, '\n'); index >= 0 {
		text = text[:index]
	}
	return strings.TrimSpace(text)
}

// backupFile es un archivo dentro de un backup, con su destino original.
type backupFile struct {
	Name   string `json:"name"`
	Target string `json:"target"`
}

// backupManifest permite restaurar sin adivinar: el nombre del archivo puede
// repetirse entre settings.toml y presets, el target no.
type backupManifest struct {
	CreatedAt int64        `json:"created_at"`
	Files     []backupFile `json:"files"`
}

// BackupEntry es la forma pública de `backup list`.
type BackupEntry struct {
	ID        string   `json:"id"`
	CreatedAt int64    `json:"created_at"`
	Files     []string `json:"files"`
	Targets   []string `json:"-"`
}

// BackupFiles copia archivos a backups/<id>/ y deja además el sidecar
// <archivo>.bak-<id>. Si dos llamadas caen en el mismo segundo, la segunda usa
// un id con sufijo -2: un backup por operación se restaura entero.
func (b *Backend) BackupFiles(paths ...string) (string, error) {
	if len(paths) == 0 {
		return "", nil
	}
	base := b.stamp()
	id := base
	dir := filepath.Join(b.Paths.BackupsDir(), id)
	for suffix := 2; ; suffix++ {
		if _, err := os.Stat(dir); os.IsNotExist(err) {
			break
		}
		id = fmt.Sprintf("%s-%d", base, suffix)
		dir = filepath.Join(b.Paths.BackupsDir(), id)
	}
	if err := os.MkdirAll(dir, 0o755); err != nil {
		return "", Usagef("creando backup: %v", err)
	}
	manifest := backupManifest{CreatedAt: b.now().Unix()}
	for _, path := range paths {
		raw, err := os.ReadFile(path)
		if err != nil {
			return "", Usagef("leyendo %s para backup: %v", path, err)
		}
		dest := filepath.Join(dir, filepath.Base(path))
		for suffix := 2; fileExists(dest); suffix++ {
			dest = filepath.Join(dir, fmt.Sprintf("%s.%d", filepath.Base(path), suffix))
		}
		if err := os.WriteFile(dest, raw, 0o644); err != nil {
			return "", Usagef("escribiendo backup: %v", err)
		}
		if err := os.WriteFile(path+".bak-"+id, raw, 0o644); err != nil {
			return "", Usagef("escribiendo sidecar de backup: %v", err)
		}
		manifest.Files = append(manifest.Files, backupFile{Name: filepath.Base(dest), Target: path})
	}
	raw, err := json.MarshalIndent(manifest, "", "  ")
	if err != nil {
		return "", Usagef("serializando manifest: %v", err)
	}
	if err := os.WriteFile(filepath.Join(dir, "manifest.json"), raw, 0o644); err != nil {
		return "", Usagef("escribiendo manifest: %v", err)
	}
	return id, nil
}

func fileExists(path string) bool {
	_, err := os.Stat(path)
	return err == nil
}

// BackupList devuelve los backups del más nuevo al más viejo.
func (b *Backend) BackupList() ([]BackupEntry, error) {
	entries, err := os.ReadDir(b.Paths.BackupsDir())
	if err != nil {
		if os.IsNotExist(err) {
			return []BackupEntry{}, nil
		}
		return nil, Usagef("leyendo backups: %v", err)
	}
	backups := make([]BackupEntry, 0, len(entries))
	for _, entry := range entries {
		if !entry.IsDir() {
			continue
		}
		dir := filepath.Join(b.Paths.BackupsDir(), entry.Name())
		backup := BackupEntry{ID: entry.Name(), Files: []string{}}
		raw, err := os.ReadFile(filepath.Join(dir, "manifest.json"))
		if err == nil {
			var manifest backupManifest
			if json.Unmarshal(raw, &manifest) == nil {
				backup.CreatedAt = manifest.CreatedAt
				for _, file := range manifest.Files {
					backup.Files = append(backup.Files, file.Name)
					backup.Targets = append(backup.Targets, file.Target)
				}
			}
		}
		if backup.CreatedAt == 0 {
			if info, err := entry.Info(); err == nil {
				backup.CreatedAt = info.ModTime().Unix()
			}
		}
		if len(backup.Files) == 0 {
			files, _ := os.ReadDir(dir)
			for _, file := range files {
				if file.Name() == "manifest.json" {
					continue
				}
				backup.Files = append(backup.Files, file.Name())
			}
		}
		backups = append(backups, backup)
	}
	sort.Slice(backups, func(i, j int) bool {
		if backups[i].CreatedAt == backups[j].CreatedAt {
			return backups[i].ID > backups[j].ID
		}
		return backups[i].CreatedAt > backups[j].CreatedAt
	})
	return backups, nil
}

// BackupRestore copia los archivos del backup a sus destinos originales.
func (b *Backend) BackupRestore(id string) ([]string, error) {
	if id == "" || strings.ContainsAny(id, `/\`) || id == "." || id == ".." {
		return nil, Usagef("id de backup inválido: %q", id)
	}
	dir := filepath.Join(b.Paths.BackupsDir(), id)
	raw, err := os.ReadFile(filepath.Join(dir, "manifest.json"))
	if err != nil {
		return nil, Usagef("no existe el backup %s", id)
	}
	var manifest backupManifest
	if err := json.Unmarshal(raw, &manifest); err != nil {
		return nil, Usagef("manifest de %s ilegible: %v", id, err)
	}
	restored := []string{}
	for _, file := range manifest.Files {
		if file.Target == "" {
			return nil, Conflictf("el backup %s no registra destino para %s", id, file.Name)
		}
		data, err := os.ReadFile(filepath.Join(dir, file.Name))
		if err != nil {
			return nil, Usagef("leyendo %s del backup: %v", file.Name, err)
		}
		if err := writeAtomic(file.Target, data); err != nil {
			return nil, Usagef("restaurando %s: %v", file.Target, err)
		}
		restored = append(restored, file.Name)
	}
	return restored, nil
}
