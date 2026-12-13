package docker

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io/fs"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"
)

// El bug que cubren estos tests: `docker stats --no-stream` informa la memoria
// sin page cache y un CPU% sacado de una sola muestra. El consumo real sale del
// cgroup, y el % de CPU de dos lecturas separadas en el tiempo.

// TestMain aísla el archivo de muestras de CPU: los tests no pueden escribir
// en la caché del usuario (BD-01).
func TestMain(m *testing.M) {
	dir, err := os.MkdirTemp("", "docker-cpu-muestras")
	if err != nil {
		fmt.Fprintf(os.Stderr, "no se pudo crear el temporal: %v\n", err)
		os.Exit(1)
	}
	archivoMuestras = filepath.Join(dir, "docker-cpu.json")
	codigo := m.Run()
	os.RemoveAll(dir)
	os.Exit(codigo)
}

// muestrasEnTemporal apunta el archivo de muestras a un temporal del test:
// ningún test puede depender de lo que dejó otro.
func muestrasEnTemporal(t *testing.T) {
	t.Helper()
	anteriorArchivo := archivoMuestras
	archivoMuestras = filepath.Join(t.TempDir(), "docker-cpu.json")
	muCPU.Lock()
	anteriorMapa := prevCPU
	prevCPU = map[string]muestraCPU{}
	muCPU.Unlock()
	t.Cleanup(func() {
		archivoMuestras = anteriorArchivo
		muCPU.Lock()
		prevCPU = anteriorMapa
		muCPU.Unlock()
	})
}

// reiniciarMuestrasCPU deja el mapa de muestras como si fuera un proceso
// nuevo: lo que quedó en memoria se pierde, lo que está en el archivo no.
func reiniciarMuestrasCPU() {
	muCPU.Lock()
	prevCPU = map[string]muestraCPU{}
	muCPU.Unlock()
}

func TestCgroupDesdeContenido(t *testing.T) {
	casos := []struct {
		nombre    string
		contenido string
		ruta      string
		v2        bool
	}{
		{"v2", "0::/system.slice/docker-abc.scope\n", "/system.slice/docker-abc.scope", true},
		{"v1 memoria", "12:memory:/docker/abc\n11:cpu,cpuacct:/docker/abc\n", "/docker/abc", false},
		{"sin datos", "0::/\n", "/", true},
		{"basura", "", "", false},
	}
	for _, caso := range casos {
		t.Run(caso.nombre, func(t *testing.T) {
			ruta, v2 := cgroupDesdeContenido(caso.contenido)
			if ruta != caso.ruta || v2 != caso.v2 {
				t.Errorf("ruta=%q v2=%v, quería %q %v", ruta, v2, caso.ruta, caso.v2)
			}
		})
	}
}

func TestCacheDeMemoryStat(t *testing.T) {
	stat := strings.Join([]string{
		"anon 83165184",
		"file 39788544",
		"inactive_file 37154816",
		"active_file 2637824",
		"slab 1234",
	}, "\n")
	// 37.154.816 + 2.637.824: sólo las líneas de caché de página (no `file`,
	// que casi las duplica).
	if got := cacheDeMemoryStat(stat); got != 39792640 {
		t.Errorf("cache=%d", got)
	}
	if got := cacheDeMemoryStat(""); got != 0 {
		t.Errorf("vacío=%d", got)
	}
}

func TestCPUDeStat(t *testing.T) {
	uso, err := cpuDeStat("usage_usec 34515728\nuser_usec 1\nsystem_usec 2\n")
	if err != nil || uso != 34515728 {
		t.Fatalf("uso=%d err=%v", uso, err)
	}
	if _, err := cpuDeStat("user_usec 1\n"); err == nil {
		t.Fatal("esperaba error sin usage_usec")
	}
}

func TestFormatearBytes(t *testing.T) {
	casos := map[uint64]string{
		512:                    "512B",
		2 * 1024:               "2.0KiB",
		90 * 1024 * 1024:       "90.0MiB",
		3 * 1024 * 1024 * 1024: "3.00GiB",
	}
	for entrada, esperado := range casos {
		if got := formatearBytes(entrada); got != esperado {
			t.Errorf("%d → %q, quería %q", entrada, got, esperado)
		}
	}
}

func TestPctCPU(t *testing.T) {
	muCPU.Lock()
	prevCPU = map[string]muestraCPU{}
	muCPU.Unlock()

	base := time.Unix(1000, 0)
	// Primera lectura: no hay contra qué comparar.
	if _, ok := pctCPU("a", 1_000_000, base); ok {
		t.Fatal("la primera lectura no debe dar %")
	}
	// 2 s después, 0,5 s de CPU más → 25%.
	pct, ok := pctCPU("a", 1_500_000, base.Add(2*time.Second))
	if !ok || pct < 24.9 || pct > 25.1 {
		t.Fatalf("pct=%f ok=%v", pct, ok)
	}
	// Un contenedor que reinicia baja el acumulado: no se inventa el %.
	if _, ok := pctCPU("a", 500_000, base.Add(4*time.Second)); ok {
		t.Fatal("con uso menor al previo no debe dar %")
	}
}

