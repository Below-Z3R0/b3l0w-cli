package we

// Este archivo implementa la compatibilidad de escenas: clasificación del log,
// índice de estado, sidecar, lock y conversión one-time a MP4 con Xvfb.

import (
	"bytes"
	"context"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"math"
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	"strconv"
	"strings"
	"syscall"
	"time"
)

// Estados de compatibilidad de una escena.
const (
	CompatFull        = "full"
	CompatPartial     = "partial"
	CompatUnsupported = "unsupported"
	CompatUnknown     = "unknown"
)

// Versión del contrato del índice y del sidecar.
const CompatVersion = 1

// Parámetros del render de compatibilidad (los del spike C0).
const (
	CompatSub              = "wallpaper-compat"
	CompatFPS              = 30
	CompatWidth            = 1920
	CompatHeight           = 1080
	CompatFallbackDuration = 30
	compatFfmpegExtra      = 90 * time.Second
	compatRenderTimeout    = 12 * time.Second
	compatLumaMin          = 10.0
)

// compatClasificadores son los patrones del spike: un log con cualquiera de
// estos es una escena parcial (el motor arranca pero algo no compila).
var compatClasificadores = []*regexp.Regexp{
	regexp.MustCompile(`(?i)\bGLSL\b`),
	regexp.MustCompile(`(?i)compilation error`),
	regexp.MustCompile(`(?i)parsing failed`),
	regexp.MustCompile(`(?i)Failed to setup object`),
	regexp.MustCompile(`(?i)ScriptEngine`),
	regexp.MustCompile(`(?i)createLayerScript failed`),
	regexp.MustCompile(`(?i)SyntaxError`),
	regexp.MustCompile(`(?i)mismatched\s+#endif`),
	regexp.MustCompile(`(?i)#endif\s+mismatched`),
}

// ClassifyLog clasifica el log del motor: partial si tiene un error conocido,
// full si está limpio y unknown si no hay texto que mirar.
func ClassifyLog(text string) string {
	if strings.TrimSpace(text) == "" {
		return CompatUnknown
	}
	for _, re := range compatClasificadores {
		if re.MatchString(text) {
			return CompatPartial
		}
	}
	return CompatFull
}

// CompatEntry es la fila del índice: estado y MP4 asociado.
type CompatEntry struct {
	State string `json:"state"`
	Video string `json:"video,omitempty"`
	// Duration son los segundos del clip de compatibilidad (0 si no se sabe).
	Duration float64 `json:"duration,omitempty"`
	// Updated es la marca de tiempo ISO 8601. El índice viejo la guardaba
	// como número unix: CompatTime acepta las dos formas al leer.
	Updated CompatTime `json:"updated,omitempty"`
}

// CompatTime es una marca de tiempo ISO 8601. Al leer acepta el número unix
// de los índices anteriores; al escribir siempre emite ISO, que es lo que el
// front espera (`compat.updated` es un string).
type CompatTime string

// MarshalJSON escribe siempre el string ISO.
func (t CompatTime) MarshalJSON() ([]byte, error) { return json.Marshal(string(t)) }

// UnmarshalJSON acepta el número unix de los índices viejos y lo pasa a ISO.
func (t *CompatTime) UnmarshalJSON(b []byte) error {
	raw := strings.TrimSpace(string(b))
	if raw == "" || raw == "null" {
		*t = ""
		return nil
	}
	if strings.HasPrefix(raw, `"`) {
		var s string
		if err := json.Unmarshal(b, &s); err != nil {
			return err
		}
		*t = CompatTime(s)
		return nil
	}
	var n int64
	if err := json.Unmarshal(b, &n); err != nil {
		return err
	}
	*t = CompatTime(time.Unix(n, 0).UTC().Format(time.RFC3339))
	return nil
}

// ahoraISO es la marca de tiempo del índice: ISO 8601 en UTC.
func ahoraISO() CompatTime { return CompatTime(time.Now().UTC().Format(time.RFC3339)) }

// CompatIndex es el índice por id. Un JSON corrupto se rehace: perder el
// estado es aceptable, bloquear el CLI no.
type CompatIndex struct {
	Version int                    `json:"version"`
	Entries map[string]CompatEntry `json:"entries"`
}

// CompatSource identifica la fuente: size+mtime de scene.pkg.
type CompatSource struct {
	File  string `json:"file"`
	Size  int64  `json:"size"`
	MTime int64  `json:"mtime"`
}

// CompatSidecar es la procedencia del MP4 generado.
type CompatSidecar struct {
	Version  int          `json:"version"`
	ID       string       `json:"id"`
	Title    string       `json:"title"`
	Source   CompatSource `json:"source"`
	Engine   string       `json:"engine"`
	Duration float64      `json:"duration"`
	FPS      int          `json:"fps"`
	Width    int          `json:"width"`
	Height   int          `json:"height"`
	Codec    string       `json:"codec"`
	Created  time.Time    `json:"created"`
	// Método de captura (wayland-grim|wayland-wf-recorder|xvfb) y sus datos.
	Method string `json:"method,omitempty"`
	Output string `json:"output,omitempty"`
	Frames int    `json:"frames,omitempty"`
	// FramesUnique cuenta hashes distintos (framemd5): frames capturados que
	// repiten el mismo cuadro no son animación.
	FramesUnique int `json:"frames_unicos,omitempty"`
	// VideoFrames es el total de frames del MP4 publicado (no las capturas).
	VideoFrames int `json:"video_frames,omitempty"`
}

// CompatStatus es la respuesta de `we compat status`.
type CompatStatus struct {
	ID         string         `json:"id"`
	State      string         `json:"state"`
	Video      string         `json:"video,omitempty"`
	Exists     bool           `json:"exists"`
	Fresh      bool           `json:"fresh"`
	Converting bool           `json:"converting"`
	Sidecar    *CompatSidecar `json:"sidecar,omitempty"`
}

// CompatIndexPath resuelve el índice: WE_COMPAT_INDEX, el directorio de estado
// del módulo (WE_STATE_DIR), XDG_STATE_HOME o ~/.local/state, bajo b3l0w/we.
func CompatIndexPath() (string, error) {
	if p := strings.TrimSpace(os.Getenv("WE_COMPAT_INDEX")); p != "" {
		return p, nil
	}
	// WE_STATE_DIR aísla el módulo entero: tests y sesiones paralelas no
	// comparten el índice del usuario. Va en un subdirectorio porque
	// `status`/`stop` leen los `*.json` de la raíz como pidfiles.
	if d := strings.TrimSpace(os.Getenv("WE_STATE_DIR")); d != "" {
		return filepath.Join(d, "compat", "compat.json"), nil
	}
	base := strings.TrimSpace(os.Getenv("XDG_STATE_HOME"))
	if base == "" {
		home, err := os.UserHomeDir()
		if err != nil {
			return "", fmt.Errorf("directorio home: %w", err)
		}
		base = filepath.Join(home, ".local", "state")
	}
	return filepath.Join(base, "b3l0w", "we", "compat.json"), nil
}

