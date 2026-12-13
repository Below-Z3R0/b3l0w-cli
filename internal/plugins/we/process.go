package we

// Este archivo es el port a Go del manejo de procesos del plugin de Noctalia:
// opciones del motor, argv, estado en disco, lock, Apply/Stop/Sweep/Status.
// El paquete no imprime: los errores y los errores con la cola del log vuelven
// al llamador.

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"math"
	"os"
	"os/exec"
	"path/filepath"
	"sort"
	"strconv"
	"strings"
	"syscall"
	"time"
)

// Nombres de los binarios externos y de los modos de `we apply`.
const (
	EngineBin  = "linux-wallpaperengine"
	VideoBin   = "mpvpaper"
	KindEngine = "engine"
	KindVideo  = "video"
	// KindMpv es una escena parcial servida por su MP4 de compatibilidad.
	KindMpv = "mpv"
)

// ApplyWaitDefault es la espera por defecto de `we apply` después de lanzar
// el binario. El motor tarda en revelar que la escena no carga (arranca, crea
// el contexto y muere segundos después), así que 400 ms reportaban `ok` para
// wallpapers que ya no estaban.
const ApplyWaitDefault = 1500 * time.Millisecond

// applyGrace es la espera efectiva; los tests la bajan con
// SetApplyGraceForTests para no dormir el default en cada caso.
var applyGrace = ApplyWaitDefault

// SetApplyGraceForTests reemplaza la espera de apply y devuelve la función que
// la restaura. En producción no se llama.
func SetApplyGraceForTests(d time.Duration) (restore func()) {
	prev := applyGrace
	applyGrace = d
	return func() { applyGrace = prev }
}

// Tiempos del ciclo de vida de un proceso.
const (
	// stopGrace y stopPoll: TERM, espera, KILL. El motor ignora SIGTERM, así
	// que el escalate no es opcional.
	stopGrace = 2 * time.Second
	stopPoll  = 50 * time.Millisecond
)

// FieldKind es el tipo de un campo de opciones del motor.
type FieldKind string

const (
	KindInt    FieldKind = "int"
	KindNumber FieldKind = "number"
	KindEnum   FieldKind = "enum"
	KindBool   FieldKind = "bool"
)

// Field describe una opción del motor: nombre en el request, tipo, flag del
// binario y rango. Es la única fuente de verdad, igual que FIELDS en Luau.
type Field struct {
	Key    string
	Kind   FieldKind
	Flag   string
	Values []string
	Min    float64
	Max    float64
	HasMin bool
	HasMax bool
}

// EngineFields es el port 1:1 de FIELDS de lib/engine.luau. El orden importa:
// dos spawns con las mismas opciones tienen que dar el mismo argv.
var EngineFields = []Field{
	{Key: "fps", Kind: KindInt, Flag: "--fps", Min: 1, Max: 240, HasMin: true, HasMax: true},
	{Key: "scaling", Kind: KindEnum, Flag: "--scaling", Values: []string{"default", "fill", "fit", "stretch"}},
	{Key: "clamp", Kind: KindEnum, Flag: "--clamp", Values: []string{"clamp", "border", "repeat"}},
	{Key: "layer", Kind: KindEnum, Flag: "--layer", Values: []string{"default", "background", "bottom", "top", "overlay"}},
	{Key: "volume", Kind: KindNumber, Flag: "--volume", Min: 0, Max: 100, HasMin: true, HasMax: true},
	{Key: "silent", Kind: KindBool, Flag: "--silent"},
	{Key: "disable_mouse", Kind: KindBool, Flag: "--disable-mouse"},
	{Key: "disable_parallax", Kind: KindBool, Flag: "--disable-parallax"},
	{Key: "disable_particles", Kind: KindBool, Flag: "--disable-particles"},
	{Key: "no_audio_processing", Kind: KindBool, Flag: "--no-audio-processing"},
	{Key: "no_fullscreen_pause", Kind: KindBool, Flag: "--no-fullscreen-pause"},
	{Key: "fullscreen_pause_only_active", Kind: KindBool, Flag: "--fullscreen-pause-only-active"},
	{Key: "noautomute", Kind: KindBool, Flag: "--noautomute"},
}

// skipValues son los valores que no emiten flag: `default` es "no lo toques".
var skipValues = map[string]bool{"default": true}

// argAlias son los nombres heredados que se aceptan al leer pero nunca llegan
// al argv: el plugin viejo llamaba `below` a la capa `bottom`.
var argAlias = map[string]string{"below": "bottom"}

// FieldByKey busca un campo por su key.
func FieldByKey(key string) (Field, bool) {
	for _, f := range EngineFields {
		if f.Key == key {
			return f, true
		}
	}
	return Field{}, false
}

// optNumber normaliza lo que sale de encoding/json (float64) y lo que puede
// llegar de un llamador Go (int, int64, json.Number).
func optNumber(v any) (float64, bool) {
	switch n := v.(type) {
	case float64:
		return n, true
	case float32:
		return float64(n), true
	case int:
		return float64(n), true
	case int64:
		return float64(n), true
	case json.Number:
		f, err := n.Float64()
		return f, err == nil
	}
	return 0, false
}