// cgroupDePrueba arma un cgroup v2 falso en un directorio temporal y apunta
// raizCgroup ahí durante el test. Devuelve el directorio del cgroup para que
// el test pueda retocar sus archivos.
func cgroupDePrueba(t *testing.T, memoria, cache, cpu string) string {
	t.Helper()
	return cgroupDePruebaConLimite(t, memoria, cache, cpu, "max")
}

// cgroupDePruebaConLimite es cgroupDePrueba con `memory.max` controlable:
// "max" deja el contenedor sin límite.
func cgroupDePruebaConLimite(t *testing.T, memoria, cache, cpu, limite string) string {
	t.Helper()
	raiz := t.TempDir()
	dir := filepath.Join(raiz, "system.slice", "docker-abc.scope")
	if err := os.MkdirAll(dir, 0o755); err != nil {
		t.Fatal(err)
	}
	escribir := func(nombre, contenido string) {
		if err := os.WriteFile(filepath.Join(dir, nombre), []byte(contenido), 0o644); err != nil {
			t.Fatal(err)
		}
	}
	escribir("memory.current", memoria+"\n")
	escribir("memory.stat", "anon 1\ninactive_file "+cache+"\nactive_file 0\n")
	escribir("cpu.stat", "usage_usec "+cpu+"\n")
	escribir("memory.max", limite+"\n")
	anterior := raizCgroup
	raizCgroup = raiz
	t.Cleanup(func() { raizCgroup = anterior })
	return dir
}

func TestLeerCgroupEn(t *testing.T) {
	cgroupDePrueba(t, "125100032", "37154816", "1000")
	c, ok := leerCgroupEn("/system.slice/docker-abc.scope", true)
	if !ok {
		t.Fatal("no leyó el cgroup de prueba")
	}
	if c.memBytes != 125100032 {
		t.Errorf("mem=%d", c.memBytes)
	}
	if c.cacheBytes != 37154816 {
		t.Errorf("cache=%d", c.cacheBytes)
	}
	if c.cpuUsec != 1000 {
		t.Errorf("cpu=%d", c.cpuUsec)
	}
}

func TestEnriquecerStatsConCgroupFalso(t *testing.T) {
	muestrasEnTemporal(t)
	muCPU.Lock()
	prevCPU = map[string]muestraCPU{}
	muCPU.Unlock()

	cgroupDePrueba(t, "125100032", "37154816", "1000")
	anteriorLectura := leerCgroup
	leerCgroup = func(pid int) (consumo, bool) {
		return leerCgroupEn("/system.slice/docker-abc.scope", true)
	}
	defer func() { leerCgroup = anteriorLectura }()

	fila := []Stat{{ID: "abc123def456", Name: "db", CPUPct: 0.01, MemPct: 1.09, MemUsage: "83.37MiB / 7.445GiB"}}
	run := func(ctx context.Context, args ...string) (string, error) {
		return "abc123def4567890 4242\n", nil
	}
	enriquecerStats(context.Background(), run, fila)
	if !strings.HasPrefix(fila[0].MemUsage, "119.3MiB") {
		t.Errorf("mem=%q, quería el uso real del cgroup", fila[0].MemUsage)
	}
	if fila[0].MemCache != "35.4MiB" {
		t.Errorf("cache=%q", fila[0].MemCache)
	}
}

func TestEnriquecerStatsSinInspectNoRompe(t *testing.T) {
	muestrasEnTemporal(t)
	fila := []Stat{{ID: "abc", Name: "web", MemUsage: "10.0MiB / 1.0GiB", CPUPct: 1}}
	run := func(ctx context.Context, args ...string) (string, error) {
		return "", &fs.PathError{Op: "run", Path: "docker", Err: errors.New("daemon caído")}
	}
	enriquecerStats(context.Background(), run, fila)
	if fila[0].MemUsage != "10.0MiB / 1.0GiB" || fila[0].CPUPct != 1 {
		t.Errorf("los valores de docker stats tienen que quedar: %+v", fila[0])
	}
}