// CompatDir resuelve la carpeta de MP4: WE_COMPAT_DIR, la carpeta de videos
// del usuario + wallpaper-compat, o ~/Videos como último recurso.
func CompatDir() (string, error) {
	if d := strings.TrimSpace(os.Getenv("WE_COMPAT_DIR")); d != "" {
		return d, nil
	}
	home, err := os.UserHomeDir()
	if err == nil {
		if out, err := exec.Command("xdg-user-dir", "VIDEOS").Output(); err == nil {
			if d := strings.TrimSpace(string(out)); d != "" && d != home {
				return filepath.Join(d, CompatSub), nil
			}
		}
		return filepath.Join(home, "Videos", CompatSub), nil
	}
	return "", fmt.Errorf("directorio home: %w", err)
}

// validCompatID acepta sólo ids numéricos de workshop: el id va al nombre del
// archivo y un `../` no puede salir de la carpeta de compatibilidad.
func validCompatID(id string) bool {
	if id == "" || len(id) > 32 {
		return false
	}
	for _, r := range id {
		if r < '0' || r > '9' {
			return false
		}
	}
	return true
}

// CompatPath devuelve la ruta del MP4 de un id.
func CompatPath(id string) (string, error) {
	if !validCompatID(id) {
		return "", fmt.Errorf("id de compatibilidad inválido: %q", id)
	}
	dir, err := CompatDir()
	if err != nil {
		return "", err
	}
	return filepath.Join(dir, id+".mp4"), nil
}

// CompatSidecarPath devuelve la ruta del sidecar de un id.
func CompatSidecarPath(id string) (string, error) {
	if !validCompatID(id) {
		return "", fmt.Errorf("id de compatibilidad inválido: %q", id)
	}
	dir, err := CompatDir()
	if err != nil {
		return "", err
	}
	return filepath.Join(dir, id+".json"), nil
}

// LoadCompatIndex lee el índice; si falta o está corrupto devuelve uno vacío.
func LoadCompatIndex(path string) CompatIndex {
	idx := CompatIndex{Version: CompatVersion, Entries: map[string]CompatEntry{}}
	b, err := os.ReadFile(path)
	if err != nil {
		return idx
	}
	var raw CompatIndex
	if err := json.Unmarshal(b, &raw); err != nil {
		return idx
	}
	if raw.Entries == nil {
		raw.Entries = map[string]CompatEntry{}
	}
	if raw.Version == 0 {
		raw.Version = CompatVersion
	}
	return raw
}

// SaveCompatIndex escribe el índice de forma atómica (temporal + rename).
func SaveCompatIndex(path string, idx CompatIndex) error {
	if idx.Version == 0 {
		idx.Version = CompatVersion
	}
	if idx.Entries == nil {
		idx.Entries = map[string]CompatEntry{}
	}
	b, err := json.MarshalIndent(idx, "", "  ")
	if err != nil {
		return fmt.Errorf("serializar el índice de compatibilidad: %w", err)
	}
	b = append(b, '\n')
	dir := filepath.Dir(path)
	if err := os.MkdirAll(dir, 0o755); err != nil {
		return fmt.Errorf("crear %s: %w", dir, err)
	}
	tmp, err := os.CreateTemp(dir, ".compat-*.json")
	if err != nil {
		return fmt.Errorf("crear temporal en %s: %w", dir, err)
	}
	name := tmp.Name()
	cleanup := func() { tmp.Close(); os.Remove(name) }
	if _, err := tmp.Write(b); err != nil {
		cleanup()
		return fmt.Errorf("escribir el índice: %w", err)
	}
	if err := tmp.Sync(); err != nil {
		cleanup()
		return fmt.Errorf("sincronizar el índice: %w", err)
	}
	if err := tmp.Close(); err != nil {
		os.Remove(name)
		return fmt.Errorf("cerrar el índice: %w", err)
	}
	if err := os.Chmod(name, 0o644); err != nil {
		os.Remove(name)
		return fmt.Errorf("permisos del índice: %w", err)
	}
	if err := os.Rename(name, path); err != nil {
		os.Remove(name)
		return fmt.Errorf("renombrar el índice a %s: %w", path, err)
	}
	return nil
}

// CompatFor devuelve la fila de un id; unknown si no está en el índice.
func CompatFor(id string) CompatEntry {
	path, err := CompatIndexPath()
	if err != nil {
		return CompatEntry{State: CompatUnknown}
	}
	e, ok := LoadCompatIndex(path).Entries[id]
	if !ok || e.State == "" {
		return CompatEntry{State: CompatUnknown}
	}
	return e
}

// SetCompat fusiona una fila en el índice sin pisar las demás. El
// read-modify-write va con un lock: dos applies concurrentes perdían filas.
func SetCompat(id string, e CompatEntry) error {
	path, err := CompatIndexPath()
	if err != nil {
		return err
	}
	lock, err := lockCompatIndex(path)
	if err != nil {
		return err
	}
	defer unlockCompatIndex(lock)
	idx := LoadCompatIndex(path)
	if e.State == "" {
		e.State = CompatUnknown
	}
	// Reclasificar no borra el MP4 ya convertido ni su duración.
	if cur, ok := idx.Entries[id]; ok {
		if e.Video == "" {
			e.Video = cur.Video
		}
		if e.Duration == 0 {
			e.Duration = cur.Duration
		}
	}
	// `updated` es cuándo se escribió la fila: siempre ahora, aunque el
	// llamador traiga el `updated` de la fila anterior (reclasificar no
	// congela la fecha).
	e.Updated = ahoraISO()
	idx.Entries[id] = e
	return SaveCompatIndex(path, idx)
}

// compatIndexLockPath es el lock del índice: el read-modify-write de
// SetCompat necesita serializarse o dos applies concurrentes se pisan.
func compatIndexLockPath(indexPath string) string {
	return indexPath + ".lock"
}

// lockCompatIndex toma el lock exclusivo del índice. El plazo es corto: el
// índice es un archivo chico y no puede quedar trabado.
func lockCompatIndex(indexPath string) (*os.File, error) {
	path := compatIndexLockPath(indexPath)
	if err := os.MkdirAll(filepath.Dir(path), 0o755); err != nil {
		return nil, fmt.Errorf("crear %s: %w", filepath.Dir(path), err)
	}
	f, err := os.OpenFile(path, os.O_CREATE|os.O_RDWR, 0o644)
	if err != nil {
		return nil, fmt.Errorf("abrir el lock del índice: %w", err)
	}
	deadline := time.Now().Add(lockTimeout)
	for {
		err := syscall.Flock(int(f.Fd()), syscall.LOCK_EX|syscall.LOCK_NB)
		if err == nil {
			return f, nil
		}
		if !errors.Is(err, syscall.EWOULDBLOCK) && !errors.Is(err, syscall.EAGAIN) {
			f.Close()
			return nil, fmt.Errorf("tomar el lock del índice: %w", err)
		}
		if !time.Now().Before(deadline) {
			f.Close()
			return nil, fmt.Errorf("otra operación en curso sobre el índice de compatibilidad")
		}
		time.Sleep(20 * time.Millisecond)
	}
}