// ValidOpt dice si un valor sirve para un campo, con el rango y el alias.
func ValidOpt(key string, v any) bool {
	f, ok := FieldByKey(key)
	if !ok {
		return false
	}
	switch f.Kind {
	case KindBool:
		_, isBool := v.(bool)
		return isBool
	case KindInt, KindNumber:
		n, ok := optNumber(v)
		if !ok || math.IsNaN(n) || math.IsInf(n, 0) {
			return false
		}
		if f.Kind == KindInt && n != math.Trunc(n) {
			return false
		}
		if f.HasMin && n < f.Min {
			return false
		}
		if f.HasMax && n > f.Max {
			return false
		}
		return true
	case KindEnum:
		text, ok := v.(string)
		if !ok {
			return false
		}
		for _, allowed := range f.Values {
			if allowed == text || argAlias[text] == allowed {
				return true
			}
		}
		return false
	}
	return false
}

// numberText formatea un número sin decimales cuando es entero: el motor
// parsea `--fps` como entero y `30.0` no es lo mismo que `30`. Fuera del rango
// de int64 se usa la forma exponencial: `int64(n)` desbordaba en silencio y
// 1e21 viajaba como -9223372036854775808 (BUG-1).
func numberText(n float64) string {
	if n == math.Trunc(n) && math.Abs(n) < 9.22e18 {
		return strconv.FormatInt(int64(n), 10)
	}
	return strconv.FormatFloat(n, 'g', -1, 64)
}

// argvValue es el texto del argv de un valor ya validado. Un int sale entero
// por numberText: mismo texto para 30, sin el desborde de int64 (BUG-1).
func argvValue(f Field, v any) string {
	switch f.Kind {
	case KindInt:
		n, _ := optNumber(v)
		return numberText(n)
	case KindNumber:
		n, _ := optNumber(v)
		return numberText(n)
	}
	text, _ := v.(string)
	if alias, ok := argAlias[text]; ok {
		return alias
	}
	return text
}

// OptionsArgv traduce las opciones del motor a flags. Los valores inválidos se
// descartan y su key vuelve en warnings para que el CLI la muestre: un typo no
// puede llegar al binario.
func OptionsArgv(opts map[string]any) ([]string, []string) {
	argv := make([]string, 0, len(opts)*2)
	warnings := make([]string, 0)
	for _, f := range EngineFields {
		v, ok := opts[f.Key]
		if !ok || v == nil {
			continue
		}
		if f.Kind == KindBool {
			b, isBool := v.(bool)
			if !isBool {
				warnings = append(warnings, f.Key)
				continue
			}
			if b {
				argv = append(argv, f.Flag)
			}
			continue
		}
		if !ValidOpt(f.Key, v) {
			warnings = append(warnings, f.Key)
			continue
		}
		if f.Kind == KindEnum && skipValues[v.(string)] {
			continue
		}
		argv = append(argv, f.Flag, argvValue(f, v))
	}
	unknown := make([]string, 0)
	for key := range opts {
		if _, ok := FieldByKey(key); !ok {
			unknown = append(unknown, key)
		}
	}
	sort.Strings(unknown)
	warnings = append(warnings, unknown...)
	return argv, warnings
}

// PropertiesArgv arma `--set-property k=v` por cada propiedad del wallpaper,
// con las claves ordenadas. Bool va como 1/0 y un texto vacío se salta.
func PropertiesArgv(props map[string]any) []string {
	argv := make([]string, 0, len(props)*2)
	names := make([]string, 0, len(props))
	for name := range props {
		names = append(names, name)
	}
	sort.Strings(names)
	for _, name := range names {
		switch v := props[name].(type) {
		case bool:
			text := "0"
			if v {
				text = "1"
			}
			argv = append(argv, "--set-property", name+"="+text)
		case float64:
			argv = append(argv, "--set-property", name+"="+numberText(v))
		case int:
			argv = append(argv, "--set-property", name+"="+strconv.Itoa(v))
		case int64:
			argv = append(argv, "--set-property", name+"="+strconv.FormatInt(v, 10))
		case string:
			if v != "" {
				argv = append(argv, "--set-property", name+"="+v)
			}
		}
	}
	return argv
}

// EngineArgv arma el argv del motor sin el binario: salida, wallpaper,
// opciones globales y propiedades del proyecto.
func EngineArgv(output, id string, opts, props map[string]any) ([]string, []string) {
	flags, warnings := OptionsArgv(opts)
	argv := make([]string, 0, 4+len(flags))
	argv = append(argv, "--screen-root", output, "--bg", id)
	argv = append(argv, flags...)
	argv = append(argv, PropertiesArgv(props)...)
	return argv, warnings
}

// VideoOptions son las opciones de reproducción de mpvpaper.
type VideoOptions struct {
	Loop  bool
	Mute  bool
	Hwdec bool
	Extra string
}

// VideoArgv arma el argv de mpvpaper. Las opciones de mpv viajan como UN
// argumento después de -o, que es lo que el binario espera.
func VideoArgv(output, file string, v VideoOptions) []string {
	opts := make([]string, 0, 4)
	if v.Loop {
		opts = append(opts, "loop")
	}
	if v.Mute {
		opts = append(opts, "--no-audio")
	}
	if v.Hwdec {
		opts = append(opts, "--hwdec=auto-safe")
	}
	// Las comillas simples se sacan: el panel las usaba para el shell y acá
	// no hay shell que las interprete.
	extra := strings.TrimSpace(strings.ReplaceAll(v.Extra, "'", ""))
	if extra != "" {
		opts = append(opts, extra)
	}
	return []string{"-l", "background", "-o", strings.Join(opts, " "), output, file}
}

