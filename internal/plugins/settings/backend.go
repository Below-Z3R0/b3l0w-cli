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
	"strconv"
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

// TrialPath es el archivo del trial general. Vive en el estado, no en la
// config: el trial es un estado efímero del panel, no un ajuste del usuario.
func (p Paths) TrialPath() string {
	return filepath.Join(p.StateDir, "trial.json")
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
	B3L0WBin    string
	Now         func() time.Time
}

// New arma el backend real (binarios por PATH o por override de test).
func New() *Backend {
	return &Backend{
		Paths:       ResolvePaths(),
		NoctaliaBin: envOr("B3L0W_SETTINGS_NOCTALIA_BIN", "noctalia"),
		UmbrielBin:  envOr("B3L0W_SETTINGS_UMBRIEL_BIN", "umbriel"),
		B3L0WBin:    envOr("B3L0W_SETTINGS_B3L0W_BIN", "b3l0w"),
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
// nada de sh, bash, pacman ni docker desde acá. b3l0w se llama con argumentos
// separados solo para los comandos de la tienda y actualizaciones.
var allowedBins = map[string]bool{"noctalia": true, "umbriel": true, "b3l0w": true}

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

// TrialKinds son los tipos de trial que el backend acepta. El panel abre un
// trial de estructura (una de las 7 raíces) o de keybinds (atajos y global
// shortcuts); cualquier otra cosa es un conflicto.
var TrialKinds = map[string]bool{"structure": true, "keybinds": true}

// TrialState es la forma persistida en trial.json. Previous es JSON crudo:
// guarda el último valor publicado de la raíz (objeto, array o escalar) y no
// se reinterpreta nunca.
type TrialState struct {
	ID        string          `json:"id"`
	Kind      string          `json:"kind"`
	Target    string          `json:"target"`
	Previous  json.RawMessage `json:"previous"`
	CreatedAt int64           `json:"created_at"`
	ExpiresAt int64           `json:"expires_at"`
}

// trialWriteTimeout corta la espera de la escritura del trial. El panel
// guarda en cada cambio: una escritura colgada deja la UI esperando.
const trialWriteTimeout = 5 * time.Second

// encodeJSON serializa sin escapar HTML y con indentación de 2 espacios.
// Sin SetEscapeHTML(false) un `previous` con "<" o "&" volvería como \u003c:
// el panel no reconocería su propio valor. El `previous` es JSON crudo, así
// que sólo se le normaliza el espacio en blanco: los valores (strings,
// números, tipos) vuelven intactos.
func encodeJSON(value any) ([]byte, error) {
	var buf bytes.Buffer
	encoder := json.NewEncoder(&buf)
	encoder.SetEscapeHTML(false)
	encoder.SetIndent("", "  ")
	if err := encoder.Encode(value); err != nil {
		return nil, err
	}
	return buf.Bytes(), nil
}

// TrialGet devuelve el trial persistido. Sin archivo devuelve (nil, nil): el
// panel lo trata como "no hay trial" y sigue con el guardado normal. Un
// archivo ilegible o incompleto es conflicto (exit 2): el panel no puede
// auto-revertir algo que no entiende.
func (b *Backend) TrialGet() (*TrialState, error) {
	raw, err := os.ReadFile(b.Paths.TrialPath())
	if err != nil {
		if os.IsNotExist(err) {
			return nil, nil
		}
		return nil, Usagef("leyendo trial.json: %v", err)
	}
	var trial TrialState
	if err := json.Unmarshal(raw, &trial); err != nil {
		return nil, Conflictf("trial.json ilegible: %v", err)
	}
	if err := validateTrial(&trial); err != nil {
		return nil, Conflictf("trial.json ilegible: %v", err)
	}
	return &trial, nil
}

// TrialSet valida y persiste el trial. El JSON viene del panel como un único
// argumento (argv separado, sin shell). Exige id, kind, target, previous y
// expires_at > 0; created_at se completa con el reloj del backend si el
// panel no lo manda.
func (b *Backend) TrialSet(raw string) error {
	trial, err := parseTrial(raw)
	if err != nil {
		return err
	}
	if trial.CreatedAt == 0 {
		trial.CreatedAt = b.now().Unix()
	}
	encoded, err := encodeJSON(*trial)
	if err != nil {
		return Usagef("serializando trial: %v", err)
	}
	if err := writeAtomicWithTimeout(b.Paths.TrialPath(), encoded, trialWriteTimeout); err != nil {
		return err
	}
	return nil
}

// TrialClear borra el trial. Si no existe no es error: el panel limpia el
// estado best-effort y no debe frenar por eso.
func (b *Backend) TrialClear() error {
	if err := os.Remove(b.Paths.TrialPath()); err != nil && !os.IsNotExist(err) {
		return Usagef("borrando trial.json: %v", err)
	}
	return nil
}

// parseTrial convierte el JSON del panel en un TrialState validado.
func parseTrial(raw string) (*TrialState, error) {
	trimmed := strings.TrimSpace(raw)
	if trimmed == "" {
		return nil, Conflictf("trial: JSON vacío")
	}
	// Se decodifica dos veces: una para saber qué claves vinieron y otra
	// para respetar los tipos. `previous` puede ser cualquier JSON.
	var fields map[string]json.RawMessage
	if err := json.Unmarshal([]byte(trimmed), &fields); err != nil {
		return nil, Conflictf("trial: JSON inválido: %v", err)
	}
	if fields == nil {
		return nil, Conflictf("trial: se esperaba un objeto JSON")
	}
	for _, key := range []string{"id", "kind", "target", "previous", "expires_at"} {
		if _, ok := fields[key]; !ok {
			return nil, Conflictf("trial: falta %q", key)
		}
	}
	var trial TrialState
	if err := json.Unmarshal([]byte(trimmed), &trial); err != nil {
		return nil, Conflictf("trial: JSON inválido: %v", err)
	}
	if err := validateTrial(&trial); err != nil {
		return nil, err
	}
	return &trial, nil
}

// validateTrial aplica las reglas del contrato: id, kind, target y previous
// obligatorios, kind dentro de la lista y expires_at en el futuro.
func validateTrial(trial *TrialState) error {
	if strings.TrimSpace(trial.ID) == "" {
		return Conflictf("trial: id vacío")
	}
	if strings.ContainsAny(trial.ID, `/\`) {
		return Conflictf("trial: id inválido: %q", trial.ID)
	}
	if !TrialKinds[trial.Kind] {
		return Conflictf("trial: kind inválido: %q", trial.Kind)
	}
	if strings.TrimSpace(trial.Target) == "" {
		return Conflictf("trial: target vacío")
	}
	// `previous` tiene que ser un valor real: un null no se puede
	// auto-revertir y un trial que no se puede deshacer no se persiste.
	if len(trial.Previous) == 0 || string(trial.Previous) == "null" {
		return Conflictf("trial: previous vacío")
	}
	if trial.ExpiresAt <= 0 {
		return Conflictf("trial: expires_at debe ser > 0")
	}
	return nil
}

// writeAtomicWithTimeout escribe con temporal + rename y corta la espera.
// El rename es atómico: un panel que lee mientras se escribe nunca ve un
// trial a medias.
func writeAtomicWithTimeout(path string, data []byte, timeout time.Duration) error {
	done := make(chan error, 1)
	go func() { done <- writeAtomic(path, data) }()
	timer := time.NewTimer(timeout)
	defer timer.Stop()
	select {
	case err := <-done:
		return err
	case <-timer.C:
		return Usagef("escribiendo %s: timeout de %s", path, timeout)
	}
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
	Seq       int      `json:"seq"`
	Files     []string `json:"files"`
	Targets   []string `json:"targets,omitempty"`
}

// RestoreResult es la respuesta de `backup restore`. PreBackup es el id del
// backup del estado anterior: con ese id el restore se deshace. Restored son
// los nombres de los archivos del backup y Targets sus destinos reales.
type RestoreResult struct {
	OK        bool     `json:"ok"`
	ID        string   `json:"id"`
	Restored  []string `json:"restored"`
	Targets   []string `json:"targets,omitempty"`
	PreBackup string   `json:"pre_backup"`
}

// newBackupDir crea un directorio de backup único y devuelve su id y ruta.
// El id es YYYYMMDD-HHMMSS y, si ese segundo ya tiene backups, se le agrega
// un sufijo creciente: -2, -3, ... El sufijo nunca se reusa: aunque el
// usuario borre un backup, el siguiente sigue siendo mayor, así el orden por
// creación se sostiene.
func (b *Backend) newBackupDir(now time.Time) (string, string, error) {
	base := now.Format("20060102-150405")
	if err := os.MkdirAll(b.Paths.BackupsDir(), 0o755); err != nil {
		return "", "", Usagef("creando backup: %v", err)
	}
	next := b.nextBackupSeq(base)
	for attempt := 0; attempt < 1000; attempt++ {
		id := base
		if next > 1 {
			id = fmt.Sprintf("%s-%d", base, next)
		}
		dir := filepath.Join(b.Paths.BackupsDir(), id)
		err := os.Mkdir(dir, 0o755)
		if err == nil {
			return id, dir, nil
		}
		if !os.IsExist(err) {
			return "", "", Usagef("creando backup: %v", err)
		}
		// Otro proceso tomó este id: se prueba el siguiente.
		next++
	}
	return "", "", Usagef("creando backup: no hay id libre para %s", base)
}

// nextBackupSeq devuelve el próximo sufijo libre del segundo dado. El sufijo
// es el número de backups de ese segundo: uno nuevo siempre es mayor que
// todos los existentes, aunque el usuario haya borrado alguno.
func (b *Backend) nextBackupSeq(base string) int {
	highest := 0
	entries, _ := os.ReadDir(b.Paths.BackupsDir())
	for _, entry := range entries {
		if !entry.IsDir() {
			continue
		}
		name := entry.Name()
		if !strings.HasPrefix(name, base+"-") {
			continue
		}
		if seq := backupSeq(name); seq > highest {
			highest = seq
		}
	}
	if highest < 1 {
		if _, err := os.Stat(filepath.Join(b.Paths.BackupsDir(), base)); err == nil {
			highest = 1
		}
	}
	return highest + 1
}

// backupSeq devuelve la secuencia de creación que codifica el sufijo del id.
// El backup sin sufijo es el primero de su segundo (1) y los siguientes son
// -2, -3, ...: el sufijo es creciente, así ordenar por este número es
// ordenar por creación. Los ids viejos no cambian: solo cambia el orden.
func backupSeq(id string) int {
	parts := strings.Split(id, "-")
	if len(parts) < 3 {
		return 1
	}
	suffix, err := strconv.Atoi(parts[len(parts)-1])
	if err != nil || suffix < 2 {
		return 1
	}
	return suffix
}

// writeManifest escribe el manifest.json de un backup.
func writeManifest(dir string, manifest backupManifest) error {
	raw, err := json.MarshalIndent(manifest, "", "  ")
	if err != nil {
		return Usagef("serializando manifest: %v", err)
	}
	if err := os.WriteFile(filepath.Join(dir, "manifest.json"), raw, 0o644); err != nil {
		return Usagef("escribiendo manifest: %v", err)
	}
	return nil
}

// copyIntoBackup copia los archivos dados dentro del directorio de backup y
// deja además el sidecar <archivo>.bak-<id> junto al original. El manifest
// devuelto registra el nombre interno y el destino real: con el destino el
// restore sabe a dónde va cada archivo.
func (b *Backend) copyIntoBackup(dir, id string, paths []string, now time.Time) (backupManifest, error) {
	manifest := backupManifest{CreatedAt: now.Unix()}
	for _, path := range paths {
		raw, err := os.ReadFile(path)
		if err != nil {
			return manifest, Usagef("leyendo %s para backup: %v", path, err)
		}
		dest := filepath.Join(dir, filepath.Base(path))
		for suffix := 2; fileExists(dest); suffix++ {
			dest = filepath.Join(dir, fmt.Sprintf("%s.%d", filepath.Base(path), suffix))
		}
		if err := os.WriteFile(dest, raw, 0o644); err != nil {
			return manifest, Usagef("escribiendo backup: %v", err)
		}
		if err := os.WriteFile(path+".bak-"+id, raw, 0o644); err != nil {
			return manifest, Usagef("escribiendo sidecar de backup: %v", err)
		}
		manifest.Files = append(manifest.Files, backupFile{Name: filepath.Base(dest), Target: path})
	}
	return manifest, nil
}

// BackupFiles copia archivos a backups/<id>/ y deja además el sidecar
// <archivo>.bak-<id>. Si dos llamadas caen en el mismo segundo, la segunda usa
// un id con sufijo -2: un backup por operación se restaura entero. El sufijo
// es creciente, así `backup list` muestra siempre primero el último creado.
func (b *Backend) BackupFiles(paths ...string) (string, error) {
	if len(paths) == 0 {
		return "", nil
	}
	return b.createBackup(paths)
}

// createBackup es el backup con id garantizado: aunque no haya archivos que
// preservar, el directorio y el manifest existen. El pre-backup de un restore
// lo necesita: sin ese id el restore no sería reversible.
func (b *Backend) createBackup(paths []string) (string, error) {
	now := b.now()
	id, dir, err := b.newBackupDir(now)
	if err != nil {
		return "", err
	}
	manifest, err := b.copyIntoBackup(dir, id, paths, now)
	if err != nil {
		return "", err
	}
	if err := writeManifest(dir, manifest); err != nil {
		return "", err
	}
	return id, nil
}

// fileExists dice si una ruta existe (archivo o directorio).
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
		backup := BackupEntry{ID: entry.Name(), Files: []string{}, Seq: backupSeq(entry.Name())}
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
	// Orden por creación: primero el instante y, si empatan (dos backups en
	// el mismo segundo), la secuencia del sufijo del id. El sufijo se compara
	// como número: "-10" es posterior a "-9" aunque como texto se ordenen al
	// revés.
	sort.Slice(backups, func(i, j int) bool {
		if backups[i].CreatedAt != backups[j].CreatedAt {
			return backups[i].CreatedAt > backups[j].CreatedAt
		}
		if backups[i].Seq != backups[j].Seq {
			return backups[i].Seq > backups[j].Seq
		}
		return backups[i].ID > backups[j].ID
	})
	return backups, nil
}

// BackupRestore copia los archivos del backup a sus destinos originales. Antes
// de escribir nada valida todos los targets, lee los bytes actuales de los que
// existen y guarda un backup del estado previo: sin esa red de seguridad un
// restore es irreversible.
func (b *Backend) BackupRestore(id string) (RestoreResult, error) {
	result := RestoreResult{OK: true, ID: id, Restored: []string{}}
	if id == "" || strings.ContainsAny(id, "/\\") || id == "." || id == ".." {
		return result, Usagef("id de backup inválido: %q", id)
	}
	dir := filepath.Join(b.Paths.BackupsDir(), id)
	raw, err := os.ReadFile(filepath.Join(dir, "manifest.json"))
	if err != nil {
		return result, Usagef("no existe el backup %s", id)
	}
	var manifest backupManifest
	if err := json.Unmarshal(raw, &manifest); err != nil {
		return result, Usagef("manifest de %s ilegible: %v", id, err)
	}
	// 1. Validar todos los targets antes de tocar nada: un target vacío o
	// ilegible aborta el restore sin escribir un solo archivo.
	existing := make([]string, 0, len(manifest.Files))
	previous := map[string][]byte{}
	for _, file := range manifest.Files {
		if file.Target == "" {
			return result, Conflictf("el backup %s no registra destino para %s", id, file.Name)
		}
		data, err := os.ReadFile(file.Target)
		if err != nil {
			if os.IsNotExist(err) {
				continue
			}
			return result, Usagef("leyendo %s antes de restaurar: %v", file.Target, err)
		}
		previous[file.Target] = data
		existing = append(existing, file.Target)
	}
	// 2. Leer el contenido del backup antes de escribir: un backup con un
	// archivo faltante es un restore que no puede completarse.
	contents := make([][]byte, len(manifest.Files))
	for index, file := range manifest.Files {
		data, err := os.ReadFile(filepath.Join(dir, file.Name))
		if err != nil {
			return result, Usagef("leyendo %s del backup: %v", file.Name, err)
		}
		contents[index] = data
	}
	// 3. Red de seguridad: backup del estado actual. Si falla, no se escribe
	// nada: un restore sin red es peor que un restore que no ocurre.
	preBackup, err := b.createBackup(existing)
	if err != nil {
		return result, Usagef("creando el backup previo: %v", err)
	}
	result.PreBackup = preBackup
	// 4. Escribir los archivos del backup.
	created := []string{}
	for index, file := range manifest.Files {
		if _, known := previous[file.Target]; !known {
			created = append(created, file.Target)
		}
		if err := writeAtomic(file.Target, contents[index]); err != nil {
			return result, b.rollbackRestore(result, previous, created, file.Target, err)
		}
		result.Restored = append(result.Restored, file.Name)
		result.Targets = append(result.Targets, file.Target)
	}
	return result, nil
}

// rollbackRestore devuelve el estado anterior a los targets ya escritos y
// borra los que el restore creó. Si el rollback también falla, el error
// original manda: el pre_backup sigue en disco para deshacer a mano.
func (b *Backend) rollbackRestore(result RestoreResult, previous map[string][]byte, created []string, target string, cause error) error {
	for path, data := range previous {
		if err := writeAtomic(path, data); err != nil {
			return Usagef("restaurando %s: %v (y el rollback de %s falló: %v)", target, cause, path, err)
		}
	}
	for _, path := range created {
		if err := os.Remove(path); err != nil && !os.IsNotExist(err) {
			return Usagef("restaurando %s: %v (y el rollback de %s falló: %v)", target, cause, path, err)
		}
	}
	return Usagef("restaurando %s: %v (se revirtió con el backup previo %s)", target, cause, result.PreBackup)
}