// unlockCompatIndex suelta el lock del índice.
func unlockCompatIndex(f *os.File) {
	if f == nil {
		return
	}
	_ = syscall.Flock(int(f.Fd()), syscall.LOCK_UN)
	_ = f.Close()
}

// AttachCompat completa el campo compat de cada item desde el índice.
func AttachCompat(items []Item) []Item {
	path, err := CompatIndexPath()
	if err != nil {
		for i := range items {
			items[i].Compat = &CompatEntry{State: CompatUnknown}
		}
		return items
	}
	idx := LoadCompatIndex(path)
	presentes := compatPresentes()
	durs := compatDuraciones(idx)
	for i := range items {
		e, ok := idx.Entries[items[i].ID]
		if !ok || e.State == "" {
			e = CompatEntry{State: CompatUnknown}
		}
		if e.Video != "" && !compatVideoExiste(e.Video, presentes) {
			e.Video = ""
		}
		if e.Duration == 0 {
			e.Duration = durs[items[i].ID]
		}
		items[i].Compat = &e
	}
	return items
}

// compatPresentes lista los MP4 de la carpeta de compatibilidad con una sola
// pasada: un stat por item en `we list --json` era un stat por item.
func compatPresentes() map[string]bool {
	out := map[string]bool{}
	dir, err := CompatDir()
	if err != nil {
		return out
	}
	entries, err := os.ReadDir(dir)
	if err != nil {
		return out
	}
	for _, e := range entries {
		if e.IsDir() || !strings.HasSuffix(e.Name(), ".mp4") {
			continue
		}
		out[filepath.Join(dir, e.Name())] = true
	}
	return out
}

// compatVideoExiste dice si el MP4 sigue en disco. Los de la carpeta de
// compatibilidad salen de la lista; los de otra parte, de un stat.
func compatVideoExiste(video string, presentes map[string]bool) bool {
	if presentes[video] {
		return true
	}
	dir, err := CompatDir()
	if err == nil && filepath.Dir(video) == dir {
		return false
	}
	_, err = os.Stat(video)
	return err == nil
}

// compatDuraciones lee la duración de los sidecars de los ids del índice:
// el front la usa para saber cuánto dura el clip de compatibilidad.
func compatDuraciones(idx CompatIndex) map[string]float64 {
	out := map[string]float64{}
	for id := range idx.Entries {
		sc, err := LoadCompatSidecar(id)
		if err != nil {
			continue
		}
		if sc.Duration > 0 {
			out[id] = sc.Duration
		}
	}
	return out
}

// AttachCompatStatus completa el campo compat de cada fila de `we status`.
func AttachCompatStatus(items []ProcStatus) []ProcStatus {
	path, err := CompatIndexPath()
	if err != nil {
		return items
	}
	idx := LoadCompatIndex(path)
	presentes := compatPresentes()
	durs := compatDuraciones(idx)
	for i := range items {
		e, ok := idx.Entries[items[i].ID]
		if !ok || e.State == "" {
			e = CompatEntry{State: CompatUnknown}
		}
		if e.Video != "" && !compatVideoExiste(e.Video, presentes) {
			e.Video = ""
		}
		if e.Duration == 0 {
			e.Duration = durs[items[i].ID]
		}
		items[i].Compat = &e
	}
	return items
}

// RecordCompat clasifica el log de un apply y guarda el estado. Un log vacío
// no borra un estado previo: el motor todavía no escribió nada.
func RecordCompat(id, output string) (CompatEntry, error) {
	dir, err := StateDir()
	if err != nil {
		return CompatEntry{}, err
	}
	state := CompatUnknown
	if b, err := os.ReadFile(logPath(dir, output)); err == nil {
		state = ClassifyLog(string(b))
	}
	e := CompatFor(id)
	if state != CompatUnknown || e.State == "" {
		e.State = state
	}
	if err := SetCompat(id, e); err != nil {
		return e, err
	}
	return e, nil
}

// probeDurationMeta es el seam de los tests: por defecto usa ffprobe.
var probeDurationMeta = Probe

// CompatMaxDuration es el tope de la duración de un clip de compatibilidad:
// 600 s, el mismo límite que acepta `--duration`. Un preview de una hora
// pedía un clip de una hora (cientos de GB de frames en /tmp).
const CompatMaxDuration = 600

// ProbeDuration devuelve la duración del preview redondeada hacia arriba, o
// 30 s si no hay preview o ffprobe no la puede leer. El tope de 600 s evita
// el clip de una hora que un preview largo pedía.
func ProbeDuration(ctx context.Context, preview string) float64 {
	if strings.TrimSpace(preview) == "" {
		return CompatFallbackDuration
	}
	ctx, cancel := context.WithTimeout(ctx, 15*time.Second)
	defer cancel()
	m, err := probeDurationMeta(ctx, preview)
	if err != nil || m.Duration <= 0 {
		return CompatFallbackDuration
	}
	d := math.Ceil(m.Duration)
	if d > CompatMaxDuration {
		return CompatMaxDuration
	}
	return d
}

// compatLockPath es el lock por id, junto al índice.
func compatLockPath(id string) (string, error) {
	if !validCompatID(id) {
		return "", fmt.Errorf("id de compatibilidad inválido: %q", id)
	}
	path, err := CompatIndexPath()
	if err != nil {
		return "", err
	}
	return filepath.Join(filepath.Dir(path), "compat-"+id+".lock"), nil
}

// compatLockPID lee el pid del lock; 0 si no se puede.
func compatLockPID(path string) int {
	b, err := os.ReadFile(path)
	if err != nil {
		return 0
	}
	pid, err := strconv.Atoi(strings.TrimSpace(string(b)))
	if err != nil {
		return 0
	}
	return pid
}

// lockVacio dice que el lock existe pero no tiene pid legible: o lo está
// creando otro proceso ahora mismo o quedó de una corrida vieja. No se
// borra nunca por ser "stale": un lock recién creado se respeta.
func lockVacio(path string) bool {
	fi, err := os.Stat(path)
	if err != nil {
		return false
	}
	return fi.Size() == 0
}