// CompatMpvArgv arma el argv de mpvpaper para el MP4 de una escena parcial:
// -vs (verbose + auto-stop), -p (auto-pause), -a FULL (también en fullscreen)
// y las opciones de mpv en un solo argumento, como las espera el binario.
// hwdec=auto-safe decodifica con VAAPI: sin él el clip de 1080p quemaba el
// 57% de un core y con él el 8% (medido en esta máquina).
func CompatMpvArgv(output, video string) []string {
	return []string{"-vs", "-p", "-a", "FULL", "-o", "no-audio loop hwdec=auto-safe", output, video}
}

// ProcState es el pidfile de una salida. StartTime (campo 22 de
// /proc/<pid>/stat) ata el pidfile al proceso concreto: un pid reciclado no se
// adopta como el wallpaper anterior.
type ProcState struct {
	PID       int    `json:"pid"`
	ID        string `json:"id"`
	Output    string `json:"output"`
	Kind      string `json:"kind"`
	Started   int64  `json:"started"`
	Binary    string `json:"binary"`
	StartTime uint64 `json:"starttime"`
	// Compat es la foto del índice al aplicar, para auditoría del modo mpv.
	Compat *CompatEntry `json:"compat,omitempty"`
}

// Stopped es una baja efectiva, la forma que espera el JSON de `we stop`.
type Stopped struct {
	Output string `json:"output"`
	PID    int    `json:"pid"`
	ID     string `json:"id"`
}

// ProcStatus es una fila de `we status`.
type ProcStatus struct {
	Output  string `json:"output"`
	PID     int    `json:"pid"`
	ID      string `json:"id"`
	Kind    string `json:"kind"`
	Alive   bool   `json:"alive"`
	Started int64  `json:"started"`
	// Paused es el proceso detenido (SIGSTOP): mpvpaper y el motor en pausa
	// quedan en estado T y el contrato lo publica.
	Paused bool   `json:"paused"`
	Log    string `json:"log"`
	// Compat es el estado del índice para el id de la fila.
	Compat *CompatEntry `json:"compat,omitempty"`
}

// StateDir resuelve el directorio de estado: WE_STATE_DIR, XDG_RUNTIME_DIR,
// ~/.local/state y /tmp como último recurso. Lo crea si no está.
func StateDir() (string, error) {
	if d := strings.TrimSpace(os.Getenv("WE_STATE_DIR")); d != "" {
		return mkdirState(d)
	}
	if d := strings.TrimSpace(os.Getenv("XDG_RUNTIME_DIR")); d != "" {
		return mkdirState(filepath.Join(d, "b3l0w-we"))
	}
	if home, err := os.UserHomeDir(); err == nil && home != "" {
		return mkdirState(filepath.Join(home, ".local", "state", "b3l0w-we"))
	}
	return mkdirState(filepath.Join(os.TempDir(), fmt.Sprintf("b3l0w-we-%d", os.Getuid())))
}

// mkdirState crea el directorio de estado privado y verifica que sea del
// usuario: el pidfile y el log no pueden vivir en una carpeta de otro (RB3).
func mkdirState(dir string) (string, error) {
	if err := os.MkdirAll(dir, 0o700); err != nil {
		return "", fmt.Errorf("crear el directorio de estado %s: %w", dir, err)
	}
	st, err := os.Stat(dir)
	if err != nil {
		return "", fmt.Errorf("mirar el directorio de estado %s: %w", dir, err)
	}
	if !st.IsDir() {
		return "", fmt.Errorf("el estado %s no es un directorio", dir)
	}
	if sys, ok := st.Sys().(*syscall.Stat_t); ok && int(sys.Uid) != os.Getuid() {
		return "", fmt.Errorf("el estado %s es de otro usuario (uid %d)", dir, sys.Uid)
	}
	// Si ya existía con permisos de grupo/mundo, se ajusta: el pidfile y el log
	// no tienen por qué ser legibles por otros.
	if st.Mode().Perm()&0o077 != 0 {
		if err := os.Chmod(dir, 0o700); err != nil {
			return "", fmt.Errorf("ajustar los permisos de %s: %w", dir, err)
		}
	}
	return dir, nil
}

// safeName arma el nombre base del pidfile y del log. Una salida no trae
// separadores, pero `--output` lo escribe el usuario: `eDP/1` y `eDP_1`
// quedarían en el mismo archivo, así que el nombre lleva un hash determinístico
// de la salida original (RB2). El `output` real sigue viviendo en el JSON.
func safeName(output string) string {
	base := strings.ReplaceAll(output, string(filepath.Separator), "_")
	base = strings.ReplaceAll(base, "\x00", "_")
	base = strings.TrimSpace(base)
	if base == "" || base == "." || base == ".." {
		base = "default"
	}
	return base + "-" + hash8(output)
}

// hash8 es el djb2 de la salida en 8 hex: el mismo texto da el mismo nombre.
func hash8(s string) string {
	var h uint32 = 5381
	for i := 0; i < len(s); i++ {
		h = h*33 + uint32(s[i])
	}
	return fmt.Sprintf("%08x", h)
}

func pidPath(dir, output string) string { return filepath.Join(dir, safeName(output)+".json") }
func logPath(dir, output string) string { return filepath.Join(dir, safeName(output)+".log") }

// writeState escribe el pidfile de forma atómica: temporal en el mismo
// directorio y rename, así un corte no deja un JSON a medias.
func writeState(dir string, st ProcState) error {
	b, err := json.Marshal(st)
	if err != nil {
		return err
	}
	tmp, err := os.CreateTemp(dir, safeName(st.Output)+".json.*")
	if err != nil {
		return err
	}
	name := tmp.Name()
	if _, err := tmp.Write(b); err != nil {
		tmp.Close()
		os.Remove(name)
		return err
	}
	if err := tmp.Close(); err != nil {
		os.Remove(name)
		return err
	}
	if err := os.Chmod(name, 0o644); err != nil {
		os.Remove(name)
		return err
	}
	if err := os.Rename(name, pidPath(dir, st.Output)); err != nil {
		os.Remove(name)
		return err
	}
	return nil
}

