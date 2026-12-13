package docker

import (
	"context"
	"encoding/json"
	"fmt"
	"os"
	"path/filepath"
	"strconv"
	"strings"
	"sync"
	"time"
)

// El problema que resuelve este archivo:
//
//	`docker stats --no-stream` toma UNA muestra. El CPU% que informa es el
//	delta contra la muestra anterior que guarda el daemon (si no hay, 0%), y
//	la memoria descuenta el page cache (`inactive_file`). Un contenedor con
//	una base de datos que tiene 2 GB en caché de páginas aparece con 400 MB.
//
// Por eso el consumo real se lee del cgroup del proceso: `memory.current`
// incluye la caché (es el número que muestran Portainer y `docker stats` en
// vivo con la columna de memoria del sistema) y `cpu.stat` da el tiempo de
// CPU acumulado, del que se saca el % con dos lecturas.

const raizCgroupPorDefecto = "/sys/fs/cgroup"

var (
	raizCgroup = raizCgroupPorDefecto
	ahora      = time.Now // inyectable en los tests

	muCPU   sync.Mutex
	prevCPU = map[string]muestraCPU{}
)

// archivoMuestras es donde viven las muestras de CPU entre corridas: el
// panel corre `b3l0w docker stats` en un proceso nuevo cada pocos segundos,
// así que la muestra anterior tiene que sobrevivir al proceso (BD-01).
// Es una variable para que los tests la apunten a un directorio temporal.
var archivoMuestras = rutaArchivoMuestras()

func rutaArchivoMuestras() string {
	dir, err := os.UserCacheDir()
	if err != nil {
		return ""
	}
	return filepath.Join(dir, "b3l0w", "docker-cpu.json")
}

// muestraCPU guarda la lectura anterior para calcular el delta.
type muestraCPU struct {
	uso    uint64
	cuando time.Time
}

// ventanaMuestras es cuánto se guarda una muestra de CPU: pasado ese
// tiempo el contenedor ya no está y la muestra no sirve para nada (BD-07).
const ventanaMuestras = 10 * time.Minute

// muestraGuardada es una muestra de CPU en disco: el instante va en
// microsegundos epoch, para no depender del formato de time.Time.
type muestraGuardada struct {
	Uso    uint64 `json:"uso"`
	Cuando int64  `json:"cuando"`
}

// consumo es lo que se lee del cgroup de un contenedor.
type consumo struct {
	memBytes   uint64 // memory.current: incluye page cache
	cacheBytes uint64 // inactive_file + active_file dentro de lo anterior
	memLimit   uint64 // memory.max (v2) o memory.limit_in_bytes (v1): 0 = sin límite
	cpuUsec    uint64 // cpu.stat usage_usec, o cpuacct.usage/1000 en v1
	cpuOK      bool   // hay muestra de CPU: si no, no se toca el CPU de docker
	v2         bool
}

// cgroupDesdeContenido saca la ruta del cgroup de un /proc/<pid>/cgroup. En
// cgroup v2 hay una sola línea `0::/ruta`; en v1 la de memoria es
// `N:memory:/ruta`.
func cgroupDesdeContenido(contenido string) (ruta string, v2 bool) {
	for _, linea := range strings.Split(contenido, "\n") {
		partes := strings.SplitN(strings.TrimSpace(linea), ":", 3)
		if len(partes) != 3 {
			continue
		}
		if partes[0] == "0" && partes[1] == "" {
			return partes[2], true
		}
		if ruta == "" && (partes[1] == "memory" || partes[1] == "cpuacct,cpu") {
			ruta = partes[2]
		}
	}
	return ruta, false
}

// leerCgroup devuelve el consumo del proceso, o ok=false si no se puede leer
// (rootless sin permisos, cgroup montado distinto, contenedor que ya murió).
// Es una variable para que los tests puedan sustituirla.
var leerCgroup = leerCgroupDePid

func leerCgroupDePid(pid int) (consumo, bool) {
	if pid <= 0 {
		return consumo{}, false
	}
	crudo, err := os.ReadFile(fmt.Sprintf("/proc/%d/cgroup", pid))
	if err != nil {
		return consumo{}, false
	}
	ruta, v2 := cgroupDesdeContenido(string(crudo))
	if ruta == "" {
		return consumo{}, false
	}
	return leerCgroupEn(ruta, v2)
}