// createLock publica el lock con su contenido (el pid) de una sola vez: el
// contenido va primero a un temporal y el enlace al destino es atómico
// (link falla con EEXIST si el destino ya existe). Con O_EXCL y un Fprintf
// después había una ventana en la que el lock existía vacío y otro proceso
// lo tomaba por stale: dos conversiones a la vez.
//
// Devuelve true si este proceso tomó el lock.
func createLock(path string) (bool, error) {
	dir := filepath.Dir(path)
	if err := os.MkdirAll(dir, 0o755); err != nil {
		return false, fmt.Errorf("crear %s: %w", dir, err)
	}
	tmp, err := os.CreateTemp(dir, ".lock-*")
	if err != nil {
		return false, fmt.Errorf("crear el temporal del lock: %w", err)
	}
	name := tmp.Name()
	if _, err := tmp.WriteString(strconv.Itoa(os.Getpid()) + "\n"); err != nil {
		tmp.Close()
		os.Remove(name)
		return false, fmt.Errorf("escribir el lock: %w", err)
	}
	if err := tmp.Close(); err != nil {
		os.Remove(name)
		return false, fmt.Errorf("cerrar el lock: %w", err)
	}
	if err := os.Chmod(name, 0o644); err != nil {
		os.Remove(name)
		return false, fmt.Errorf("permisos del lock: %w", err)
	}
	if err := os.Link(name, path); err != nil {
		os.Remove(name)
		if errors.Is(err, os.ErrExist) {
			return false, nil
		}
		return false, fmt.Errorf("publicar el lock %s: %w", path, err)
	}
	os.Remove(name)
	return true, nil
}

// CompatConverting dice si hay una conversión viva para el id.
func CompatConverting(id string) bool {
	path, err := compatLockPath(id)
	if err != nil {
		return false
	}
	pid := compatLockPID(path)
	return pid > 0 && pidAlive(pid)
}

// CompatLock es el lock por id de una conversión.
type CompatLock struct {
	path string
}

// Lock toma el lock del id. Un lock con pid muerto es stale: se borra y se
// reintenta una vez. Un lock sin pid (recién creado) NO se borra: se trata
// como conversión en curso.
func Lock(id string) (*CompatLock, error) {
	path, err := compatLockPath(id)
	if err != nil {
		return nil, err
	}
	for intento := 0; intento < 2; intento++ {
		tomado, err := createLock(path)
		if err != nil {
			return nil, fmt.Errorf("tomar el lock de %s: %w", id, err)
		}
		if tomado {
			return &CompatLock{path: path}, nil
		}
		pid := compatLockPID(path)
		if pid > 0 && pidAlive(pid) {
			return nil, fmt.Errorf("ya hay una conversión en curso para %s (pid %d)", id, pid)
		}
		if pid == 0 {
			// Sin pid legible: el lock se está creando o quedó de una corrida
			// vieja. No se borra: podría ser una conversión viva.
			return nil, fmt.Errorf("ya hay una conversión en curso para %s (lock en curso)", id)
		}
		// pid muerto: stale, se puede tomar.
		_ = os.Remove(path)
	}
	return nil, fmt.Errorf("no pude tomar el lock de %s", id)
}

// Unlock suelta el lock de la conversión.
func (l *CompatLock) Unlock() {
	if l == nil || l.path == "" {
		return
	}
	_ = os.Remove(l.path)
}

// compatSource identifica la fuente por scene.pkg (o project.json como
// respaldo). Sin archivo devuelve una fuente vacía y nada es fresh.
func compatSource(dir string) CompatSource {
	for _, name := range []string{"scene.pkg", "project.json"} {
		path := filepath.Join(dir, name)
		if st, err := os.Stat(path); err == nil && !st.IsDir() {
			return CompatSource{File: name, Size: st.Size(), MTime: st.ModTime().Unix()}
		}
	}
	return CompatSource{}
}

// LoadCompatSidecar lee el sidecar de un id.
func LoadCompatSidecar(id string) (CompatSidecar, error) {
	path, err := CompatSidecarPath(id)
	if err != nil {
		return CompatSidecar{}, err
	}
	var sc CompatSidecar
	b, err := os.ReadFile(path)
	if err != nil {
		return sc, fmt.Errorf("leer el sidecar %s: %w", path, err)
	}
	if err := json.Unmarshal(b, &sc); err != nil {
		return sc, fmt.Errorf("parsear el sidecar %s: %w", path, err)
	}
	return sc, nil
}

// SaveCompatSidecar escribe el sidecar de forma atómica.
func SaveCompatSidecar(id string, sc CompatSidecar) error {
	path, err := CompatSidecarPath(id)
	if err != nil {
		return err
	}
	b, err := json.MarshalIndent(sc, "", "  ")
	if err != nil {
		return fmt.Errorf("serializar el sidecar: %w", err)
	}
	b = append(b, '\n')
	if err := os.MkdirAll(filepath.Dir(path), 0o755); err != nil {
		return fmt.Errorf("crear %s: %w", filepath.Dir(path), err)
	}
	tmp, err := os.CreateTemp(filepath.Dir(path), ".sidecar-*.json")
	if err != nil {
		return fmt.Errorf("crear temporal del sidecar: %w", err)
	}
	name := tmp.Name()
	cleanup := func() { tmp.Close(); os.Remove(name) }
	if _, err := tmp.Write(b); err != nil {
		cleanup()
		return fmt.Errorf("escribir el sidecar: %w", err)
	}
	if err := tmp.Close(); err != nil {
		os.Remove(name)
		return fmt.Errorf("cerrar el sidecar: %w", err)
	}
	if err := os.Chmod(name, 0o644); err != nil {
		os.Remove(name)
		return fmt.Errorf("permisos del sidecar: %w", err)
	}
	if err := os.Rename(name, path); err != nil {
		os.Remove(name)
		return fmt.Errorf("renombrar el sidecar a %s: %w", path, err)
	}
	return nil
}

// CompatStatusFor arma el estado de compatibilidad de un id.
func CompatStatusFor(id string) (CompatStatus, error) {
	videoPath, err := CompatPath(id)
	if err != nil {
		return CompatStatus{}, err
	}
	e := CompatFor(id)
	st := CompatStatus{ID: id, State: e.State, Video: e.Video, Converting: CompatConverting(id) || CompatGlobalConverting()}
	if st.Video == "" {
		if _, err := os.Stat(videoPath); err == nil {
			st.Video = videoPath
		}
	}
	if st.Video != "" {
		if _, err := os.Stat(st.Video); err == nil {
			st.Exists = true
		}
	}
	if sc, err := LoadCompatSidecar(id); err == nil {
		st.Sidecar = &sc
		st.Fresh = st.Exists && sc.Source == compatSourceForID(id)
	}
	return st, nil
}

// compatSourceForID busca el directorio del item para comparar el sidecar.
func compatSourceForID(id string) CompatSource {
	root, err := DefaultRoot()
	if err != nil {
		return CompatSource{}
	}
	return compatSource(filepath.Join(root, id))
}