// Las muestras con más de 10 minutos se descartan al guardar: el archivo no
// puede crecer con los ids de contenedores que ya no están (BD-07).
func TestGuardarMuestrasCPUDescartaLasViejas(t *testing.T) {
	muestrasEnTemporal(t)
	base := time.Unix(1000, 0)
	anteriorAhora := ahora
	ahora = func() time.Time { return base }
	defer func() { ahora = anteriorAhora }()

	reiniciarMuestrasCPU()
	muCPU.Lock()
	prevCPU["viejo"] = muestraCPU{uso: 10, cuando: base.Add(-11 * time.Minute)}
	prevCPU["nuevo"] = muestraCPU{uso: 20, cuando: base}
	muCPU.Unlock()

	guardarMuestrasCPU()
	datos, err := os.ReadFile(archivoMuestras)
	if err != nil {
		t.Fatalf("no se guardaron las muestras: %v", err)
	}
	var guardadas map[string]muestraGuardada
	if err := json.Unmarshal(datos, &guardadas); err != nil {
		t.Fatalf("archivo inválido: %v", err)
	}
	if _, ok := guardadas["viejo"]; ok {
		t.Error("la muestra vieja tiene que estar afuera")
	}
	if _, ok := guardadas["nuevo"]; !ok {
		t.Error("la muestra nueva tiene que estar")
	}
	// Y tampoco queda en memoria.
	muCPU.Lock()
	_, quedo := prevCPU["viejo"]
	muCPU.Unlock()
	if quedo {
		t.Error("la muestra vieja tiene que salir de la memoria")
	}
}

// El CPU% del enriquecimiento: dos lecturas separadas en el tiempo con uso
// creciente (BD-06).
func TestEnriquecerStatsCalculaElCPUConDosLecturas(t *testing.T) {
	muestrasEnTemporal(t)
	reiniciarMuestrasCPU()
	dir := cgroupDePrueba(t, "125100032", "37154816", "1000000")
	anteriorLectura := leerCgroup
	leerCgroup = func(pid int) (consumo, bool) {
		return leerCgroupEn("/system.slice/docker-abc.scope", true)
	}
	defer func() { leerCgroup = anteriorLectura }()

	base := time.Unix(1000, 0)
	anteriorAhora := ahora
	ahora = func() time.Time { return base }
	defer func() { ahora = anteriorAhora }()

	run := func(ctx context.Context, args ...string) (string, error) {
		return "abc123def4567890 4242\n", nil
	}

	// Sin muestra previa el CPU de docker no se pisa.
	primera := []Stat{{ID: "abc123def456", Name: "db", CPUPct: 77.7}}
	enriquecerStats(context.Background(), run, primera)
	if primera[0].CPUPct != 77.7 {
		t.Fatalf("sin muestra previa el CPU de docker tiene que quedar: %v", primera[0].CPUPct)
	}

	// 2 s después, 500000µs de CPU más → 25%.
	os.WriteFile(filepath.Join(dir, "cpu.stat"), []byte("usage_usec 1500000\n"), 0o644)
	ahora = func() time.Time { return base.Add(2 * time.Second) }
	segunda := []Stat{{ID: "abc123def456", Name: "db", CPUPct: 77.7}}
	enriquecerStats(context.Background(), run, segunda)
	if segunda[0].CPUPct < 24.9 || segunda[0].CPUPct > 25.1 {
		t.Fatalf("cpu=%v, quería 25", segunda[0].CPUPct)
	}
}

// El límite se formatea como docker: "256MiB", sin decimales.
func TestFormatearLimite(t *testing.T) {
	casos := map[uint64]string{
		0:          "0B",
		1024:       "1KiB",
		268435456:  "256MiB",
		1073741824: "1GiB",
		1500000:    "1.4MiB",
	}
	for entrada, esperado := range casos {
		if got := formatearLimite(entrada); got != esperado {
			t.Errorf("%d → %q, quería %q", entrada, got, esperado)
		}
	}
}

// `memory.max` dice "max" si no hay límite, y un número si lo hay.
func TestLeerLimite(t *testing.T) {
	dir := t.TempDir()
	casos := []struct {
		nombre, contenido string
		quiere            uint64
		ok                bool
	}{
		{"numero", "268435456\n", 268435456, true},
		{"max", "max\n", 0, false},
		{"vacio", "\n", 0, false},
		{"basura", "mucho\n", 0, false},
		{"cero", "0\n", 0, false},
	}
	for _, caso := range casos {
		t.Run(caso.nombre, func(t *testing.T) {
			ruta := filepath.Join(dir, caso.nombre)
			if err := os.WriteFile(ruta, []byte(caso.contenido), 0o644); err != nil {
				t.Fatal(err)
			}
			valor, ok := leerLimite(ruta)
			if ok != caso.ok || valor != caso.quiere {
				t.Errorf("valor=%d ok=%v, quería %d %v", valor, ok, caso.quiere, caso.ok)
			}
		})
	}
	// Un archivo que no existe tampoco es un límite.
	if _, ok := leerLimite(filepath.Join(dir, "no-existe")); ok {
		t.Error("un archivo ausente no es un límite")
	}
}

