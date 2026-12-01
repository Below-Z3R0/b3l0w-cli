package we

import (
	"encoding/json"
	"errors"
	"os"
	"os/exec"
	"path/filepath"
	"strconv"
	"strings"
	"syscall"
	"testing"
	"time"
)

// fakeScript escribe un ejecutable con el nombre de un binario externo en un
// directorio temporal y lo pone al frente del PATH.
func fakeScript(t *testing.T, name, body string) string {
	t.Helper()
	dir := t.TempDir()
	path := filepath.Join(dir, name)
	if err := os.WriteFile(path, []byte(body), 0o755); err != nil {
		t.Fatalf("escribir %s: %v", name, err)
	}
	t.Setenv("PATH", dir+string(os.PathListSeparator)+os.Getenv("PATH"))
	return dir
}

// stubMotorVivo mantiene su propio argv (sin exec) para que /proc/<pid>/cmdline
// siga diciendo qué binario y qué salida es.
func stubMotorVivo(t *testing.T) string {
	t.Helper()
	return fakeScript(t, EngineBin, "#!/bin/sh\nsleep 30\n")
}

func stubVideoVivo(t *testing.T) string {
	t.Helper()
	return fakeScript(t, VideoBin, "#!/bin/sh\nsleep 30\n")
}

// aislarBarrido reemplaza la fuente de pids del barrido por la lista dada (por
// defecto, vacía): ningún test recorre el /proc real del usuario (RM5).
func aislarBarrido(t *testing.T, pids ...int) {
	t.Helper()
	lista := append([]int{}, pids...)
	prev := procScan
	procScan = func() []int { return lista }
	t.Cleanup(func() { procScan = prev })
}

// estadoAislado apunta el estado a un directorio del test y aísla el barrido.
func estadoAislado(t *testing.T) string {
	t.Helper()
	dir := t.TempDir()
	t.Setenv("WE_STATE_DIR", dir)
	// HOME aislado: el catálogo real del usuario no puede decidir el tipo de
	// una escena en un test.
	t.Setenv("HOME", filepath.Join(dir, "home"))
	aislarBarrido(t)
	return dir
}

// matarGrupo baja el grupo de un pid y espera a que /proc lo dé por muerto.
func matarGrupo(t *testing.T, pid int) {
	t.Helper()
	_ = syscall.Kill(-pid, syscall.SIGKILL)
	_ = syscall.Kill(pid, syscall.SIGKILL)
	for i := 0; i < 60 && pidAlive(pid); i++ {
		time.Sleep(20 * time.Millisecond)
	}
}

// leerPidfile devuelve el pidfile de una salida.
func leerPidfile(t *testing.T, dir, output string) ProcState {
	t.Helper()
	st, err := decodeState(pidPath(dir, output))
	if err != nil {
		t.Fatalf("pidfile de %s: %v", output, err)
	}
	return st
}

func TestOptionsArgvOrdenYFormas(t *testing.T) {
	opts := map[string]any{
		"fps":                 float64(30),
		"scaling":             "default", // no emite flag
		"layer":               "below",   // alias -> bottom
		"volume":              float64(50.5),
		"silent":              true,
		"disable_mouse":       false, // false no emite flag
		"no_fullscreen_pause": true,
	}
	argv, warnings := OptionsArgv(opts)
	quiero := []string{
		"--fps", "30",
		"--layer", "bottom",
		"--volume", "50.5",
		"--silent",
		"--no-fullscreen-pause",
	}
	if strings.Join(argv, " ") != strings.Join(quiero, " ") {
		t.Fatalf("argv = %q, quería %q", argv, quiero)
	}
	if len(warnings) != 0 {
		t.Fatalf("warnings = %v, quería vacío", warnings)
	}
}

func TestOptionsArgvDescartaInvalidos(t *testing.T) {
	opts := map[string]any{
		"fps":     float64(300), // fuera de rango
		"clamp":   "zoom",       // no es un valor del enum
		"volume":  float64(10),  // válido
		"silent":  "sí",         // no es bool
		"unknown": true,         // no existe en FIELDS
	}
	argv, warnings := OptionsArgv(opts)
	if strings.Join(argv, " ") != "--volume 10" {
		t.Fatalf("argv = %q, quería sólo --volume 10", argv)
	}
	quiero := "fps,clamp,silent,unknown"
	if strings.Join(warnings, ",") != quiero {
		t.Fatalf("warnings = %v, quería %s", warnings, quiero)
	}
}

func TestOptionsArgvEnteroSinDecimales(t *testing.T) {
	argv, _ := OptionsArgv(map[string]any{"fps": float64(30), "volume": float64(75)})
	if strings.Join(argv, " ") != "--fps 30 --volume 75" {
		t.Fatalf("argv = %q: un entero no puede salir con decimales", argv)
	}
	if _, err := os.Stat("/proc/self"); err != nil {
		t.Skip("sin /proc")
	}
}