// decodeState lee un pidfile ya abierto.
func decodeState(path string) (ProcState, error) {
	var st ProcState
	b, err := os.ReadFile(path)
	if err != nil {
		return st, err
	}
	if err := json.Unmarshal(b, &st); err != nil {
		return st, fmt.Errorf("pidfile %s ilegible: %w", path, err)
	}
	return st, nil
}

// lockTimeout acota la espera del lock: un `stop` no puede quedarse colgado
// detrás de otra operación que se colgó con el lock tomado (RM3).
const lockTimeout = 2 * time.Second

// lockState toma el lock global del directorio de estado. No bloquea para
// siempre: espera hasta lockTimeout y después falla.
func lockState(dir string) (*os.File, error) {
	f, err := os.OpenFile(filepath.Join(dir, "lock"), os.O_CREATE|os.O_RDWR, 0o644)
	if err != nil {
		return nil, fmt.Errorf("abrir el lock %s: %w", dir, err)
	}
	deadline := time.Now().Add(lockTimeout)
	for {
		err := syscall.Flock(int(f.Fd()), syscall.LOCK_EX|syscall.LOCK_NB)
		if err == nil {
			return f, nil
		}
		if !errors.Is(err, syscall.EWOULDBLOCK) && !errors.Is(err, syscall.EAGAIN) {
			f.Close()
			return nil, fmt.Errorf("tomar el lock %s: %w", dir, err)
		}
		if !time.Now().Before(deadline) {
			f.Close()
			return nil, fmt.Errorf("otra operación en curso en %s", dir)
		}
		time.Sleep(50 * time.Millisecond)
	}
}

func unlockState(f *os.File) {
	if f == nil {
		return
	}
	_ = syscall.Flock(int(f.Fd()), syscall.LOCK_UN)
	_ = f.Close()
}

// procCmdline devuelve el argv de un pid leído de /proc.
func procCmdline(pid int) []string {
	b, err := os.ReadFile(fmt.Sprintf("/proc/%d/cmdline", pid))
	if err != nil || len(b) == 0 {
		return nil
	}
	raw := strings.Split(string(b), "\x00")
	args := make([]string, 0, len(raw))
	for _, a := range raw {
		if a != "" {
			args = append(args, a)
		}
	}
	return args
}

// pidAlive dice si el pid existe y no es zombie: /proc y el estado de
// /proc/<pid>/stat, que es el único lugar donde se ve el zombie.
func pidAlive(pid int) bool {
	if pid <= 0 {
		return false
	}
	b, err := os.ReadFile(fmt.Sprintf("/proc/%d/stat", pid))
	if err != nil {
		return false
	}
	// El campo 3 es el estado; el 2 (comm) puede traer espacios y paréntesis,
	// así que se busca el último ')'.
	i := strings.LastIndex(string(b), ")")
	if i < 0 || i+2 >= len(b) {
		return false
	}
	return b[i+2] != 'Z' && b[i+2] != 'X'
}

// shellNames son los intérpretes que aceptamos delante de un script. El
// binario real es ELF y aparece en argv[0]; un fake o un wrapper sin exec
// aparece como `sh <ruta>/linux-wallpaperengine`, y ahí el nombre del script
// tiene que ser el del binario, no un argumento cualquiera.
var shellNames = map[string]bool{"sh": true, "bash": true, "dash": true, "zsh": true}

// cmdlineHasBinary dice si el proceso ES el binario pedido. Mira argv[0] (y
// sólo en el caso de un script, argv[1]): antes miraba cualquier argumento y
// mataba un `tail -f …/linux-wallpaperengine` o un `bash -c '…'` (RA1).
func cmdlineHasBinary(args []string, binary string) bool {
	if len(args) == 0 || binary == "" {
		return false
	}
	if filepath.Base(args[0]) == binary {
		return true
	}
	if !shellNames[filepath.Base(args[0])] || len(args) < 2 {
		return false
	}
	return filepath.Base(args[1]) == binary
}

// cmdlineMatches es la verificación previa a matar: el pid vivo tiene que ser
// el proceso del pidfile y no otro que heredó el número. Con starttime
// anotado, además tiene que ser la misma instancia (RM1).
func cmdlineMatches(st ProcState) bool {
	if st.PID <= 0 || st.Output == "" || st.Binary == "" {
		return false
	}
	if st.StartTime != 0 && procStartTime(st.PID) != st.StartTime {
		return false
	}
	args := procCmdline(st.PID)
	if len(args) == 0 || !cmdlineHasBinary(args, st.Binary) {
		return false
	}
	for i, a := range args {
		if a == st.Output {
			return true
		}
		if a == "--screen-root" && i+1 < len(args) && args[i+1] == st.Output {
			return true
		}
		if strings.HasPrefix(a, "--screen-root=") && strings.TrimPrefix(a, "--screen-root=") == st.Output {
			return true
		}
	}
	return false
}

// procStatRest devuelve los campos de /proc/<pid>/stat posteriores a comm
// (el campo 3 es el estado y de ahí en adelante sigue el orden de proc(5)).
func procStatRest(pid int) []string {
	b, err := os.ReadFile(fmt.Sprintf("/proc/%d/stat", pid))
	if err != nil {
		return nil
	}
	i := strings.LastIndex(string(b), ")")
	if i < 0 {
		return nil
	}
	return strings.Fields(string(b[i+1:]))
}