// compatFresh dice si el MP4 existe y el sidecar lo describe: la fuente
// coincide y el sidecar es POSTERIOR al MP4.
//
// El orden importa: Convert publica el MP4 con un rename y recién después
// escribe el sidecar. Un corte entre las dos cosas deja un MP4 nuevo con el
// sidecar de la conversión anterior: con sólo comparar la fuente, `compat
// status` decía "fresco" y el front reproducía un clip que el sidecar no
// describe. Con la mtime del sidecar, ese MP4 no es fresco y se reconvierte.
func compatFresh(id string, videoPath string) bool {
	st, err := os.Stat(videoPath)
	if err != nil || st.IsDir() || st.Size() == 0 {
		return false
	}
	sc, err := LoadCompatSidecar(id)
	if err != nil {
		return false
	}
	src := compatSourceForID(id)
	if src.Size == 0 || sc.Source != src {
		return false
	}
	scPath, err := CompatSidecarPath(id)
	if err != nil {
		return false
	}
	scInfo, err := os.Stat(scPath)
	if err != nil {
		return false
	}
	return !scInfo.ModTime().Before(st.ModTime())
}

// CompatVideoFresh devuelve el MP4 de compatibilidad de un id si existe y el
// sidecar coincide con la fuente actual.
func CompatVideoFresh(id string) (string, bool) {
	path, err := CompatPath(id)
	if err != nil {
		return "", false
	}
	if !compatFresh(id, path) {
		return "", false
	}
	return path, true
}

// CompatEnsure garantiza el MP4 de un id: usa la caché si está fresca y
// convierte si no. Es sincrónico y toma el lock por id de Convert.
func CompatEnsure(ctx context.Context, id string) (string, error) {
	if path, ok := CompatVideoFresh(id); ok {
		return path, nil
	}
	item, err := ItemForID(id)
	if err != nil {
		return "", fmt.Errorf("resolver la escena %s: %w", id, err)
	}
	// LockWait -1: apply no espera por el lock global. Si hay otra
	// conversión en curso, el error cae al motor en vez de colgar el panel.
	res, err := Convert(ctx, item, ConvertOptions{LockWait: -1})
	if err != nil {
		return "", err
	}
	if res.Video == "" {
		return "", fmt.Errorf("la conversión de %s no devolvió un MP4", id)
	}
	return res.Video, nil
}

// compatEnsure es el seam de apply: los tests lo reemplazan para no lanzar
// Xvfb ni el motor.
var compatEnsure = CompatEnsure

// resolveMpv decide si una escena va por mpvpaper. Con auto sólo entra si el
// índice la marca partial/unsupported (apply automático); con force (--kind
// mpv) convierte aunque el índice no la haya clasificado. Devuelve ok=false y
// la nota del fallo para que apply caiga al motor.
func resolveMpv(ctx context.Context, id string, force bool) (video, notice string, ok bool) {
	if !validCompatID(id) {
		return "", "", false
	}
	if !force {
		e := CompatFor(id)
		if e.State != CompatPartial && e.State != CompatUnsupported {
			return "", "", false
		}
	}
	if path, fresh := CompatVideoFresh(id); fresh {
		return path, "", true
	}
	if ctx == nil {
		ctx = context.Background()
	}
	path, err := compatEnsure(ctx, id)
	if err != nil {
		return "", fmt.Sprintf("compat de %s: %v", id, err), false
	}
	return path, "", true
}

// ConvertOptions configura una conversión de compatibilidad.
type ConvertOptions struct {
	Duration int
	Force    bool
	// LockWait pide esperar por el lock global de conversión. 0 usa el
	// plazo por defecto; negativo no espera y falla con "conversión en
	// curso" al instante.
	LockWait time.Duration
}

// lockWait traduce el LockWait de las opciones al plazo del lock global.
func (o ConvertOptions) lockWait() time.Duration {
	if o.LockWait == 0 {
		return compatGlobalWait
	}
	if o.LockWait < 0 {
		return 0
	}
	return o.LockWait
}

// ConvertResult es el resultado de una conversión.
type ConvertResult struct {
	ID       string  `json:"id"`
	Video    string  `json:"video"`
	State    string  `json:"state"`
	Duration float64 `json:"duration"`
	Bytes    int64   `json:"size_bytes"`
	Elapsed  float64 `json:"elapsed_s"`
	Skipped  bool    `json:"skipped"`
	// Método de captura y frames reales del clip (nuevos, no rompen el contrato).
	Method       string  `json:"method,omitempty"`
	FPS          float64 `json:"fps,omitempty"`
	Frames       int     `json:"frames,omitempty"`
	FramesUnique int     `json:"frames_unicos,omitempty"`
	VideoFrames  int     `json:"video_frames,omitempty"`
}