func TestPropertiesArgvOrdenaYNormaliza(t *testing.T) {
	props := map[string]any{
		"zeta":  "ultimo",
		"alpha": true,
		"beta":  false,
		"vacio": "",
		"num":   float64(30),
	}
	argv := PropertiesArgv(props)
	quiero := "--set-property alpha=1 --set-property beta=0 --set-property num=30 --set-property zeta=ultimo"
	if strings.Join(argv, " ") != quiero {
		t.Fatalf("argv = %q, quería %q", argv, quiero)
	}
}

func TestEngineArgvOrden(t *testing.T) {
	argv, warnings := EngineArgv("eDP-1", "123",
		map[string]any{"fps": float64(30), "silent": true},
		map[string]any{"color": "#ff0000"})
	quiero := []string{
		"--screen-root", "eDP-1",
		"--bg", "123",
		"--fps", "30",
		"--silent",
		"--set-property", "color=#ff0000",
	}
	if strings.Join(argv, " ") != strings.Join(quiero, " ") {
		t.Fatalf("argv = %q, quería %q", argv, quiero)
	}
	if len(warnings) != 0 {
		t.Fatalf("warnings = %v", warnings)
	}
}

func TestVideoArgvOpciones(t *testing.T) {
	argv := VideoArgv("eDP-1", "/tmp/v.mp4", VideoOptions{Loop: true, Mute: true, Hwdec: true})
	quiero := []string{"-l", "background", "-o", "loop --no-audio --hwdec=auto-safe", "eDP-1", "/tmp/v.mp4"}
	if strings.Join(argv, "|") != strings.Join(quiero, "|") {
		t.Fatalf("argv = %q, quería %q", argv, quiero)
	}

	argv = VideoArgv("eDP-1", "/tmp/v.mp4", VideoOptions{Loop: false, Mute: false, Hwdec: false, Extra: "--vf='hflip'"})
	if argv[3] != "--vf=hflip" {
		t.Fatalf("opciones = %q: las comillas simples no van al argv", argv[3])
	}
}

func TestStateDirPrecedencia(t *testing.T) {
	dir := t.TempDir()
	t.Setenv("WE_STATE_DIR", dir)
	got, err := StateDir()
	if err != nil || got != dir {
		t.Fatalf("StateDir = %q, %v; quería %q", got, err, dir)
	}

	t.Setenv("WE_STATE_DIR", "")
	xdg := t.TempDir()
	t.Setenv("XDG_RUNTIME_DIR", xdg)
	got, err = StateDir()
	if err != nil || got != filepath.Join(xdg, "b3l0w-we") {
		t.Fatalf("StateDir = %q, %v; quería el XDG", got, err)
	}

	t.Setenv("XDG_RUNTIME_DIR", "")
	home := t.TempDir()
	t.Setenv("HOME", home)
	got, err = StateDir()
	if err != nil || got != filepath.Join(home, ".local", "state", "b3l0w-we") {
		t.Fatalf("StateDir = %q, %v; quería el home", got, err)
	}
}

func TestStateDirCreaPrivadoYRechazaUnArchivo(t *testing.T) {
	base := t.TempDir()
	dir := filepath.Join(base, "estado")
	t.Setenv("WE_STATE_DIR", dir)
	got, err := StateDir()
	if err != nil {
		t.Fatalf("StateDir: %v", err)
	}
	fi, err := os.Stat(got)
	if err != nil {
		t.Fatalf("stat: %v", err)
	}
	if fi.Mode().Perm() != 0o700 {
		t.Fatalf("permisos = %o, quería 0700", fi.Mode().Perm())
	}

	// Un directorio que ya existía con permisos abiertos se ajusta.
	abierto := filepath.Join(base, "abierto")
	if err := os.MkdirAll(abierto, 0o755); err != nil {
		t.Fatal(err)
	}
	t.Setenv("WE_STATE_DIR", abierto)
	if _, err := StateDir(); err != nil {
		t.Fatalf("StateDir sobre uno existente: %v", err)
	}
	if fi, err := os.Stat(abierto); err != nil || fi.Mode().Perm() != 0o700 {
		t.Fatalf("permisos del existente = %v, %v; quería 0700", fi.Mode().Perm(), err)
	}

	archivo := filepath.Join(base, "no-soy-dir")
	if err := os.WriteFile(archivo, []byte("x"), 0o600); err != nil {
		t.Fatal(err)
	}
	t.Setenv("WE_STATE_DIR", archivo)
	if _, err := StateDir(); err == nil {
		t.Fatalf("StateDir aceptó un archivo como estado")
	}
}