// procStartTime lee el campo 22 de /proc/<pid>/stat: el arranque del proceso
// en ticks desde el boot. Con el pid identifica al proceso sin ambigüedad.
func procStartTime(pid int) uint64 {
	fields := procStatRest(pid)
	const idx = 19 // campo 22 de proc(5); el 3 (estado) es fields[0]
	if len(fields) <= idx {
		return 0
	}
	n, err := strconv.ParseUint(fields[idx], 10, 64)
	if err != nil {
		return 0
	}
	return n
}

// procPPID lee el padre de /proc/<pid>/stat (campo 4).
func procPPID(pid int) int {
	fields := procStatRest(pid)
	if len(fields) < 2 {
		return 0
	}
	ppid, err := strconv.Atoi(fields[1])
	if err != nil {
		return 0
	}
	return ppid
}

// ancestorsDe devuelve el pid y toda su cadena de PPID hasta 1. El barrido no
// puede matar la shell que lo lanzó: su argv puede nombrar el motor (RA3).
func ancestorsDe(pid int) map[int]bool {
	out := map[int]bool{pid: true}
	cur := pid
	for i := 0; i < 64 && cur > 1; i++ {
		ppid := procPPID(cur)
		if ppid <= 0 || ppid == cur || out[ppid] {
			break
		}
		out[ppid] = true
		cur = ppid
	}
	return out
}

// procPGID lee el grupo de procesos de /proc/<pid>/stat (campo 5).
func procPGID(pid int) int {
	fields := procStatRest(pid)
	if len(fields) < 3 {
		return 0
	}
	pgrp, err := strconv.Atoi(fields[2])
	if err != nil {
		return 0
	}
	return pgrp
}

// procScan son los pids que mira el barrido. Es una variable para que los
// tests (de este paquete y de `cli`) nunca recorran el /proc real del usuario:
// se reemplaza por los pids de sus propios fakes (RM5).
var procScan = func() []int {
	entries, err := os.ReadDir("/proc")
	if err != nil {
		return nil
	}
	pids := make([]int, 0, len(entries))
	for _, e := range entries {
		if pid, err := strconv.Atoi(e.Name()); err == nil {
			pids = append(pids, pid)
		}
	}
	return pids
}

// SetProcScanForTests reemplaza la fuente de pids del barrido y devuelve la
// función que la restaura. Es el único seam para que el paquete `cli` aísle
// sus tests; en producción no se llama.
func SetProcScanForTests(fn func() []int) (restore func()) {
	prev := procScan
	procScan = fn
	return func() { procScan = prev }
}

// killGroupStragglers baja los miembros vivos del grupo que sobrevivieron al
// líder, pero sólo los que SON el binario: un hermano inocente del mismo grupo
// (un `sh -c`, un pipeline) no se toca (RA2).
func killGroupStragglers(pgid int, binary string) {
	if pgid <= 1 || binary == "" {
		return
	}
	saltea := ancestorsDe(os.Getpid())
	for _, pid := range procScan() {
		if pid <= 1 || saltea[pid] {
			continue
		}
		if procPGID(pid) != pgid || !pidAlive(pid) {
			continue
		}
		if !cmdlineHasBinary(procCmdline(pid), binary) {
			continue
		}
		_ = syscall.Kill(pid, syscall.SIGKILL)
	}
}

// terminateGroup baja un proceso y su grupo: TERM, espera acotada, KILL.
func terminateGroup(pid int, binary string) {
	if pid <= 1 || pid == os.Getpid() {
		return
	}
	_ = syscall.Kill(-pid, syscall.SIGTERM)
	_ = syscall.Kill(pid, syscall.SIGTERM)
	deadline := time.Now().Add(stopGrace)
	for time.Now().Before(deadline) {
		if !pidAlive(pid) {
			break
		}
		time.Sleep(stopPoll)
	}
	_ = syscall.Kill(-pid, syscall.SIGKILL)
	_ = syscall.Kill(pid, syscall.SIGKILL)
	killGroupStragglers(pid, binary)
}

// lastLogLine devuelve la última línea no vacía del log: es el motivo que dio
// el binario antes de morir (el error de una escena que no carga está ahí).
func lastLogLine(path string) string {
	b, err := os.ReadFile(path)
	if err != nil {
		return ""
	}
	lines := strings.Split(string(b), "\n")
	for i := len(lines) - 1; i >= 0; i-- {
		if s := strings.TrimSpace(lines[i]); s != "" {
			return s
		}
	}
	return ""
}

// ApplyRequest es el pedido de `we apply`.
type ApplyRequest struct {
	Kind   string
	ID     string
	File   string
	Output string
	Opts   map[string]any
	Props  map[string]any
	Video  VideoOptions
	// Wait es la espera para detectar que el binario murió. Cero usa
	// ApplyWaitDefault: el motor puede arrancar y morir a los segundos.
	Wait time.Duration
	// Ctx acota la conversión de compatibilidad; nil usa context.Background.
	Ctx context.Context
}

// ApplyResult es la respuesta de `we apply`.
type ApplyResult struct {
	OK       bool     `json:"ok"`
	Kind     string   `json:"kind"`
	ID       string   `json:"id"`
	Output   string   `json:"output"`
	PID      int      `json:"pid"`
	Warnings []string `json:"warnings"`
	// Notices son avisos no fatales: hoy, la conversión que falló y cayó al motor.
	Notices []string `json:"notices,omitempty"`
}