// Sin archivo de muestras no hay nada que leer ni que guardar.
func TestMuestrasCPUSinArchivo(t *testing.T) {
	anterior := archivoMuestras
	archivoMuestras = ""
	t.Cleanup(func() { archivoMuestras = anterior })
	reiniciarMuestrasCPU()
	cargarMuestrasCPU()
	guardarMuestrasCPU()
	muCPU.Lock()
	defer muCPU.Unlock()
	if len(prevCPU) != 0 {
		t.Errorf("sin archivo no hay muestras: %v", prevCPU)
	}
}

// Un archivo de muestras corrupto no puede voltear el enrichment.
func TestCargarMuestrasCPUConArchivoBasura(t *testing.T) {
	muestrasEnTemporal(t)
	if err := os.WriteFile(archivoMuestras, []byte("no es json"), 0o644); err != nil {
		t.Fatal(err)
	}
	reiniciarMuestrasCPU()
	cargarMuestrasCPU()
	muCPU.Lock()
	defer muCPU.Unlock()
	if len(prevCPU) != 0 {
		t.Errorf("un archivo inválido no deja muestras: %v", prevCPU)
	}
}

// Sin filas o sin ids no hay nada que enriquecer.
func TestEnriquecerStatsSinFilasOSinIds(t *testing.T) {
	muestrasEnTemporal(t)
	run := func(ctx context.Context, args ...string) (string, error) {
		return "", errors.New("no se debe llamar a docker")
	}
	enriquecerStats(context.Background(), run, nil)
	enriquecerStats(context.Background(), run, []Stat{{Name: "sin id"}})
}

// cgroupV1DePrueba arma un cgroup v1 falso: memoria bajo `memory/` y CPU
// bajo `cpu,cpuacct/` (o bajo `cpuacct/`). Si `controlador` es "", no deja
// ningún archivo de CPU: el dato tiene que faltar.
func cgroupV1DePrueba(t *testing.T, memoria, cpu string, controlador string) {
	t.Helper()
	raiz := t.TempDir()
	ruta := "/docker/abc"
	dirMem := filepath.Join(raiz, "memory", ruta)
	if err := os.MkdirAll(dirMem, 0o755); err != nil {
		t.Fatal(err)
	}
	escribir := func(dir, nombre, contenido string) {
		if err := os.WriteFile(filepath.Join(dir, nombre), []byte(contenido), 0o644); err != nil {
			t.Fatal(err)
		}
	}
	escribir(dirMem, "memory.usage_in_bytes", memoria+"\n")
	escribir(dirMem, "memory.limit_in_bytes", "9223372036854771712\n")
	if controlador != "" {
		dirCPU := filepath.Join(raiz, controlador, ruta)
		if err := os.MkdirAll(dirCPU, 0o755); err != nil {
			t.Fatal(err)
		}
		escribir(dirCPU, "cpuacct.usage", cpu+"\n")
	}
	anterior := raizCgroup
	raizCgroup = raiz
	t.Cleanup(func() { raizCgroup = anterior })
}

// En v1 el CPU se busca bajo `cpu,cpuacct` (BD-05).
func TestLeerCgroupEnV1BuscaElControladorCpuAcct(t *testing.T) {
	cgroupV1DePrueba(t, "1048576", "2000000", "cpu,cpuacct")
	c, ok := leerCgroupEn("/docker/abc", false)
	if !ok {
		t.Fatal("no leyó el cgroup v1 de prueba")
	}
	if c.cpuUsec != 2000 {
		t.Errorf("cpu=%d, quería 2000", c.cpuUsec)
	}
	if !c.cpuOK {
		t.Error("la muestra de CPU tiene que estar marcada como presente")
	}
}

// El mismo cgroup con el controlador montado como `cpuacct` también sirve.
func TestLeerCgroupEnV1BuscaElControladorCpuAcctSuelto(t *testing.T) {
	cgroupV1DePrueba(t, "1048576", "3000000", "cpuacct")
	c, ok := leerCgroupEn("/docker/abc", false)
	if !ok {
		t.Fatal("no leyó el cgroup v1 de prueba")
	}
	if c.cpuUsec != 3000 || !c.cpuOK {
		t.Errorf("cpu=%d ok=%v", c.cpuUsec, c.cpuOK)
	}
}