// leerCgroupEn lee un cgroup por su ruta dentro de raizCgroup. Separado de
// leerCgroup para poder probarlo con un cgroup de mentira.
func leerCgroupEn(ruta string, v2 bool) (consumo, bool) {
	if v2 {
		base := raizCgroup + ruta
		mem, err := leerUint(base + "/memory.current")
		if err != nil {
			return consumo{}, false
		}
		c := consumo{memBytes: mem, v2: true}
		if datos, err := os.ReadFile(base + "/memory.stat"); err == nil {
			c.cacheBytes = cacheDeMemoryStat(string(datos))
		}
		// El límite del contenedor manda sobre el total del host: con
		// `--memory=256m` el porcentaje es contra 256MiB, no contra los
		// GiB de la máquina (BD-03).
		if limite, ok := leerLimite(base + "/memory.max"); ok {
			c.memLimit = limite
		}
		if uso, err := cpuDeStat(string(leerTexto(base + "/cpu.stat"))); err == nil {
			c.cpuUsec = uso
			c.cpuOK = true
		}
		return c, true
	}
	base := raizCgroup + "/memory" + ruta
	mem, err := leerUint(base + "/memory.usage_in_bytes")
	if err != nil {
		return consumo{}, false
	}
	c := consumo{memBytes: mem}
	// En v1 el límite vive junto a la memoria (BD-03).
	if limite, ok := leerLimite(base + "/memory.limit_in_bytes"); ok {
		c.memLimit = limite
	}
	// cgroup v1: la caché sale de memory.stat (multilínea); se omite, el
	// número principal ya es el usage real.
	// En v1 el controlador de CPU se monta como `cpu,cpuacct` o como
	// `cpuacct`: se prueban los dos (BD-05).
	for _, controlador := range []string{"cpu,cpuacct", "cpuacct"} {
		if uso, err := leerUint(raizCgroup + "/" + controlador + ruta + "/cpuacct.usage"); err == nil {
			c.cpuUsec = uso / 1000 // ns → µs
			c.cpuOK = true
			break
		}
	}
	return c, true
}

// cacheDeMemoryStat suma las líneas de page cache de memory.stat.
func cacheDeMemoryStat(datos string) uint64 {
	var total uint64
	for _, linea := range strings.Split(datos, "\n") {
		campos := strings.Fields(linea)
		if len(campos) != 2 {
			continue
		}
		if campos[0] == "inactive_file" || campos[0] == "active_file" || campos[0] == "cache" {
			if n, err := strconv.ParseUint(campos[1], 10, 64); err == nil {
				total += n
			}
		}
	}
	return total
}

// cpuDeStat lee `usage_usec` de un cpu.stat de cgroup v2.
func cpuDeStat(datos string) (uint64, error) {
	for _, linea := range strings.Split(datos, "\n") {
		campos := strings.Fields(linea)
		if len(campos) == 2 && campos[0] == "usage_usec" {
			return strconv.ParseUint(campos[1], 10, 64)
		}
	}
	return 0, fmt.Errorf("cpu.stat sin usage_usec")
}

func leerTexto(ruta string) []byte {
	datos, _ := os.ReadFile(ruta)
	return datos
}

// leerLimite lee el límite de memoria del cgroup: `memory.max` en v2 (un
// número o la palabra "max") y `memory.limit_in_bytes` en v1. Si no hay
// archivo, o dice "max", no hay límite.
func leerLimite(ruta string) (uint64, bool) {
	datos, err := os.ReadFile(ruta)
	if err != nil {
		return 0, false
	}
	texto := strings.TrimSpace(string(datos))
	if texto == "max" || texto == "" {
		return 0, false
	}
	valor, err := strconv.ParseUint(texto, 10, 64)
	if err != nil || valor == 0 {
		return 0, false
	}
	return valor, true
}

func leerUint(ruta string) (uint64, error) {
	datos, err := os.ReadFile(ruta)
	if err != nil {
		return 0, err
	}
	return strconv.ParseUint(strings.TrimSpace(string(datos)), 10, 64)
}

// cargarMuestrasCPU deja en prevCPU las muestras de la corrida anterior.
// Las que ya están en memoria (más nuevas) no se pisan.
func cargarMuestrasCPU() {
	if archivoMuestras == "" {
		return
	}
	datos, err := os.ReadFile(archivoMuestras)
	if err != nil {
		return
	}
	var guardadas map[string]muestraGuardada
	if err := json.Unmarshal(datos, &guardadas); err != nil {
		return
	}
	muCPU.Lock()
	defer muCPU.Unlock()
	corte := ahora()
	for id, g := range guardadas {
		if _, hay := prevCPU[id]; hay {
			continue
		}
		m := time.UnixMicro(g.Cuando)
		// La ventana de muestras se aplica tambien al cargar (RB-01): una
		// muestra vieja no sirve para el delta, y una muestra en el futuro
		// delata un reloj que fue hacia atras.
		if corte.Sub(m) > ventanaMuestras || m.After(corte) {
			continue
		}
		prevCPU[id] = muestraCPU{uso: g.Uso, cuando: m}
	}
}