// applyCatalogType es el seam de `apply`: resuelve el tipo del catálogo sin
// pagar el scan completo y permite que los tests lo inyecten.
var applyCatalogType = func(id string) string {
	it, err := ItemForID(id)
	if err != nil {
		return ""
	}
	return it.Type
}

// Apply lanza el motor o mpvpaper para una salida, dejando su pidfile. Es
// idempotente por salida: siempre baja lo que había antes de arrancar.
func Apply(req ApplyRequest) (ApplyResult, error) {
	res := ApplyResult{OK: true, Warnings: make([]string, 0)}
	kind := strings.ToLower(strings.TrimSpace(req.Kind))
	if kind == "" {
		kind = KindEngine
	}
	switch kind {
	case KindEngine, KindVideo, KindMpv:
	default:
		return res, fmt.Errorf("kind inválido: %s (engine|video|mpv)", req.Kind)
	}
	res.Kind = kind
	output := strings.TrimSpace(req.Output)
	if output == "" {
		return res, errors.New("falta la salida (--output)")
	}
	res.Output = output

	id := strings.TrimSpace(req.ID)
	file := strings.TrimSpace(req.File)
	if kind == KindVideo {
		if file == "" {
			return res, errors.New("falta --file (el video necesita un archivo)")
		}
		if id == "" {
			// Un video local no tiene id de workshop: la ruta es su identidad,
			// igual que en el plugin.
			id = file
		}
	} else if id == "" {
		return res, errors.New("falta --id (el motor necesita un wallpaper)")
	}
	res.ID = id
	// El workshop identifica la escena por número: un id de texto no es una
	// escena válida y el motor falla sin decir por qué.
	if kind == KindEngine {
		if _, err := strconv.Atoi(id); err != nil {
			return res, fmt.Errorf("kind engine: el id debe ser numérico (recibí %q)", id)
		}
	}

	// Toda escena va por su MP4: el tipo del catálogo manda, no el log ni el
	// índice. Si el catálogo falla o el tipo es video/web se sigue con el motor.
	esEscena := kind == KindEngine && applyCatalogType(id) == "scene"

	// Una escena partial/unsupported se sirve con su MP4; si el MP4 falta se
	// convierte antes de lanzar y, si la conversión falla, se cae al motor.
	var compat *CompatEntry
	if kind != KindVideo {
		video, notice, ok := resolveMpv(req.Ctx, id, kind == KindMpv || esEscena)
		if ok {
			kind, file = KindMpv, video
			if e := CompatFor(id); e.State != CompatUnknown {
				compat = &e
			}
		} else if notice != "" {
			res.Notices = append(res.Notices, notice)
		} else if kind == KindMpv {
			return res, fmt.Errorf("no hay MP4 de compatibilidad para %s (--kind mpv)", id)
		}
	}
	res.Kind = kind

	binary := EngineBin
	if kind == KindVideo || kind == KindMpv {
		binary = VideoBin
	}
	path, err := exec.LookPath(binary)
	if err != nil {
		return res, fmt.Errorf("no encontré el binario %s en el PATH", binary)
	}

	argv := make([]string, 0, 8)
	switch kind {
	case KindEngine:
		args, warnings := EngineArgv(output, id, req.Opts, req.Props)
		argv = args
		res.Warnings = append(res.Warnings, warnings...)
	case KindVideo:
		argv = VideoArgv(output, file, req.Video)
	default:
		// El MP4 de compatibilidad ya trae loop y sin audio en las opciones.
		argv = CompatMpvArgv(output, file)
	}

	dir, err := StateDir()
	if err != nil {
		return res, err
	}
	lock, err := lockState(dir)
	if err != nil {
		return res, err
	}
	locked := true
	defer func() {
		if locked {
			unlockState(lock)
		}
	}()

	// Una sola salida, un solo proceso: se baja el de ESTA salida y no se toca
	// el de otro monitor.
	if _, err := stopInDir(dir, []string{output}); err != nil {
		return res, err
	}

	log := logPath(dir, output)
	// O_NOFOLLOW: un symlink en el lugar del log no puede hacer que el motor
	// escriba (y trunque) un archivo ajeno (RB3).
	lf, err := os.OpenFile(log, os.O_CREATE|os.O_WRONLY|os.O_TRUNC|syscall.O_NOFOLLOW, 0o644)
	if err != nil {
		return res, fmt.Errorf("abrir el log %s: %w", log, err)
	}
	// El aviso de compatibilidad queda al principio del log: es el motivo por
	// el que la escena se sirve con el motor.
	for _, n := range res.Notices {
		_, _ = fmt.Fprintf(lf, "b3l0w we: %s\n", n)
	}

	cmd := exec.Command(path, argv...)
	cmd.Stdout = lf
	cmd.Stderr = lf
	// El estado viaja en el entorno: el barrido de otra sesión no toca esto.
	cmd.Env = append(os.Environ(), stateEnv+"="+dir)
	// setsid: sin grupo propio el proceso muere con la terminal que lo lanzó
	// y el wallpaper queda sin superficie.
	cmd.SysProcAttr = &syscall.SysProcAttr{Setsid: true}
	if err := cmd.Start(); err != nil {
		lf.Close()
		return res, fmt.Errorf("lanzar %s: %w", binary, err)
	}
	lf.Close()
	pid := cmd.Process.Pid

	st := ProcState{
		PID:       pid,
		ID:        id,
		Output:    output,
		Kind:      kind,
		Started:   time.Now().Unix(),
		Binary:    binary,
		StartTime: procStartTime(pid),
		Compat:    compat,
	}
	if err := writeState(dir, st); err != nil {
		_ = syscall.Kill(-pid, syscall.SIGKILL)
		_, _ = cmd.Process.Wait()
		return res, fmt.Errorf("escribir el pidfile de %s: %w", output, err)
	}
	// El proceso queda desprendido: el CLI no lo espera.
	_ = cmd.Process.Release()

	wait := req.Wait
	if wait < 0 {
		wait = 0
	}
	if wait == 0 {
		wait = applyGrace
	}
	// La espera es la ventana en la que una escena que no carga se delata:
	// arranca, crea el contexto y muere. Con 400 ms pasaba por sana. El lock
	// se suelta antes: el pidfile ya está escrito y otro apply no espera la gracia.
	unlockState(lock)
	locked = false
	if wait > 0 {
		time.Sleep(wait)
	}
	if !pidAlive(pid) {
		_ = os.Remove(pidPath(dir, output))
		last := lastLogLine(log)
		if last == "" {
			last = "sin salida"
		}
		return res, fmt.Errorf("%s murió al arrancar en %s: %s", binary, output, last)
	}

	res.PID = pid
	return res, nil
}