// Sin archivo de CPU el dato tiene que faltar, no valer cero (BD-05).
func TestEnriquecerStatsSinCPUNoPisaElCPUDeDocker(t *testing.T) {
	muestrasEnTemporal(t)
	cgroupV1DePrueba(t, "1048576", "0", "")
	anteriorLectura := leerCgroup
	leerCgroup = func(pid int) (consumo, bool) {
		return leerCgroupEn("/docker/abc", false)
	}
	defer func() { leerCgroup = anteriorLectura }()

	fila := []Stat{{ID: "abc123def456", Name: "db", CPUPct: 33.5}}
	run := func(ctx context.Context, args ...string) (string, error) {
		return "abc123def4567890 4242\n", nil
	}
	enriquecerStats(context.Background(), run, fila)
	if fila[0].CPUPct != 33.5 {
		t.Errorf("cpu=%v, el valor de docker tiene que quedar", fila[0].CPUPct)
	}
}

// `Enriched` distingue la fila que salió del cgroup de la que quedó con
// los números de `docker stats` (BD-04).
func TestEnriquecerStatsMarcaLasFilasEnriquecidas(t *testing.T) {
	muestrasEnTemporal(t)
	cgroupDePrueba(t, "125100032", "37154816", "1000")
	anteriorLectura := leerCgroup
	leerCgroup = func(pid int) (consumo, bool) {
		return leerCgroupEn("/system.slice/docker-abc.scope", true)
	}
	defer func() { leerCgroup = anteriorLectura }()

	filas := []Stat{
		{ID: "abc123def456", Name: "db"},
		{ID: "muerto123456", Name: "muerto"},
	}
	run := func(ctx context.Context, args ...string) (string, error) {
		return "abc123def4567890 4242\n", nil
	}
	enriquecerStats(context.Background(), run, filas)
	if !filas[0].Enriched {
		t.Error("la fila leída del cgroup tiene que estar enriquecida")
	}
	if filas[1].Enriched {
		t.Error("la fila sin pid no se enriqueció: no puede estar marcada")
	}
}

// Con límite en el cgroup, el denominador es el del contenedor y no el
// MemTotal del host (BD-03).
func TestEnriquecerStatsUsaElLimiteDelCgroup(t *testing.T) {
	muestrasEnTemporal(t)
	cgroupDePruebaConLimite(t, "125100032", "37154816", "1000", "268435456")
	anteriorLectura := leerCgroup
	leerCgroup = func(pid int) (consumo, bool) {
		return leerCgroupEn("/system.slice/docker-abc.scope", true)
	}
	defer func() { leerCgroup = anteriorLectura }()

	fila := []Stat{{ID: "abc123def456", Name: "db", MemPct: 1.09, MemUsage: "83.37MiB / 7.445GiB"}}
	run := func(ctx context.Context, args ...string) (string, error) {
		return "abc123def4567890 4242\n", nil
	}
	enriquecerStats(context.Background(), run, fila)
	if fila[0].MemUsage != "119.3MiB / 256MiB" {
		t.Errorf("mem=%q, quería el límite del cgroup", fila[0].MemUsage)
	}
	// 125100032 de 268435456 → 46.6%.
	if fila[0].MemPct < 46.6 || fila[0].MemPct > 46.7 {
		t.Errorf("memPct=%v, quería 46.6", fila[0].MemPct)
	}
}

// Sin límite ("max") se cae al MemTotal del host.
func TestEnriquecerStatsSinLimiteUsaElTotalDelHost(t *testing.T) {
	muestrasEnTemporal(t)
	cgroupDePrueba(t, "125100032", "37154816", "1000")
	anteriorLectura := leerCgroup
	leerCgroup = func(pid int) (consumo, bool) {
		return leerCgroupEn("/system.slice/docker-abc.scope", true)
	}
	defer func() { leerCgroup = anteriorLectura }()

	fila := []Stat{{ID: "abc123def456", Name: "db", MemUsage: "83.37MiB / 7.445GiB"}}
	run := func(ctx context.Context, args ...string) (string, error) {
		return "abc123def4567890 4242\n", nil
	}
	enriquecerStats(context.Background(), run, fila)
	total := memoriaDelHost()
	if total == 0 {
		t.Skip("sin /proc/meminfo")
	}
	quiere := "119.3MiB / " + formatearBytes(total)
	if fila[0].MemUsage != quiere {
		t.Errorf("mem=%q, quería %q", fila[0].MemUsage, quiere)
	}
}