func TestElLogNoSigueSymlinks(t *testing.T) {
	stubMotorVivo(t)
	dir := estadoAislado(t)
	// La víctima: un archivo que no se puede tocar.
	victima := filepath.Join(t.TempDir(), "victima")
	if err := os.WriteFile(victima, []byte("importante"), 0o644); err != nil {
		t.Fatal(err)
	}
	if err := os.Symlink(victima, logPath(dir, "eDP-1")); err != nil {
		t.Skipf("sin symlinks: %v", err)
	}
	if _, err := Apply(ApplyRequest{Kind: KindEngine, ID: "1", Output: "eDP-1"}); err == nil {
		t.Fatalf("apply escribió el log a través de un symlink")
	}
	b, err := os.ReadFile(victima)
	if err != nil || string(b) != "importante" {
		t.Fatalf("la víctima quedó como %q, %v", b, err)
	}
}

func TestElLockTieneDeadline(t *testing.T) {
	dir := estadoAislado(t)
	// Otra "operación" se queda con el lock: `stop` no puede esperar para
	// siempre.
	f, err := os.OpenFile(filepath.Join(dir, "lock"), os.O_CREATE|os.O_RDWR, 0o644)
	if err != nil {
		t.Fatalf("abrir el lock: %v", err)
	}
	defer f.Close()
	if err := syscall.Flock(int(f.Fd()), syscall.LOCK_EX); err != nil {
		t.Fatalf("flock: %v", err)
	}
	defer func() { _ = syscall.Flock(int(f.Fd()), syscall.LOCK_UN) }()

	inicio := time.Now()
	_, err = Stop([]string{"eDP-1"})
	espera := time.Since(inicio)
	if err == nil || !strings.Contains(err.Error(), "otra operación en curso") {
		t.Fatalf("error = %v, quería el aviso de operación en curso", err)
	}
	if espera < lockTimeout {
		t.Fatalf("volvió en %v: no respetó el deadline de %v", espera, lockTimeout)
	}
	if espera > lockTimeout+2*time.Second {
		t.Fatalf("esperó %v: el deadline no acota la espera", espera)
	}
}

func TestApplyLanzaYDejaPidfile(t *testing.T) {
	stubMotorVivo(t)
	dir := estadoAislado(t)

	res, err := Apply(ApplyRequest{Kind: KindEngine, ID: "123", Output: "eDP-1",
		Opts: map[string]any{"fps": float64(30)}})
	if err != nil {
		t.Fatalf("Apply: %v", err)
	}
	t.Cleanup(func() { matarGrupo(t, res.PID) })
	if res.PID <= 1 || !pidAlive(res.PID) {
		t.Fatalf("pid = %d, no quedó vivo", res.PID)
	}
	if res.ID != "123" || res.Output != "eDP-1" || !res.OK {
		t.Fatalf("resultado = %+v", res)
	}

	st := leerPidfile(t, dir, "eDP-1")
	if st.PID != res.PID || st.ID != "123" || st.Kind != KindEngine || st.Binary != EngineBin || st.Started == 0 {
		t.Fatalf("pidfile = %+v", st)
	}
	if _, err := os.Stat(logPath(dir, "eDP-1")); err != nil {
		t.Fatalf("no hay log: %v", err)
	}

	baja, err := Stop([]string{"eDP-1"})
	if err != nil {
		t.Fatalf("Stop: %v", err)
	}
	if len(baja.Stopped) != 1 || baja.Stopped[0].PID != res.PID || baja.Stopped[0].Output != "eDP-1" {
		t.Fatalf("stopped = %+v", baja.Stopped)
	}
	if pidAlive(res.PID) {
		t.Fatalf("el pid %d sigue vivo tras stop", res.PID)
	}
	if _, err := os.Stat(pidPath(dir, "eDP-1")); !errors.Is(err, os.ErrNotExist) {
		t.Fatalf("el pidfile quedó en disco: %v", err)
	}
}

func TestPidfileViejoNoAdoptaUnPidReciclado(t *testing.T) {
	stubMotorVivo(t)
	dir := estadoAislado(t)

	res, err := Apply(ApplyRequest{Kind: KindEngine, ID: "123", Output: "eDP-1"})
	if err != nil {
		t.Fatalf("Apply: %v", err)
	}
	t.Cleanup(func() { matarGrupo(t, res.PID) })

	st := leerPidfile(t, dir, "eDP-1")
	if st.StartTime == 0 {
		t.Fatalf("el pidfile nuevo no anotó starttime: %+v", st)
	}
	// Un pidfile de la sesión anterior con el mismo pid: otro arranque.
	st.StartTime = 1
	if err := writeState(dir, st); err != nil {
		t.Fatalf("writeState: %v", err)
	}

	items, err := Status([]string{"eDP-1"})
	if err != nil || len(items) != 1 || items[0].Alive {
		t.Fatalf("status = %+v, %v: un starttime distinto no es el proceso anterior", items, err)
	}
	baja, err := Stop([]string{"eDP-1"})
	if err != nil {
		t.Fatalf("Stop: %v", err)
	}
	if len(baja.Stopped) != 0 {
		t.Fatalf("stop adoptó el pidfile viejo: %+v", baja.Stopped)
	}
	if !pidAlive(res.PID) {
		t.Fatalf("mató un proceso que no era el del pidfile")
	}
	if _, err := os.Stat(pidPath(dir, "eDP-1")); !errors.Is(err, os.ErrNotExist) {
		t.Fatalf("el pidfile viejo quedó en disco")
	}
}