// guardarMuestrasCPU escribe las muestras actuales para la próxima corrida.
// Atómico: se escribe a un temporal y se renombra.
func guardarMuestrasCPU() {
	if archivoMuestras == "" {
		return
	}
	muCPU.Lock()
	guardadas := make(map[string]muestraGuardada, len(prevCPU))
	corte := ahora()
	for id, m := range prevCPU {
		// Las muestras viejas no sirven y hacen crecer el archivo con los
		// ids de contenedores que ya no están (BD-07).
		if corte.Sub(m.cuando) > ventanaMuestras {
			delete(prevCPU, id)
			continue
		}
		guardadas[id] = muestraGuardada{Uso: m.uso, Cuando: m.cuando.UnixMicro()}
	}
	muCPU.Unlock()
	// Otro proceso puede haber guardado una muestra mas nueva del mismo
	// contenedor (el panel refresca cada pocos segundos y el usuario
	// corre `b3l0w docker stats` a mano): sin merge, el ultimo en
	// escribir deja el archivo mas viejo y la corrida siguiente promedia
	// sobre una ventana doble (RB-03).
	guardadas = mezclarConArchivo(guardadas, corte)
	datos, err := json.Marshal(guardadas)
	if err != nil {
		return
	}
	dir := filepath.Dir(archivoMuestras)
	if err := os.MkdirAll(dir, 0o755); err != nil {
		return
	}
	tmp, err := os.CreateTemp(dir, ".docker-cpu-*.json")
	if err != nil {
		return
	}
	nombre := tmp.Name()
	if _, err := tmp.Write(datos); err != nil {
		tmp.Close()
		os.Remove(nombre)
		return
	}
	if err := tmp.Close(); err != nil {
		os.Remove(nombre)
		return
	}
	if err := os.Rename(nombre, archivoMuestras); err != nil {
		os.Remove(nombre)
	}
}

// mezclarConArchivo relee el archivo de muestras y lo fusiona con las
// muestras en memoria: por id queda la mas reciente de las dos. Las
// muestras del archivo que ya superaron la ventana se descartan, asi que
// el archivo tampoco crece con contenedores que ya no estan.
func mezclarConArchivo(guardadas map[string]muestraGuardada, corte time.Time) map[string]muestraGuardada {
	datos, err := os.ReadFile(archivoMuestras)
	if err != nil {
		return guardadas
	}
	var enDisco map[string]muestraGuardada
	if err := json.Unmarshal(datos, &enDisco); err != nil {
		return guardadas
	}
	for id, g := range enDisco {
		if m, ok := guardadas[id]; ok && m.Cuando >= g.Cuando {
			continue
		}
		if corte.Sub(time.UnixMicro(g.Cuando)) > ventanaMuestras {
			continue
		}
		guardadas[id] = g
	}
	return guardadas
}

// pctCPU calcula el % de CPU desde la lectura anterior (100% = un nucleo).
// Devuelve ok=false en la primera lectura o si el contenedor se reinició.
func pctCPU(id string, uso uint64, cuando time.Time) (float64, bool) {
	muCPU.Lock()
	defer muCPU.Unlock()
	previo, hay := prevCPU[id]
	// La muestra se valida antes de persistirse (RB-02): con el reloj hacia
	// atras (NTP en step, reloj manual, VM restaurada) guardar un
	// timestamp viejo envenena el archivo y la corrida siguiente calcula el
	// delta sobre una ventana enorme.
	if hay && !cuando.After(previo.cuando) {
		return 0, false
	}
	if cuando.After(ahora()) {
		return 0, false
	}
	prevCPU[id] = muestraCPU{uso: uso, cuando: cuando}
	if !hay || uso < previo.uso {
		return 0, false
	}
	transcurrido := cuando.Sub(previo.cuando).Seconds()
	if transcurrido <= 0 {
		return 0, false
	}
	return float64(uso-previo.uso) / (transcurrido * 1e6) * 100, true
}

// memoriaDelHost lee MemTotal de /proc/meminfo, para el % sobre el total.
// Es una variable para que los tests puedan simular un host sin
// /proc/meminfo (RB-06).
var memoriaDelHost = func() uint64 {
	datos, err := os.ReadFile("/proc/meminfo")
	if err != nil {
		return 0
	}
	for _, linea := range strings.Split(string(datos), "\n") {
		campos := strings.Fields(linea)
		if len(campos) >= 2 && campos[0] == "MemTotal:" {
			if kb, err := strconv.ParseUint(campos[1], 10, 64); err == nil {
				return kb * 1024
			}
		}
	}
	return 0
}