// Convert renderiza la escena en Xvfb y la graba a MP4. Escribe a .tmp y
// publica con rename: nunca queda un MP4 a medias.
func Convert(ctx context.Context, item Item, opts ConvertOptions) (ConvertResult, error) {
	start := time.Now()
	res := ConvertResult{ID: item.ID}
	if !validCompatID(item.ID) {
		return res, fmt.Errorf("id de compatibilidad inválido: %q", item.ID)
	}
	videoPath, err := CompatPath(item.ID)
	if err != nil {
		return res, err
	}
	duration := opts.Duration
	if duration <= 0 {
		duration = int(ProbeDuration(ctx, item.Preview))
	}
	if duration <= 0 {
		duration = CompatFallbackDuration
	}
	if !opts.Force && compatFresh(item.ID, videoPath) {
		res.Video = videoPath
		res.State = CompatFor(item.ID).State
		res.Skipped = true
		res.Elapsed = time.Since(start).Seconds()
		if st, err := os.Stat(videoPath); err == nil {
			res.Bytes = st.Size()
		}
		if sc, err := LoadCompatSidecar(item.ID); err == nil {
			res.Duration = sc.Duration
			res.Method, res.FPS, res.Frames = sc.Method, float64(sc.FPS), sc.Frames
		}
		return res, nil
	}

	if err := os.MkdirAll(filepath.Dir(videoPath), 0o755); err != nil {
		return res, fmt.Errorf("crear %s: %w", filepath.Dir(videoPath), err)
	}
	// Lock global: una sola conversión a la vez, aunque sean ids distintos.
	// Cada conversión levanta compositor y motor: dos a la vez se pelean por
	// la GPU y dejan huérfanos.
	global, err := LockGlobal(opts.lockWait())
	if err != nil {
		return res, err
	}
	defer global.Unlock()
	// Reaper: con el lock global tomado no hay otra conversión viva, así que
	// lo que quede en el pidfile global es de una conversión huérfana.
	if _, err := ReapCompatOrphans(); err != nil {
		return res, fmt.Errorf("reaper de compatibilidad: %w", err)
	}
	defer clearCompatGroups()
	lock, err := Lock(item.ID)
	if err != nil {
		return res, err
	}
	defer lock.Unlock()
	// Otro proceso pudo convertir mientras esperábamos el lock.
	if !opts.Force && compatFresh(item.ID, videoPath) {
		res.Video = videoPath
		res.State = CompatFor(item.ID).State
		res.Skipped = true
		res.Elapsed = time.Since(start).Seconds()
		if st, err := os.Stat(videoPath); err == nil {
			res.Bytes = st.Size()
		}
		if sc, err := LoadCompatSidecar(item.ID); err == nil {
			res.Duration = sc.Duration
			res.Method, res.FPS, res.Frames = sc.Method, float64(sc.FPS), sc.Frames
		}
		return res, nil
	}

	ffmpeg, err := Locate()
	if err != nil {
		return res, err
	}
	enginePath, err := exec.LookPath(EngineBin)
	if err != nil {
		return res, fmt.Errorf("no encontré %s en el PATH: %w", EngineBin, err)
	}
	ctx, cancel := context.WithTimeout(ctx, time.Duration(duration+int(math.Ceil(compatLoopFade)))*time.Second+compatFfmpegExtra)
	defer cancel()

	// Render: Wayland headless si hay sesión con salida HEADLESS-*; si no, Xvfb.
	tmp := videoPath + ".tmp"
	_ = os.Remove(tmp)
	// Se graba un segundo demás: el loop empieza ahí, ya asentado, y el
	// fundido del final cae sobre esos frames propios (patrón de wp2video).
	info, err := renderClip(ctx, item, duration+int(math.Ceil(compatLoopFade)), tmp, ffmpeg.Path, enginePath)
	if err != nil {
		_ = os.Remove(tmp)
		return res, err
	}
	if info.Method != MethodXvfb {
		// Sin crossfade el clip sigue siendo válido: se notaría el loop, no se rompe.
		_ = loopCrossfade(ctx, ffmpeg.Path, tmp, float64(duration))
	}
	meta, err := Probe(ctx, tmp)
	if err != nil {
		_ = os.Remove(tmp)
		return res, fmt.Errorf("probar el MP4 generado: %w", err)
	}
	// Los frames capturados pueden repetir el mismo cuadro: se cuentan los
	// hashes distintos con framemd5 para no vender 121 frames de una imagen.
	// El error no se ignora: un clip congelado se reporta, no se disimula con
	// frames_unicos=0 (fix 4). Se cuenta sobre el temporal: si falla, no se
	// publica ningún MP4.
	videoFrames, uniq, err := frameStats(ctx, ffmpeg.Path, tmp)
	if err != nil {
		_ = os.Remove(tmp)
		return res, fmt.Errorf("contar los frames de %s: %w", tmp, err)
	}
	if err := os.Rename(tmp, videoPath); err != nil {
		_ = os.Remove(tmp)
		return res, fmt.Errorf("publicar %s: %w", videoPath, err)
	}

	src := compatSource(item.Dir)
	state := ClassifyLog(readFileString(filepath.Join(mustStateDir(), "compat-"+item.ID+".engine.log")))
	if state == CompatUnknown {
		state = CompatFull
	}
	// Una escena servida por MP4 queda partial aunque el log esté limpio: el
	// índice describe cómo se sirve, y el front pinta el borde con eso.
	if item.Type == "scene" {
		state = CompatPartial
	}
	sc := CompatSidecar{
		Version:      CompatVersion,
		ID:           item.ID,
		Title:        item.Title,
		Source:       src,
		Engine:       engineVersion(enginePath),
		Duration:     meta.Duration,
		FPS:          fpsRedondeado(info.FPS),
		Width:        meta.Width,
		Height:       meta.Height,
		Codec:        meta.Codec,
		Created:      time.Now().UTC(),
		Method:       info.Method,
		Output:       info.Output,
		Frames:       info.Frames,
		FramesUnique: uniq,
		VideoFrames:  videoFrames,
	}
	if err := SaveCompatSidecar(item.ID, sc); err != nil {
		return res, err
	}
	prev := CompatFor(item.ID)
	if prev.State == CompatPartial && state == CompatFull {
		// Un log limpio en el render no borra la clasificación del apply.
		state = CompatPartial
	}
	if err := SetCompat(item.ID, CompatEntry{State: state, Video: videoPath}); err != nil {
		return res, err
	}

	res.Video = videoPath
	res.State = state
	res.Duration = meta.Duration
	res.Elapsed = time.Since(start).Seconds()
	res.Method = info.Method
	res.FPS = float64(fpsRedondeado(info.FPS))
	res.Frames = info.Frames
	res.FramesUnique = uniq
	res.VideoFrames = videoFrames
	if st, err := os.Stat(videoPath); err == nil {
		res.Bytes = st.Size()
	}
	return res, nil
}

// Un loop de la duración del preview corta el movimiento en seco; un fundido
// de 0.8 s entre el final y el inicio disimula el salto sin cambiar la duración.
const compatLoopFade = 0.8

// loopCrossfade deja un clip de `duration` segundos que empieza tras el fundido
// (material ya asentado) y termina en el mismo frame con el que empieza.
func loopCrossfade(ctx context.Context, ffmpegPath, path string, duration float64) error {
	meta, err := Probe(ctx, path)
	if err != nil {
		return err
	}
	if meta.Duration < duration+compatLoopFade {
		return nil
	}
	out := path + ".loop"
	if err := RunGuarded(ctx, ffmpegPath, loopCrossfadeArgs(path, out, duration)...); err != nil {
		_ = os.Remove(out)
		return err
	}
	return os.Rename(out, path)
}

// loopCrossfadeArgs funde el final con los 0.8 s previos al arranque: el último
// frame queda pegado al primero y el loop no tiene salto.
func loopCrossfadeArgs(in, out string, duration float64) []string {
	offset := duration - compatLoopFade
	fc := fmt.Sprintf("[0:v]split=2[a][b];[a]trim=start=%g:duration=%g,setpts=PTS-STARTPTS[m];[b]trim=start=0:duration=%g,setpts=PTS-STARTPTS[h];[m][h]xfade=transition=fade:duration=%g:offset=%g[out]",
		compatLoopFade, duration, compatLoopFade, compatLoopFade, offset)
	return []string{
		"-y", "-nostdin",
		"-i", in,
		"-filter_complex", fc,
		"-map", "[out]",
		"-c:v", "libx264",
		"-preset", "medium",
		"-crf", "18",
		"-pix_fmt", "yuv420p",
		"-movflags", "+faststart",
		"-f", "mp4",
		out,
	}
}

// renderClip elige el renderer: compositor headless propio, una sesión Wayland
// headless ya viva y, si no hay nada, Xvfb.
func renderClip(ctx context.Context, item Item, duration int, tmp, ffmpegPath, enginePath string) (renderInfo, error) {
	if t, stop, ok := privateHeadless(ctx, item.ID); ok {
		defer stop()
		return renderWayland(ctx, item, t, duration, tmp, ffmpegPath, enginePath)
	}
	if t, ok := pickHeadless(ctx); ok {
		return renderWayland(ctx, item, t, duration, tmp, ffmpegPath, enginePath)
	}
	return renderXvfb(ctx, item, duration, tmp, ffmpegPath, enginePath)
}