// StopResult es el resultado de una baja: las salidas que tenían pidfile y
// cuántos procesos se barrieron sin pidfile (RB1).
type StopResult struct {
	Stopped []Stopped
	Swept   int
}

// Stop baja los procesos de las salidas pedidas; sin salidas baja todos los
// pidfiles y barre los huérfanos.
func Stop(outputs []string) (StopResult, error) {
	res := StopResult{Stopped: make([]Stopped, 0)}
	dir, err := StateDir()
	if err != nil {
		return res, err
	}
	lock, err := lockState(dir)
	if err != nil {
		return res, err
	}
	defer unlockState(lock)
	return stopInDir(dir, outputs)
}

// stopInDir es Stop con el lock ya tomado: lo comparte Apply.
func stopInDir(dir string, outputs []string) (StopResult, error) {
	res := StopResult{Stopped: make([]Stopped, 0)}
	// La salida se recorta igual que en apply (BUG-3): `stop " eDP-1 "` tiene
	// que encontrar el pidfile que apply guardó como eDP-1.
	wanted := make([]string, 0, len(outputs))
	for _, o := range outputs {
		if v := strings.TrimSpace(o); v != "" {
			wanted = append(wanted, v)
		}
	}
	if len(outputs) > 0 && len(wanted) == 0 {
		// Pidió salidas y todas quedaron vacías: eso no es "sin salidas", así
		// que no puede degenerar en un barrido global.
		return res, nil
	}
	targets := make([]ProcState, 0, 4)
	if len(wanted) == 0 {
		entries, err := os.ReadDir(dir)
		if err != nil && !errors.Is(err, os.ErrNotExist) {
			return res, fmt.Errorf("leer %s: %w", dir, err)
		}
		for _, e := range entries {
			if e.IsDir() || !strings.HasSuffix(e.Name(), ".json") {
				continue
			}
			st, err := decodeState(filepath.Join(dir, e.Name()))
			if err != nil {
				// Un pidfile ilegible no frena la baja: el sweep de abajo lo cubre.
				continue
			}
			targets = append(targets, st)
		}
	} else {
		for _, out := range wanted {
			st, err := decodeState(pidPath(dir, out))
			if err != nil {
				continue
			}
			// Un pidfile copiado o de una versión anterior puede declarar otra
			// salida: pedir DP-1 no puede bajar el wallpaper de eDP-1 (BUG-2).
			if strings.TrimSpace(st.Output) != out {
				_ = os.Remove(pidPath(dir, out))
				continue
			}
			targets = append(targets, st)
		}
	}

	for _, st := range targets {
		if st.PID > 1 && st.PID != os.Getpid() && cmdlineMatches(st) {
			terminateGroup(st.PID, st.Binary)
			res.Stopped = append(res.Stopped, Stopped{Output: st.Output, PID: st.PID, ID: st.ID})
		}
		_ = os.Remove(pidPath(dir, st.Output))
	}

	// El barrido cubre los procesos sin pidfile de una versión anterior.
	var kill func(output string) bool
	if len(wanted) == 0 {
		kill = func(string) bool { return true }
	} else {
		want := make(map[string]bool, len(wanted))
		for _, o := range wanted {
			want[o] = true
		}
		kill = func(output string) bool { return want[output] }
	}
	res.Swept = sweepMatching(dir, kill)
	return res, nil
}

// Sweep mata los motores y reproductores cuyos salidas NO están en keep. Es la
// regla del plugin: un solo wallpaper vivo, pero sin matar el que se acaba de
// aplicar en el monitor de al lado.
func Sweep(keep []string) (int, error) {
	dir, err := StateDir()
	if err != nil {
		return 0, err
	}
	lock, err := lockState(dir)
	if err != nil {
		return 0, err
	}
	defer unlockState(lock)
	preserve := make(map[string]bool, len(keep))
	for _, o := range keep {
		preserve[o] = true
	}
	return sweepMatching(dir, func(output string) bool { return !preserve[output] }), nil
}