// Las muestras de CPU se guardan en el archivo y se vuelven a cargar: el
// proceso del panel es nuevo en cada invocación (BD-01).
func TestEnriquecerStatsPersisteLasMuestrasDeCPU(t *testing.T) {
	muestrasEnTemporal(t)
	dir := cgroupDePrueba(t, "125100032", "37154816", "1000000")
	anteriorLectura := leerCgroup
	leerCgroup = func(pid int) (consumo, bool) {
		return leerCgroupEn("/system.slice/docker-abc.scope", true)
	}
	defer func() { leerCgroup = anteriorLectura }()

	reloj := time.Unix(1000, 0)
	anteriorAhora := ahora
	ahora = func() time.Time { return reloj }
	defer func() { ahora = anteriorAhora }()

	run := func(ctx context.Context, args ...string) (string, error) {
		return "abc123def4567890 4242\n", nil
	}

	// Primera corrida: no hay muestra previa, el CPU de docker queda.
	primera := []Stat{{ID: "abc123def456", Name: "db", CPUPct: 12.34}}
	enriquecerStats(context.Background(), run, primera)
	if primera[0].CPUPct != 12.34 {
		t.Fatalf("sin muestra previa no se debe pisar el CPU: %v", primera[0].CPUPct)
	}

	// La muestra quedó en el archivo.
	datos, err := os.ReadFile(archivoMuestras)
	if err != nil {
		t.Fatalf("no se guardaron las muestras: %v", err)
	}
	var guardadas map[string]muestraGuardada
	if err := json.Unmarshal(datos, &guardadas); err != nil {
		t.Fatalf("archivo inválido: %v", err)
	}
	if g, ok := guardadas["abc123def456"]; !ok || g.Uso != 1000000 {
		t.Fatalf("muestra guardada=%+v", guardadas)
	}

	// Corrida siguiente, proceso nuevo: la memoria se reinicia pero el
	// archivo no.
	reiniciarMuestrasCPU()
	os.WriteFile(filepath.Join(dir, "cpu.stat"), []byte("usage_usec 1500000\n"), 0o644)
	reloj = reloj.Add(2 * time.Second)
	segunda := []Stat{{ID: "abc123def456", Name: "db", CPUPct: 12.34}}
	enriquecerStats(context.Background(), run, segunda)
	// 500000µs de CPU en 2s → 25%.
	if segunda[0].CPUPct < 24.9 || segunda[0].CPUPct > 25.1 {
		t.Fatalf("cpu=%v, quería 25", segunda[0].CPUPct)
	}
}

// Un `docker inspect` con un id que ya no existe sale con codigo 1 pero
// imprime las filas que si existen: el enriquecimiento de las otras no se
// puede perder (BD-02).
func TestEnriquecerStatsConInspectParcialNoAbortaLasFilas(t *testing.T) {
	muestrasEnTemporal(t)
	cgroupDePrueba(t, "125100032", "37154816", "1000")
	anteriorLectura := leerCgroup
	leerCgroup = func(pid int) (consumo, bool) {
		return leerCgroupEn("/system.slice/docker-abc.scope", true)
	}
	defer func() { leerCgroup = anteriorLectura }()

	filas := []Stat{
		{ID: "abc123def456", Name: "db", MemUsage: "2.5MiB / 7.44GiB"},
		{ID: "muerto123456", Name: "muerto", MemUsage: "1.0MiB / 7.44GiB"},
	}
	run := func(ctx context.Context, args ...string) (string, error) {
		return "abc123def4567890 4242\n", &fs.PathError{Op: "run", Path: "docker", Err: errors.New("no such object")}
	}
	enriquecerStats(context.Background(), run, filas)
	if !strings.HasPrefix(filas[0].MemUsage, "119.3MiB") {
		t.Errorf("la fila que si se pudo inspeccionar tiene que enriquecerse: %q", filas[0].MemUsage)
	}
	if filas[1].MemUsage != "1.0MiB / 7.44GiB" {
		t.Errorf("la fila sin pid tiene que quedar como la informo docker: %q", filas[1].MemUsage)
	}
}

// Dos procesos a la vez se pisan el archivo de muestras: al guardar se
// relee el archivo y se mergea por id, quedandose con la muestra mas
// reciente. Si no, el archivo retrocede en el tiempo (RB-03).
func TestGuardarMuestrasCPUMergeaConElArchivo(t *testing.T) {
	muestrasEnTemporal(t)
	base := time.Unix(1000, 0)
	anteriorAhora := ahora
	ahora = func() time.Time { return base }
	defer func() { ahora = anteriorAhora }()

	// Otro proceso dejo en el archivo una muestra mas reciente.
	enDisco := map[string]muestraGuardada{
		"abc123def456": {Uso: 2_000_000, Cuando: base.Add(10 * time.Second).UnixMicro()},
		"otro":         {Uso: 5, Cuando: base.Add(5 * time.Second).UnixMicro()},
	}
	datos, err := json.Marshal(enDisco)
	if err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(archivoMuestras, datos, 0o644); err != nil {
		t.Fatal(err)
	}

	// Este proceso tiene en memoria una muestra mas vieja del mismo id.
	reiniciarMuestrasCPU()
	muCPU.Lock()
	prevCPU["abc123def456"] = muestraCPU{uso: 1_500_000, cuando: base.Add(5 * time.Second)}
	muCPU.Unlock()

	guardarMuestrasCPU()

	datos, err = os.ReadFile(archivoMuestras)
	if err != nil {
		t.Fatalf("no se guardaron las muestras: %v", err)
	}
	var guardadas map[string]muestraGuardada
	if err := json.Unmarshal(datos, &guardadas); err != nil {
		t.Fatalf("archivo invalido: %v", err)
	}
	if g, ok := guardadas["abc123def456"]; !ok || g.Uso != 2_000_000 {
		t.Errorf("muestra=%+v, tiene que quedar la mas reciente (la del archivo)", g)
	}
	if _, ok := guardadas["otro"]; !ok {
		t.Error("la muestra del otro proceso no se puede perder")
	}
}