// renderXvfb graba el root de una Xvfb con x11grab. Sin sesión headless es el
// único camino, pero el motor no repinta en Xvfb y el clip sale casi quieto.
func renderXvfb(ctx context.Context, item Item, duration int, tmp, ffmpegPath, enginePath string) (renderInfo, error) {
	info := renderInfo{Method: MethodXvfb, Output: "screen", FPS: CompatFPS, Frames: duration * CompatFPS}
	xvfbPath, err := exec.LookPath("Xvfb")
	if err != nil {
		return info, fmt.Errorf("no encontré Xvfb en el PATH: %w", err)
	}
	display, err := freeDisplay()
	if err != nil {
		return info, err
	}
	xvfbLog, err := compatLog(item.ID, "xvfb")
	if err != nil {
		return info, err
	}
	defer xvfbLog.Close()
	xvfb := exec.Command(xvfbPath, xvfbArgs(display)...)
	xvfb.Stdout = xvfbLog
	xvfb.Stderr = xvfbLog
	xvfb.SysProcAttr = &syscall.SysProcAttr{Setsid: true}
	xproc, err := startGuarded(xvfb)
	if err != nil {
		return info, fmt.Errorf("lanzar Xvfb %s: %w", display, err)
	}
	defer xproc.stop()
	recordCompatGroup(xproc.pid(), item.ID)
	if err := waitDisplay(display, 5*time.Second); err != nil {
		return info, err
	}

	engineLog, err := compatLog(item.ID, "engine")
	if err != nil {
		return info, err
	}
	defer engineLog.Close()
	engine := exec.Command(enginePath, compatEngineArgs(item.ID)...)
	engine.Env = compatEnv(display)
	engine.Stdout = engineLog
	engine.Stderr = engineLog
	engine.SysProcAttr = &syscall.SysProcAttr{Setsid: true}
	eproc, err := startGuarded(engine)
	if err != nil {
		return info, fmt.Errorf("lanzar %s: %w", EngineBin, err)
	}
	defer eproc.stop()
	recordCompatGroup(eproc.pid(), item.ID)
	// El motor tarda en crear el contexto: sin la espera el clip sale negro.
	if err := waitRender(ctx, ffmpegPath, display, eproc.pid(), item.ID); err != nil {
		return info, err
	}
	if err := RunGuarded(ctx, ffmpegPath, compatFfmpegArgs(display, duration, tmp)...); err != nil {
		return info, err
	}
	// Se cortan losiblings antes del rename: nadie sigue escribiendo el tmp.
	eproc.stop()
	xproc.stop()
	return info, nil
}

// compatArgs son puras para poder testearlas sin Xvfb ni motor.

// xvfbArgs arma el argv de Xvfb para un display libre.
func xvfbArgs(display string) []string {
	return []string{display, "-screen", "0", fmt.Sprintf("%dx%dx24", CompatWidth, CompatHeight), "-nolisten", "tcp"}
}

// compatEngineArgs arma el argv del motor dentro de la Xvfb.
func compatEngineArgs(id string) []string { return compatEngineArgsOn(id, "screen") }

// compatEngineArgsOn arma el argv del motor sobre un output concreto: "screen"
// en la Xvfb, HEADLESS-* en la sesión Wayland.
func compatEngineArgsOn(id, output string) []string {
	return []string{
		"--screen-root", output,
		"--bg", id,
		"--fps", strconv.Itoa(CompatFPS),
		"--silent", "--disable-mouse", "--disable-parallax", "--disable-particles",
		"--no-audio-processing", "--noautomute",
	}
}

// compatFfmpegArgs arma el argv de ffmpeg para capturar el root de Xvfb.
func compatFfmpegArgs(display string, duration int, out string) []string {
	return []string{
		"-y", "-nostdin",
		"-f", "x11grab",
		"-video_size", fmt.Sprintf("%dx%d", CompatWidth, CompatHeight),
		"-framerate", strconv.Itoa(CompatFPS),
		"-i", display + ".0",
		// Frames fijos en vez de -t: x11grab pierde frames al arrancar y el
		// clip salía más corto que la duración pedida.
		"-frames:v", strconv.Itoa(duration * CompatFPS),
		// CFR: x11grab entrega timestamps variables y llvmpipe no llega a 30
		// fps; sin -r el MP4 sale a ~10 fps y el loop se ve a saltos.
		"-r", strconv.Itoa(CompatFPS),
		"-c:v", "libx264",
		"-preset", "veryfast",
		"-crf", "20",
		"-pix_fmt", "yuv420p",
		"-movflags", "+faststart",
		"-f", "mp4",
		out,
	}
}

// compatProbeArgs pide un cuadro chico en gris para medir si el motor pintó.
func compatProbeArgs(display string) []string {
	return []string{
		"-v", "error",
		"-f", "x11grab",
		"-video_size", fmt.Sprintf("%dx%d", CompatWidth, CompatHeight),
		"-framerate", "1",
		"-i", display + ".0",
		"-frames:v", "1",
		"-vf", "scale=96:54,format=gray",
		"-f", "rawvideo",
		"-",
	}
}

// lumaMedia es el promedio de los bytes de un cuadro gris: sobre el negro da
// ~0 y con la escena pintada sube (medido: 4,5 negro contra 47 escena).
func lumaMedia(b []byte) float64 {
	if len(b) == 0 {
		return 0
	}
	var sum int
	for _, v := range b {
		sum += int(v)
	}
	return float64(sum) / float64(len(b))
}

// waitRender espera a que el root de la Xvfb tenga contenido. Un cuadro negro
// es el motor todavía compilando el contexto; se graba igual al vencer el
// plazo para no bloquear una escena oscura legítima.
func waitRender(ctx context.Context, ffmpegPath, display string, pid int, id string) error {
	deadline := time.Now().Add(compatRenderTimeout)
	for time.Now().Before(deadline) {
		if pid > 0 && !pidAlive(pid) {
			return fmt.Errorf("%s murió al arrancar: %s", EngineBin, lastLogLineFor(id, "engine"))
		}
		probeCtx, cancel := context.WithTimeout(ctx, 3*time.Second)
		out, err := runCapture(probeCtx, ffmpegPath, compatProbeArgs(display)...)
		cancel()
		if err == nil && lumaMedia(out) >= compatLumaMin {
			return nil
		}
		time.Sleep(400 * time.Millisecond)
	}
	return nil
}