func TestApplyVideoUsaMpvpaper(t *testing.T) {
	stubVideoVivo(t)
	dir := estadoAislado(t)
	file := filepath.Join(t.TempDir(), "v.mp4")
	if err := os.WriteFile(file, []byte("x"), 0o644); err != nil {
		t.Fatal(err)
	}

	res, err := Apply(ApplyRequest{Kind: KindVideo, File: file, Output: "DP-1"})
	if err != nil {
		t.Fatalf("Apply: %v", err)
	}
	t.Cleanup(func() { matarGrupo(t, res.PID) })
	if res.ID != file {
		t.Fatalf("id = %q: un video local se identifica por su ruta", res.ID)
	}
	st := leerPidfile(t, dir, "DP-1")
	if st.Kind != KindVideo || st.Binary != VideoBin || st.ID != file {
		t.Fatalf("pidfile = %+v", st)
	}
	if _, err := Stop([]string{"DP-1"}); err != nil {
		t.Fatalf("Stop: %v", err)
	}
}

func TestApplySinBinarioNombraElFaltante(t *testing.T) {
	t.Setenv("PATH", t.TempDir())
	estadoAislado(t)
	_, err := Apply(ApplyRequest{Kind: KindEngine, ID: "123", Output: "eDP-1"})
	if err == nil || !strings.Contains(err.Error(), EngineBin) {
		t.Fatalf("error = %v, quería que nombre %s", err, EngineBin)
	}
}

func TestApplyFallaSiElProcesoMuere(t *testing.T) {
	fakeScript(t, EngineBin, "#!/bin/sh\necho 'boom: no display' >&2\nexit 3\n")
	dir := estadoAislado(t)

	_, err := Apply(ApplyRequest{Kind: KindEngine, ID: "123", Output: "eDP-1"})
	if err == nil || !strings.Contains(err.Error(), "murió al arrancar") {
		t.Fatalf("error = %v", err)
	}
	if !strings.Contains(err.Error(), "boom: no display") {
		t.Fatalf("el error no trae la última línea del log: %v", err)
	}
	if _, statErr := os.Stat(pidPath(dir, "eDP-1")); !errors.Is(statErr, os.ErrNotExist) {
		t.Fatalf("un apply fallido no puede dejar pidfile")
	}
}

// TestMain baja la espera de apply: los tests no duermen el default de
// producción (ApplyWaitDefault). Cada caso que necesita la ventana la pide
// con ApplyRequest.Wait.
func TestMain(m *testing.M) {
	applyGrace = 20 * time.Millisecond
	os.Exit(m.Run())
}

// TestApplyDetectaElProcesoQueMuereDentroDeLaEspera es el bug del wallpaper que
// "aplica ok" y a los segundos ya no está: el motor arranca, crea el contexto
// y muere. Con la ventana vieja (400 ms) pasaba por sano.
func TestApplyDetectaElProcesoQueMuereDentroDeLaEspera(t *testing.T) {
	fakeScript(t, EngineBin, "#!/bin/sh\n"+
		"echo 'iniciando escena 3819628960'\n"+
		"sleep 0.1\n"+
		"echo 'fatal: Unknown object type, creating placeholder' >&2\n"+
		"exit 1\n")
	dir := estadoAislado(t)

	_, err := Apply(ApplyRequest{Kind: KindEngine, ID: "3819628960", Output: "HEADLESS-1",
		Wait: 800 * time.Millisecond})
	if err == nil || !strings.Contains(err.Error(), "murió al arrancar") {
		t.Fatalf("error = %v, quería el aviso de proceso muerto", err)
	}
	if !strings.Contains(err.Error(), "fatal: Unknown object type") {
		t.Fatalf("el error no trae la última línea del log: %v", err)
	}
	if strings.Contains(err.Error(), "iniciando escena") {
		t.Fatalf("el error trae una línea vieja del log: %v", err)
	}
	if _, statErr := os.Stat(pidPath(dir, "HEADLESS-1")); !errors.Is(statErr, os.ErrNotExist) {
		t.Fatalf("un apply muerto no puede dejar pidfile")
	}
}

// TestApplyRespetaLaEsperaDelPedido: la ventana del request manda sobre el
// default de producción, y no se duerme de más.
func TestApplyRespetaLaEsperaDelPedido(t *testing.T) {
	if ApplyWaitDefault != 1500*time.Millisecond {
		t.Fatalf("ApplyWaitDefault = %v, quería 1500 ms", ApplyWaitDefault)
	}
	stubMotorVivo(t)
	estadoAislado(t)

	inicio := time.Now()
	res, err := Apply(ApplyRequest{Kind: KindEngine, ID: "1", Output: "eDP-1",
		Wait: 50 * time.Millisecond})
	if err != nil {
		t.Fatalf("Apply: %v", err)
	}
	t.Cleanup(func() { matarGrupo(t, res.PID) })
	if espera := time.Since(inicio); espera > time.Second {
		t.Fatalf("apply tardó %v: no respetó la espera de 50 ms", espera)
	}
	if !pidAlive(res.PID) {
		t.Fatalf("el stub vivo quedó muerto")
	}
}