// La ventana de 10 minutos tambien se aplica al cargar: una muestra vieja
// no sirve para el delta (RB-01).
func TestCargarMuestrasCPUDescartaLasViejas(t *testing.T) {
	muestrasEnTemporal(t)
	base := time.Unix(1000, 0)
	anteriorAhora := ahora
	ahora = func() time.Time { return base }
	defer func() { ahora = anteriorAhora }()

	guardadas := map[string]muestraGuardada{
		"viejo":  {Uso: 10, Cuando: base.Add(-11 * time.Minute).UnixMicro()},
		"nuevo":  {Uso: 20, Cuando: base.Add(-time.Minute).UnixMicro()},
		"futuro": {Uso: 30, Cuando: base.Add(time.Minute).UnixMicro()},
	}
	datos, err := json.Marshal(guardadas)
	if err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(archivoMuestras, datos, 0o644); err != nil {
		t.Fatal(err)
	}

	reiniciarMuestrasCPU()
	cargarMuestrasCPU()
	muCPU.Lock()
	defer muCPU.Unlock()
	if _, ok := prevCPU["viejo"]; ok {
		t.Error("la muestra vieja no se puede usar: la ventana tambien aplica al cargar")
	}
	if _, ok := prevCPU["futuro"]; ok {
		t.Error("una muestra del futuro no se puede usar: el reloj fue hacia atras")
	}
	if _, ok := prevCPU["nuevo"]; !ok {
		t.Error("la muestra dentro de la ventana tiene que estar")
	}
}

// Con el reloj hacia atras la muestra no se persiste: si quedara en el
// archivo, la corrida siguiente calcularia el delta sobre una ventana
// enorme (RB-02).
func TestPctCPUConRelojAtrasNoPersisteLaMuestra(t *testing.T) {
	muestrasEnTemporal(t)
	base := time.Unix(1000, 0)
	anteriorAhora := ahora
	ahora = func() time.Time { return base }
	defer func() { ahora = anteriorAhora }()

	reiniciarMuestrasCPU()
	muCPU.Lock()
	prevCPU["a"] = muestraCPU{uso: 1_000_000, cuando: base}
	muCPU.Unlock()

	// El reloj se atrasa una hora: la muestra es anterior a la previa.
	if _, ok := pctCPU("a", 2_000_000, base.Add(-time.Hour)); ok {
		t.Fatal("con el reloj hacia atras no hay porcentaje")
	}
	muCPU.Lock()
	previa, quedo := prevCPU["a"]
	muCPU.Unlock()
	if !quedo || previa.cuando != base || previa.uso != 1_000_000 {
		t.Errorf("la muestra previa tiene que quedar intacta: %+v", previa)
	}

	// Y una muestra en el futuro tampoco se persiste.
	if _, ok := pctCPU("b", 3_000_000, base.Add(time.Hour)); ok {
		t.Fatal("una muestra del futuro no da porcentaje")
	}
	muCPU.Lock()
	_, hayB := prevCPU["b"]
	muCPU.Unlock()
	if hayB {
		t.Error("una muestra del futuro no se puede persistir")
	}
}