// formatearBytes imita el estilo de docker ("1.24GiB", "512.0MiB").
func formatearBytes(b uint64) string {
	const (
		kib = 1024
		mib = kib * 1024
		gib = mib * 1024
	)
	switch {
	case b >= gib:
		return fmt.Sprintf("%.2fGiB", float64(b)/float64(gib))
	case b >= mib:
		return fmt.Sprintf("%.1fMiB", float64(b)/float64(mib))
	case b >= kib:
		return fmt.Sprintf("%.1fKiB", float64(b)/float64(kib))
	default:
		return fmt.Sprintf("%dB", b)
	}
}

// formatearLimite formatea el límite de memoria como lo hace docker:
// "256MiB", sin decimales cuando el valor es un múltiplo exacto.
func formatearLimite(b uint64) string {
	const (
		kib = 1024
		mib = kib * 1024
		gib = mib * 1024
	)
	switch {
	case b == 0:
		return "0B"
	case b%gib == 0:
		return fmt.Sprintf("%dGiB", b/gib)
	case b%mib == 0:
		return fmt.Sprintf("%dMiB", b/mib)
	case b%kib == 0:
		return fmt.Sprintf("%dKiB", b/kib)
	default:
		return formatearBytes(b)
	}
}

// enriquecerStats reemplaza CPU y memoria de cada fila con el consumo real del
// cgroup. Si no se puede (podman sin permisos, contenedor muerto), deja lo que
// informó `docker stats`: es peor número, pero nunca cero inventado.
func enriquecerStats(ctx context.Context, run Runner, filas []Stat) {
	if len(filas) == 0 {
		return
	}
	ids := make([]string, 0, len(filas))
	for _, fila := range filas {
		if fila.ID != "" {
			ids = append(ids, fila.ID)
		}
	}
	if len(ids) == 0 {
		return
	}
	// Las muestras de CPU de la corrida anterior (BD-01).
	cargarMuestrasCPU()
	defer guardarMuestrasCPU()
	args := append([]string{"inspect", "--format", "{{.Id}} {{.State.Pid}}"}, ids...)
	crudo, err := run(ctx, args...)
	// Un inspect fallido no debe abortar el enriquecimiento de todas las filas:
	// docker inspect sale 1 si un solo id no existe pero imprime las buenas.
	if err != nil && strings.TrimSpace(crudo) == "" {
		return
	}

	pids := map[string]int{}
	for _, linea := range strings.Split(crudo, "\n") {
		campos := strings.Fields(linea)
		if len(campos) != 2 {
			continue
		}
		pid, err := strconv.Atoi(campos[1])
		if err != nil {
			continue
		}
		pids[shortID(campos[0])] = pid
	}
	if len(pids) == 0 {
		return
	}
	total := memoriaDelHost()
	cuando := ahora()
	for i := range filas {
		pid, hay := pids[filas[i].ID]
		if !hay {
			continue
		}
		c, ok := leerCgroup(pid)
		if !ok {
			continue
		}
		fila := &filas[i]
		// El denominador es el límite del contenedor si lo tiene; si no,
		// el total del host (BD-03).
		denominador, texto := uint64(0), ""
		if c.memLimit > 0 && (total == 0 || c.memLimit <= total) {
			denominador, texto = c.memLimit, formatearLimite(c.memLimit)
		} else if total > 0 {
			denominador, texto = total, formatearBytes(total)
		}
		// Sin denominador no hay " / X" que armar: la fila conserva el
		// MemUsage de docker (con su formato) y no se marca como
		// enriquecida. `Enriched` tiene que significar que los números de
		// memoria salieron del cgroup, no que se lo leyó (RB-06).
		if denominador > 0 {
			fila.Enriched = true
			fila.MemPct = float64(c.memBytes) / float64(denominador) * 100
			fila.MemUsage = fmt.Sprintf("%s / %s", formatearBytes(c.memBytes), texto)
		}
		if c.cacheBytes > 0 {
			fila.MemCache = formatearBytes(c.cacheBytes)
		}
		// Sin muestra de CPU del cgroup no se toca el valor de docker: un
		// cero inventado es peor que el número de docker (BD-05).
		if c.cpuOK {
			if pct, ok := pctCPU(fila.ID, c.cpuUsec, cuando); ok {
				fila.CPUPct = pct
			}
		}
	}
}