func TestApplyValidaElRequest(t *testing.T) {
	stubMotorVivo(t)
	estadoAislado(t)
	casos := []struct {
		nombre string
		req    ApplyRequest
		quiere string
	}{
		{"sin salida", ApplyRequest{Kind: KindEngine, ID: "1"}, "--output"},
		{"motor sin id", ApplyRequest{Kind: KindEngine, Output: "eDP-1"}, "--id"},
		{"video sin file", ApplyRequest{Kind: KindVideo, Output: "eDP-1"}, "--file"},
		{"kind inválido", ApplyRequest{Kind: "gif", ID: "1", Output: "eDP-1"}, "kind inválido"},
	}
	for _, c := range casos {
		if _, err := Apply(c.req); err == nil || !strings.Contains(err.Error(), c.quiere) {
			t.Fatalf("%s: error = %v, quería %q", c.nombre, err, c.quiere)
		}
	}
}

func TestApplyReemplazaSoloSuSalida(t *testing.T) {
	stubMotorVivo(t)
	estadoAislado(t)

	primero, err := Apply(ApplyRequest{Kind: KindEngine, ID: "111", Output: "eDP-1"})
	if err != nil {
		t.Fatalf("primer apply: %v", err)
	}
	otro, err := Apply(ApplyRequest{Kind: KindEngine, ID: "222", Output: "DP-1"})
	if err != nil {
		t.Fatalf("segundo apply: %v", err)
	}
	t.Cleanup(func() { matarGrupo(t, otro.PID) })
	tercero, err := Apply(ApplyRequest{Kind: KindEngine, ID: "333", Output: "eDP-1"})
	if err != nil {
		t.Fatalf("tercer apply: %v", err)
	}
	t.Cleanup(func() { matarGrupo(t, tercero.PID) })

	if pidAlive(primero.PID) {
		t.Fatalf("el wallpaper viejo de eDP-1 sigue vivo (%d)", primero.PID)
	}
	if !pidAlive(tercero.PID) || !pidAlive(otro.PID) {
		t.Fatalf("el reemplazo mató otra salida")
	}
	items, err := Status(nil)
	if err != nil || len(items) != 2 {
		t.Fatalf("Status = %v, %v; quería dos filas", items, err)
	}
	if _, err := Stop(nil); err != nil {
		t.Fatalf("Stop: %v", err)
	}
}

func TestStatusDetectaMuerto(t *testing.T) {
	stubMotorVivo(t)
	estadoAislado(t)

	res, err := Apply(ApplyRequest{Kind: KindEngine, ID: "123", Output: "eDP-1"})
	if err != nil {
		t.Fatalf("Apply: %v", err)
	}
	items, err := Status([]string{"eDP-1"})
	if err != nil || len(items) != 1 || !items[0].Alive {
		t.Fatalf("Status = %v, %v; quería vivo", items, err)
	}
	if items[0].PID != res.PID || items[0].Kind != KindEngine || items[0].ID != "123" || items[0].Log == "" {
		t.Fatalf("fila = %+v", items[0])
	}

	matarGrupo(t, res.PID)
	items, err = Status(nil)
	if err != nil || len(items) != 1 || items[0].Alive {
		t.Fatalf("Status = %v, %v; quería muerto", items, err)
	}
}

func TestStatusSinEstadoEsVacio(t *testing.T) {
	estadoAislado(t)
	items, err := Status(nil)
	if err != nil {
		t.Fatalf("Status: %v", err)
	}
	if items == nil || len(items) != 0 {
		t.Fatalf("items = %#v, quería una lista vacía", items)
	}
}

func TestStopSinSalidasBajaTodo(t *testing.T) {
	stubMotorVivo(t)
	estadoAislado(t)

	a, err := Apply(ApplyRequest{Kind: KindEngine, ID: "1", Output: "eDP-1"})
	if err != nil {
		t.Fatalf("apply eDP-1: %v", err)
	}
	b, err := Apply(ApplyRequest{Kind: KindEngine, ID: "2", Output: "DP-1"})
	if err != nil {
		t.Fatalf("apply DP-1: %v", err)
	}
	t.Cleanup(func() {
		matarGrupo(t, a.PID)
		matarGrupo(t, b.PID)
	})
	// El barrido ve sólo estos dos: nada del /proc del usuario.
	aislarBarrido(t, a.PID, b.PID)

	baja, err := Stop(nil)
	if err != nil {
		t.Fatalf("Stop: %v", err)
	}
	if len(baja.Stopped) != 2 {
		t.Fatalf("stopped = %+v, quería dos bajas", baja.Stopped)
	}
	if pidAlive(a.PID) || pidAlive(b.PID) {
		t.Fatalf("quedó un proceso vivo")
	}
}