// procOutput extrae la salida de un proceso del motor o de mpvpaper. El
// binario sale de cmdlineHasBinary (argv[0]), no de buscar el nombre en
// cualquier argumento.
func procOutput(args []string) (binary, output string) {
	switch {
	case cmdlineHasBinary(args, EngineBin):
		binary = EngineBin
	case cmdlineHasBinary(args, VideoBin):
		binary = VideoBin
	default:
		return "", ""
	}
	if binary == EngineBin {
		for i, a := range args {
			if a == "--screen-root" && i+1 < len(args) {
				return binary, args[i+1]
			}
			if strings.HasPrefix(a, "--screen-root=") {
				return binary, strings.TrimPrefix(a, "--screen-root=")
			}
		}
		return binary, ""
	}
	// mpvpaper: -l <layer> -o <opciones> <salida> <archivo>. La salida es el
	// argumento que sigue a las opciones de mpv.
	for i, a := range args {
		if a == "-o" && i+2 < len(args) {
			return binary, args[i+2]
		}
	}
	if len(args) >= 2 {
		return binary, args[len(args)-2]
	}
	return binary, ""
}

// stateEnv marca en el entorno de cada hijo el estado que lo lanzó: el barrido
// no puede matar el wallpaper de otro estado (otra sesión, otro usuario), que
// es justo el caso de dos `we apply` con WE_STATE_DIR distintos.
const stateEnv = "B3L0W_WE_STATE"

// markedByOtherState dice si el proceso lo lanzó otro directorio de estado.
// Un proceso sin marca es un huérfano viejo y sí se barre.
func markedByOtherState(pid int, dir string) bool {
	b, err := os.ReadFile(fmt.Sprintf("/proc/%d/environ", pid))
	if err != nil {
		return false
	}
	for _, kv := range strings.Split(string(b), "\x00") {
		if v, ok := strings.CutPrefix(kv, stateEnv+"="); ok {
			return v != dir
		}
	}
	return false
}

// sweepMatching recorre los pids de procScan y mata los procesos que
// shouldKill acepte, salvo los de otro estado y los de la propia cadena.
func sweepMatching(dir string, shouldKill func(output string) bool) int {
	// self y su cadena de PPID: `we stop` corre dentro de una shell que puede
	// nombrar el motor en su argv, y esa shell no se toca.
	saltea := ancestorsDe(os.Getpid())
	killed := 0
	for _, pid := range procScan() {
		if pid <= 1 || saltea[pid] {
			continue
		}
		if markedByOtherState(pid, dir) {
			continue
		}
		args := procCmdline(pid)
		if len(args) == 0 {
			continue
		}
		binary, output := procOutput(args)
		if binary == "" {
			continue
		}
		if output == "" {
			// Sin salida identificable no se puede consultar keep: con keep se
			// preserva, sin keep se barre como hacía el plugin.
			if !shouldKill("") {
				continue
			}
		} else if !shouldKill(output) {
			continue
		}
		if err := syscall.Kill(-pid, syscall.SIGTERM); err != nil && !errors.Is(err, syscall.EPERM) {
			_ = syscall.Kill(pid, syscall.SIGTERM)
		}
		deadline := time.Now().Add(stopGrace)
		for time.Now().Before(deadline) && pidAlive(pid) {
			time.Sleep(stopPoll)
		}
		if pidAlive(pid) {
			_ = syscall.Kill(-pid, syscall.SIGKILL)
			_ = syscall.Kill(pid, syscall.SIGKILL)
		}
		killGroupStragglers(pid, binary)
		killed++
	}
	return killed
}

// Status devuelve una fila por pidfile; con salidas, sólo las pedidas.
func Status(outputs []string) ([]ProcStatus, error) {
	dir, err := StateDir()
	if err != nil {
		return nil, err
	}
	states := make([]ProcState, 0, 4)
	// Mismo recorte que stop/apply: la salida es una sola cadena (BUG-3).
	wanted := make([]string, 0, len(outputs))
	for _, o := range outputs {
		if v := strings.TrimSpace(o); v != "" {
			wanted = append(wanted, v)
		}
	}
	if len(outputs) > 0 && len(wanted) == 0 {
		return make([]ProcStatus, 0), nil
	}
	if len(wanted) == 0 {
		entries, err := os.ReadDir(dir)
		if err != nil && !errors.Is(err, os.ErrNotExist) {
			return nil, fmt.Errorf("leer %s: %w", dir, err)
		}
		for _, e := range entries {
			if e.IsDir() || !strings.HasSuffix(e.Name(), ".json") {
				continue
			}
			st, err := decodeState(filepath.Join(dir, e.Name()))
			if err != nil {
				continue
			}
			states = append(states, st)
		}
	} else {
		for _, out := range wanted {
			st, err := decodeState(pidPath(dir, out))
			if err != nil {
				continue
			}
			states = append(states, st)
		}
	}

	sort.Slice(states, func(i, j int) bool { return states[i].Output < states[j].Output })
	items := make([]ProcStatus, 0, len(states))
	for _, st := range states {
		alive := pidAlive(st.PID) && cmdlineMatches(st)
		items = append(items, ProcStatus{
			Output:  st.Output,
			PID:     st.PID,
			ID:      st.ID,
			Kind:    st.Kind,
			Alive:   alive,
			Started: st.Started,
			Paused:  alive && procPaused(st.PID),
			Log:     logPath(dir, st.Output),
		})
	}
	return items, nil
}

// procPaused lee el estado del proceso: en pausa queda en "T" (stopped).
func procPaused(pid int) bool {
	if pid <= 0 {
		return false
	}
	b, err := os.ReadFile(fmt.Sprintf("/proc/%d/status", pid))
	if err != nil {
		return false
	}
	for _, line := range strings.Split(string(b), "\n") {
		if strings.HasPrefix(line, "State:") {
			return strings.Contains(line, "T")
		}
	}
	return false
}