// compatEnv arma el entorno del motor: X11 puro sobre la Xvfb, sin Wayland.
func compatEnv(display string) []string {
	drop := map[string]bool{
		"DISPLAY": true, "WAYLAND_DISPLAY": true, "XDG_SESSION_TYPE": true,
		"LIBGL_ALWAYS_SOFTWARE": true,
	}
	env := make([]string, 0, len(os.Environ())+4)
	for _, kv := range os.Environ() {
		if k, _, ok := strings.Cut(kv, "="); ok && drop[k] {
			continue
		}
		env = append(env, kv)
	}
	return append(env,
		"DISPLAY="+display,
		"XDG_SESSION_TYPE=x11",
		"LIBGL_ALWAYS_SOFTWARE=1",
	)
}

// freeDisplay busca el primer display :90-:99 sin lock ni socket.
func freeDisplay() (string, error) {
	for n := 90; n <= 99; n++ {
		display := ":" + strconv.Itoa(n)
		if _, err := os.Stat(fmt.Sprintf("/tmp/.X%d-lock", n)); err == nil {
			continue
		}
		if _, err := os.Stat(fmt.Sprintf("/tmp/.X11-unix/X%d", n)); err == nil {
			continue
		}
		return display, nil
	}
	return "", fmt.Errorf("no hay un display libre entre :90 y :99")
}

// waitDisplay espera el socket del display virtual.
func waitDisplay(display string, timeout time.Duration) error {
	socket := "/tmp/.X11-unix/X" + strings.TrimPrefix(display, ":")
	deadline := time.Now().Add(timeout)
	for time.Now().Before(deadline) {
		if _, err := os.Stat(socket); err == nil {
			return nil
		}
		time.Sleep(50 * time.Millisecond)
	}
	return fmt.Errorf("Xvfb %s no abrió el socket %s", display, socket)
}

// compatLog abre el log de la Xvfb o del motor de una conversión.
func compatLog(id, kind string) (*os.File, error) {
	dir, err := mustStateDirErr()
	if err != nil {
		return nil, err
	}
	path := filepath.Join(dir, "compat-"+id+"."+kind+".log")
	f, err := os.OpenFile(path, os.O_CREATE|os.O_WRONLY|os.O_TRUNC|syscall.O_NOFOLLOW, 0o644)
	if err != nil {
		return nil, fmt.Errorf("abrir el log %s: %w", path, err)
	}
	return f, nil
}

// lastLogLineFor devuelve la última línea del log de una conversión.
func lastLogLineFor(id, kind string) string {
	dir, err := mustStateDirErr()
	if err != nil {
		return ""
	}
	return lastLogLine(filepath.Join(dir, "compat-"+id+"."+kind+".log"))
}

// mustStateDir/mustStateDirErr comparten la resolución del estado.
func mustStateDirErr() (string, error) { return StateDir() }

func mustStateDir() string {
	dir, err := StateDir()
	if err != nil {
		return ""
	}
	return dir
}

func readFileString(path string) string {
	if path == "" {
		return ""
	}
	b, err := os.ReadFile(path)
	if err != nil {
		return ""
	}
	return string(b)
}

// engineVersion identifica al motor. El binario no reporta versión (cualquier
// flag termina en "At least one background ID"), así que se usa la huella del
// archivo: el sidecar sirve para saber con qué binario se grabó.
func engineVersion(path string) string {
	ctx, cancel := context.WithTimeout(context.Background(), 3*time.Second)
	defer cancel()
	if out, err := runCapture(ctx, path, "--version"); err == nil {
		if v := strings.TrimSpace(tailLines(string(out), 1)); v != "" {
			return v
		}
	}
	return fileFingerprint(path)
}

// fileFingerprint es el sha256 del binario en 12 hex, con prefijo.
func fileFingerprint(path string) string {
	f, err := os.Open(path)
	if err != nil {
		return ""
	}
	defer f.Close()
	h := sha256.New()
	if _, err := io.Copy(h, f); err != nil {
		return ""
	}
	return "sha256:" + hex.EncodeToString(h.Sum(nil))[:12]
}

// CleanCompat borra el MP4 y el sidecar de un id y lo saca del índice.
func CleanCompat(id string) ([]string, error) {
	videoPath, err := CompatPath(id)
	if err != nil {
		return nil, err
	}
	sidecarPath, err := CompatSidecarPath(id)
	if err != nil {
		return nil, err
	}
	removed := make([]string, 0, 2)
	for _, path := range []string{videoPath, sidecarPath} {
		if err := os.Remove(path); err == nil {
			removed = append(removed, path)
		} else if !errors.Is(err, os.ErrNotExist) {
			return removed, fmt.Errorf("borrar %s: %w", path, err)
		}
	}
	indexPath, err := CompatIndexPath()
	if err != nil {
		return removed, err
	}
	idx := LoadCompatIndex(indexPath)
	if _, ok := idx.Entries[id]; ok {
		delete(idx.Entries, id)
		if err := SaveCompatIndex(indexPath, idx); err != nil {
			return removed, err
		}
	}
	return removed, nil
}

// CleanCompatOrphans borra los MP4 cuyo id ya no está en keep.
func CleanCompatOrphans(keep map[string]bool) ([]string, error) {
	dir, err := CompatDir()
	if err != nil {
		return nil, err
	}
	entries, err := os.ReadDir(dir)
	if err != nil {
		if errors.Is(err, os.ErrNotExist) {
			return []string{}, nil
		}
		return nil, fmt.Errorf("leer %s: %w", dir, err)
	}
	removed := make([]string, 0)
	for _, e := range entries {
		if e.IsDir() || !strings.HasSuffix(e.Name(), ".mp4") {
			continue
		}
		id := strings.TrimSuffix(e.Name(), ".mp4")
		if !validCompatID(id) || keep[id] {
			continue
		}
		paths, err := CleanCompat(id)
		if err != nil {
			return removed, err
		}
		removed = append(removed, paths...)
	}
	return removed, nil
}

// frameStats cuenta los frames totales y los hashes distintos del clip con
// framemd5: dos frames capturados iguales no son animación.
func frameStats(ctx context.Context, ffmpegPath, path string) (int, int, error) {
	cmd := exec.CommandContext(ctx, ffmpegPath, "-v", "error", "-i", path, "-f", "framemd5", "-")
	var stderr bytes.Buffer
	cmd.Stderr = &stderr
	out, err := cmd.Output()
	if err != nil {
		return 0, 0, fmt.Errorf("framemd5: %w: %s", err, strings.TrimSpace(stderr.String()))
	}
	total, unicos := parseFramemd5(out)
	return total, unicos, nil
}

// parseFramemd5 lee la salida de framemd5 y devuelve (total, hashes distintos).
func parseFramemd5(out []byte) (int, int) {
	total := 0
	seen := make(map[string]struct{})
	for _, line := range strings.Split(string(out), "\n") {
		line = strings.TrimSpace(line)
		if line == "" || strings.HasPrefix(line, "#") {
			continue
		}
		fields := strings.Split(line, ",")
		if len(fields) < 2 {
			continue
		}
		total++
		seen[strings.TrimSpace(fields[len(fields)-1])] = struct{}{}
	}
	return total, len(seen)
}