// esperarIdentificable espera a que /proc/<pid>/cmdline muestre el binario:
// entre fork y exec el cmdline está vacío y un barrido en ese instante saltea
// al proceso, que es lo correcto (no se puede identificar).
func esperarIdentificable(t *testing.T, pid int) {
	t.Helper()
	for i := 0; i < 200; i++ {
		if cmdlineHasBinary(procCmdline(pid), EngineBin) {
			return
		}
		time.Sleep(10 * time.Millisecond)
	}
	t.Fatalf("el fake %d nunca se hizo identificable", pid)
}

func TestStopCuentaLosBarridos(t *testing.T) {
	stubMotorVivo(t)
	estadoAislado(t)
	path, err := exec.LookPath(EngineBin)
	if err != nil {
		t.Fatalf("stub en PATH: %v", err)
	}
	// Un motor sin pidfile (huérfano de otra versión): lo baja el barrido.
	cmd := exec.Command(path, "--screen-root", "DP-9", "--bg", "1")
	cmd.SysProcAttr = &syscall.SysProcAttr{Setsid: true}
	if err := cmd.Start(); err != nil {
		t.Fatalf("lanzar el huérfano: %v", err)
	}
	pid := cmd.Process.Pid
	t.Cleanup(func() { matarGrupo(t, pid) })
	_ = cmd.Process.Release()
	esperarIdentificable(t, pid)
	aislarBarrido(t, pid)

	baja, err := Stop(nil)
	if err != nil {
		t.Fatalf("Stop: %v", err)
	}
	if len(baja.Stopped) != 0 || baja.Swept != 1 {
		t.Fatalf("baja = %+v: quería 0 con pidfile y 1 barrido", baja)
	}
	if pidAlive(pid) {
		t.Fatalf("el huérfano %d sigue vivo", pid)
	}
}

func TestSweepPreservaKeep(t *testing.T) {
	stubMotorVivo(t)
	estadoAislado(t)

	keep, err := Apply(ApplyRequest{Kind: KindEngine, ID: "1", Output: "eDP-1"})
	if err != nil {
		t.Fatalf("apply eDP-1: %v", err)
	}
	drop, err := Apply(ApplyRequest{Kind: KindEngine, ID: "2", Output: "DP-1"})
	if err != nil {
		t.Fatalf("apply DP-1: %v", err)
	}
	t.Cleanup(func() {
		matarGrupo(t, keep.PID)
		matarGrupo(t, drop.PID)
	})
	aislarBarrido(t, keep.PID, drop.PID)

	if _, err := Sweep([]string{"eDP-1"}); err != nil {
		t.Fatalf("Sweep: %v", err)
	}
	if pidAlive(drop.PID) {
		t.Fatalf("el barrido no bajó la salida que no estaba en keep")
	}
	if !pidAlive(keep.PID) {
		t.Fatalf("el barrido mató la salida preservada")
	}
}

func TestSweepNoTocaElWallpaperDeOtroEstado(t *testing.T) {
	stubMotorVivo(t)
	propio := estadoAislado(t)
	ajeno := t.TempDir()
	path, err := exec.LookPath(EngineBin)
	if err != nil {
		t.Fatalf("stub en PATH: %v", err)
	}
	// Un motor lanzado por otro estado (otra sesión): el barrido no es suyo.
	cmd := exec.Command(path, "--screen-root", "DP-1", "--bg", "999")
	cmd.Env = append(os.Environ(), stateEnv+"="+ajeno)
	cmd.SysProcAttr = &syscall.SysProcAttr{Setsid: true}
	if err := cmd.Start(); err != nil {
		t.Fatalf("lanzar el ajeno: %v", err)
	}
	pid := cmd.Process.Pid
	t.Cleanup(func() { matarGrupo(t, pid) })
	_ = cmd.Process.Release()
	esperarIdentificable(t, pid)
	aislarBarrido(t, pid)

	if _, err := Sweep(nil); err != nil {
		t.Fatalf("Sweep: %v", err)
	}
	if !pidAlive(pid) {
		t.Fatalf("el barrido de %s mató el proceso de %s", propio, ajeno)
	}
}

func TestStopBajaElHijoDelWrapper(t *testing.T) {
	dir := t.TempDir()
	hijoPid := filepath.Join(dir, "hijo.pid")
	// El fake es `sh` + `sleep`: el líder muere por TERM y el hijo queda en el
	// mismo grupo. El script anota el pid del hijo para no escanear /proc.
	fakeScript(t, EngineBin, "#!/bin/sh\nsleep 30 &\necho $! > "+hijoPid+"\nwait\n")
	estadoAislado(t)

	res, err := Apply(ApplyRequest{Kind: KindEngine, ID: "123", Output: "eDP-1"})
	if err != nil {
		t.Fatalf("Apply: %v", err)
	}
	t.Cleanup(func() { matarGrupo(t, res.PID) })
	child := esperarPid(t, hijoPid)
	t.Cleanup(func() { matarGrupo(t, child) })
	aislarBarrido(t, res.PID, child)

	if _, err := Stop([]string{"eDP-1"}); err != nil {
		t.Fatalf("Stop: %v", err)
	}
	for i := 0; i < 100; i++ {
		if !pidAlive(res.PID) && !pidAlive(child) {
			return
		}
		time.Sleep(20 * time.Millisecond)
	}
	t.Fatalf("sobrevivieron al stop: líder vivo=%v, hijo vivo=%v", pidAlive(res.PID), pidAlive(child))
}