// En cgroup v1 real, sin límite, `memory.limit_in_bytes` vale
// 9223372036854771712 (no "max"): es un número enorme y el guard
// `c.memLimit <= total` lo descarta. Si el guard desaparece, ese número
// pasa a ser el denominador y el MemUsage sale "1.0MiB /
// 9007199254740988KiB" (RB-04).
func TestEnriquecerStatsConLimiteRealDeV1UsaElTotalDelHost(t *testing.T) {
	muestrasEnTemporal(t)
	cgroupV1DePrueba(t, "1048576", "0", "")
	anteriorLectura := leerCgroup
	leerCgroup = func(pid int) (consumo, bool) {
		return leerCgroupEn("/docker/abc", false)
	}
	defer func() { leerCgroup = anteriorLectura }()

	fila := []Stat{{ID: "abc123def456", Name: "db", MemUsage: "83.37MiB / 7.445GiB"}}
	run := func(ctx context.Context, args ...string) (string, error) {
		return "abc123def4567890 4242\n", nil
	}
	enriquecerStats(context.Background(), run, fila)
	total := memoriaDelHost()
	if total == 0 {
		t.Skip("sin /proc/meminfo")
	}
	quiere := "1.0MiB / " + formatearBytes(total)
	if fila[0].MemUsage != quiere {
		t.Errorf("mem=%q, quería %q: el límite real de v1 no puede ser el denominador", fila[0].MemUsage, quiere)
	}
	if strings.Contains(fila[0].MemUsage, "9007199254740988KiB") {
		t.Errorf("mem=%q: el límite de v1 sin límite se coló en el denominador", fila[0].MemUsage)
	}
}

// En una instalación limpia el directorio de caché no existe: guardar las
// muestras tiene que crearlo. Sin el MkdirAll, os.CreateTemp falla y no
// queda ninguna muestra: el CPU% del cgroup nunca llega al panel (RB-05).
func TestGuardarMuestrasCPUCreaElDirectorioDeCache(t *testing.T) {
	cache := filepath.Join(t.TempDir(), "cache-inexistente")
	t.Setenv("XDG_CACHE_HOME", cache)
	ruta := rutaArchivoMuestras()
	if ruta == "" {
		t.Fatal("no se pudo resolver la ruta del archivo de muestras")
	}
	dir := filepath.Dir(ruta)
	if _, err := os.Stat(dir); !os.IsNotExist(err) {
		t.Fatalf("el directorio %q tiene que no existir antes de guardar: %v", dir, err)
	}
	anteriorArchivo := archivoMuestras
	anteriorMapa := prevCPU
	archivoMuestras = ruta
	muCPU.Lock()
	prevCPU = map[string]muestraCPU{}
	muCPU.Unlock()
	t.Cleanup(func() {
		archivoMuestras = anteriorArchivo
		muCPU.Lock()
		prevCPU = anteriorMapa
		muCPU.Unlock()
	})

	muCPU.Lock()
	prevCPU["abc123def456"] = muestraCPU{uso: 1_000_000, cuando: ahora()}
	muCPU.Unlock()
	guardarMuestrasCPU()

	datos, err := os.ReadFile(ruta)
	if err != nil {
		t.Fatalf("guardarMuestrasCPU tiene que crear el directorio y dejar el archivo: %v", err)
	}
	var guardadas map[string]muestraGuardada
	if err := json.Unmarshal(datos, &guardadas); err != nil {
		t.Fatalf("archivo invalido: %v", err)
	}
	if g, ok := guardadas["abc123def456"]; !ok || g.Uso != 1_000_000 {
		t.Errorf("muestra=%+v, tiene que quedar guardada", g)
	}
}

// Sin /proc/meminfo no hay denominador: la fila conserva el MemUsage que
// informó docker (con su " / X") en vez de quedar el número pelado, y
// `Enriched` queda en false porque no se aplicó la memoria del cgroup
// (RB-06).
func TestEnriquecerStatsSinTotalConservaElMemUsageDeDocker(t *testing.T) {
	muestrasEnTemporal(t)
	cgroupDePrueba(t, "125100032", "37154816", "1000")
	anteriorLectura := leerCgroup
	leerCgroup = func(pid int) (consumo, bool) {
		return leerCgroupEn("/system.slice/docker-abc.scope", true)
	}
	defer func() { leerCgroup = anteriorLectura }()
	anteriorTotal := memoriaDelHost
	memoriaDelHost = func() uint64 { return 0 }
	defer func() { memoriaDelHost = anteriorTotal }()

	fila := []Stat{{ID: "abc123def456", Name: "db", MemPct: 1.09, MemUsage: "83.37MiB / 7.445GiB"}}
	run := func(ctx context.Context, args ...string) (string, error) {
		return "abc123def4567890 4242\n", nil
	}
	enriquecerStats(context.Background(), run, fila)
	if fila[0].MemUsage != "83.37MiB / 7.445GiB" {
		t.Errorf("mem=%q, tenía que quedar como la informó docker (con su \" / X\")", fila[0].MemUsage)
	}
	if fila[0].MemPct != 1.09 {
		t.Errorf("memPct=%v, el de docker tiene que quedar", fila[0].MemPct)
	}
	if fila[0].Enriched {
		t.Error("sin denominador no se aplicó la memoria del cgroup: no puede estar enriquecida")
	}
}