// esperarPid espera a que un archivo tenga un pid y lo devuelve.
func esperarPid(t *testing.T, path string) int {
	t.Helper()
	for i := 0; i < 200; i++ {
		if b, err := os.ReadFile(path); err == nil {
			if pid, err := strconv.Atoi(strings.TrimSpace(string(b))); err == nil && pid > 1 {
				return pid
			}
		}
		time.Sleep(10 * time.Millisecond)
	}
	t.Fatalf("no apareció el pid en %s", path)
	return 0
}

func TestAncestrosIncluyenAlProcesoYSuPadre(t *testing.T) {
	saltea := ancestorsDe(os.Getpid())
	if !saltea[os.Getpid()] {
		t.Fatalf("la cadena no incluye al propio proceso")
	}
	if ppid := os.Getppid(); ppid > 1 && !saltea[ppid] {
		t.Fatalf("la cadena no incluye al padre (%d)", ppid)
	}
	// El barrido tampoco los toca: `we stop` corre dentro de una shell que
	// puede nombrar el motor en su argv (RA3).
	estadoAislado(t)
	aislarBarrido(t, os.Getpid(), os.Getppid())
	if n, err := Sweep(nil); err != nil || n != 0 {
		t.Fatalf("Sweep = %d, %v: barrió la cadena del propio proceso", n, err)
	}
}

func TestLosStragglersSoloBajanAlBinario(t *testing.T) {
	dir := t.TempDir()
	hijo := filepath.Join(dir, "hijo.pid")
	// Grupo con dos miembros: el líder (el script, que ES el binario) y un
	// hermano que no lo es.
	fakeScript(t, EngineBin, "#!/bin/sh\nsleep 300 &\necho $! > "+hijo+"\nsleep 300\n")
	estadoAislado(t)

	res, err := Apply(ApplyRequest{Kind: KindEngine, ID: "1", Output: "eDP-1"})
	if err != nil {
		t.Fatalf("Apply: %v", err)
	}
	child := esperarPid(t, hijo)
	t.Cleanup(func() {
		matarGrupo(t, res.PID)
		matarGrupo(t, child)
	})
	if procPGID(child) != res.PID {
		t.Fatalf("el hijo (%d) no está en el grupo del líder (%d)", child, res.PID)
	}
	aislarBarrido(t, res.PID, child)

	killGroupStragglers(res.PID, EngineBin)
	// El SIGKILL se ve en /proc en el siguiente tick: se espera al líder.
	for i := 0; i < 100 && pidAlive(res.PID); i++ {
		time.Sleep(10 * time.Millisecond)
	}
	if pidAlive(res.PID) {
		t.Fatalf("no bajó al miembro del grupo que es el binario")
	}
	if !pidAlive(child) {
		t.Fatalf("bajó a un miembro del grupo que no es el binario (RA2)")
	}
}

func TestCmdlineHasBinarySoloMiraElEjecutable(t *testing.T) {
	casos := []struct {
		nombre string
		args   []string
		quiero bool
	}{
		{"el binario", []string{"/usr/bin/linux-wallpaperengine", "--screen-root", "eDP-1"}, true},
		{"script con su nombre", []string{"/bin/sh", "/tmp/x/linux-wallpaperengine", "--screen-root", "eDP-1"}, true},
		{"tail sobre un archivo con ese nombre", []string{"tail", "-f", "/x/linux-wallpaperengine"}, false},
		{"bash -c que lo menciona", []string{"bash", "-c", "sleep 300 # linux-wallpaperengine"}, false},
		{"otro shell con -c", []string{"sh", "-c", "pkill linux-wallpaperengine"}, false},
		{"nombre adentro de un argumento", []string{"/usr/bin/mpv", "file:///x/linux-wallpaperengine"}, false},
		{"vacío", nil, false},
	}
	for _, c := range casos {
		if got := cmdlineHasBinary(c.args, EngineBin); got != c.quiero {
			t.Fatalf("%s: cmdlineHasBinary(%q) = %v, quería %v", c.nombre, c.args, got, c.quiero)
		}
	}
	// Un proceso que no es el motor no expone salida, aunque su argv lo nombre.
	if bin, out := procOutput([]string{"tail", "-f", "/x/linux-wallpaperengine"}); bin != "" || out != "" {
		t.Fatalf("procOutput del tail = (%q, %q), quería vacío", bin, out)
	}
	if bin, out := procOutput([]string{"/usr/bin/linux-wallpaperengine", "--screen-root", "eDP-1", "--bg", "1"}); bin != EngineBin || out != "eDP-1" {
		t.Fatalf("procOutput del motor = (%q, %q)", bin, out)
	}
}

func TestStopNoMataUnProcesoAjeno(t *testing.T) {
	dir := estadoAislado(t)
	// Un proceso vivo que NO es el motor (el pidfile lo dice igual): el
	// cmdline tiene que salvarlo. El test anterior usaba os.Getpid() y moría
	// en el guard sin evaluar nunca la identidad (RM4).
	sleepBin, err := exec.LookPath("sleep")
	if err != nil {
		t.Skipf("sin sleep: %v", err)
	}
	cmd := exec.Command(sleepBin, "300")
	cmd.SysProcAttr = &syscall.SysProcAttr{Setsid: true}
	if err := cmd.Start(); err != nil {
		t.Fatalf("lanzar el sleep: %v", err)
	}
	pid := cmd.Process.Pid
	t.Cleanup(func() { matarGrupo(t, pid) })
	_ = cmd.Process.Release()

	// Starttime correcto: lo único que no matchea es el binario.
	st := ProcState{PID: pid, ID: "123", Output: "eDP-1", Kind: KindEngine,
		Binary: EngineBin, Started: time.Now().Unix(), StartTime: procStartTime(pid)}
	if err := writeState(dir, st); err != nil {
		t.Fatalf("writeState: %v", err)
	}
	baja, err := Stop([]string{"eDP-1"})
	if err != nil {
		t.Fatalf("Stop: %v", err)
	}
	if len(baja.Stopped) != 0 {
		t.Fatalf("mató un proceso ajeno: %+v", baja.Stopped)
	}
	if !pidAlive(pid) {
		t.Fatalf("el proceso ajeno (%d) murió", pid)
	}
	if _, err := os.Stat(pidPath(dir, "eDP-1")); !errors.Is(err, os.ErrNotExist) {
		t.Fatalf("el pidfile tenía que borrarse")
	}
}

func TestSafeNameNoColisiona(t *testing.T) {
	if safeName("eDP/1") == safeName("eDP_1") {
		t.Fatalf("eDP/1 y eDP_1 comparten archivo de estado")
	}
	if safeName("eDP-1") != safeName("eDP-1") {
		t.Fatalf("safeName no es determinístico")
	}
	if !strings.HasSuffix(safeName("eDP-1"), "-"+hash8("eDP-1")) {
		t.Fatalf("safeName no lleva el hash de la salida: %q", safeName("eDP-1"))
	}
	if safeName("") == "" || strings.Contains(safeName(""), string(filepath.Separator)) {
		t.Fatalf("safeName vacío = %q", safeName(""))
	}
}

func TestApplyNoPisaOtraSalidaQueSeLlamaIgual(t *testing.T) {
	stubMotorVivo(t)
	dir := estadoAislado(t)
	a, err := Apply(ApplyRequest{Kind: KindEngine, ID: "1", Output: "eDP/1"})
	if err != nil {
		t.Fatalf("apply eDP/1: %v", err)
	}
	b, err := Apply(ApplyRequest{Kind: KindEngine, ID: "2", Output: "eDP_1"})
	if err != nil {
		t.Fatalf("apply eDP_1: %v", err)
	}
	t.Cleanup(func() {
		matarGrupo(t, a.PID)
		matarGrupo(t, b.PID)
	})
	if pidPath(dir, "eDP/1") == pidPath(dir, "eDP_1") {
		t.Fatalf("las dos salidas comparten pidfile")
	}
	if !pidAlive(a.PID) {
		t.Fatalf("el segundo apply mató la salida con el nombre parecido")
	}
}

func TestPidfileEsJSONConTags(t *testing.T) {
	dir := t.TempDir()
	st := ProcState{PID: 7, ID: "123", Output: "eDP-1", Kind: KindEngine, Started: 1700000000, Binary: EngineBin}
	if err := writeState(dir, st); err != nil {
		t.Fatalf("writeState: %v", err)
	}
	b, err := os.ReadFile(pidPath(dir, "eDP-1"))
	if err != nil {
		t.Fatalf("leer: %v", err)
	}
	var raw map[string]any
	if err := json.Unmarshal(b, &raw); err != nil {
		t.Fatalf("json: %v", err)
	}
	for _, key := range []string{"pid", "id", "output", "kind", "started", "binary", "starttime"} {
		if _, ok := raw[key]; !ok {
			t.Fatalf("falta la clave %q en %s", key, b)
		}
	}
	entries, _ := os.ReadDir(dir)
	for _, e := range entries {
		if strings.HasPrefix(e.Name(), safeName("eDP-1")+".json.") {
			t.Fatalf("quedó el temporal %s", e.Name())
		}
	}
}
