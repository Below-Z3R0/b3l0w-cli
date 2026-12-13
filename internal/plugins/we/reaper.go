package we

// Reaper de conversiones: lock global, pidfile global y baja por grupo. Sin
// esto, si el proceso padre muere a mitad de una conversión quedan vivos el
// compositor (umbriel) y el motor, con ~1 GB de RAM entre los dos.

import (
	"encoding/json"
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"strconv"
	"strings"
	"syscall"
	"time"
)

// CompatGroup es un grupo de procesos vivo de la conversión.
type CompatGroup struct {
	PGID int `json:"pgid"`
	// StartTime ata el pgid a su proceso concreto (campo 22 de
	// /proc/<pid>/stat): un pid reciclado no se adopta.
	StartTime uint64 `json:"starttime,omitempty"`
}

// CompatActive es el pidfile global de la conversión en curso: qué grupos
// hay vivos y quién los lanzó.
type CompatActive struct {
	// PGID es el grupo principal: el del compositor.
	PGID int `json:"pgid"`
	// ID es la escena que se está convirtiendo.
	ID string `json:"id"`
	// Started es el arranque de la conversión (unix).
	Started int64 `json:"started"`
	// Owner es el pid del proceso que lanzó la conversión.
	Owner int `json:"owner,omitempty"`
	// Groups son los grupos a bajar si el dueño muere.
	Groups []CompatGroup `json:"groups,omitempty"`
}

// compatActivePath es el pidfile global, junto al índice de compatibilidad.
// No va en la raíz del directorio de estado: status y stop leen los *.json de
// raíz como pidfiles de salida.
func compatActivePath() (string, error) {
	path, err := CompatIndexPath()
	if err != nil {
		return "", err
	}
	return filepath.Join(filepath.Dir(path), "compat-active.json"), nil
}

// SaveCompatActive escribe el pidfile global de forma atómica.
func SaveCompatActive(a CompatActive) error {
	path, err := compatActivePath()
	if err != nil {
		return err
	}
	b, err := json.MarshalIndent(a, "", "  ")
	if err != nil {
		return fmt.Errorf("serializar el pidfile de compatibilidad: %w", err)
	}
	b = append(b, '\n')
	dir := filepath.Dir(path)
	if err := os.MkdirAll(dir, 0o755); err != nil {
		return fmt.Errorf("crear %s: %w", dir, err)
	}
	tmp, err := os.CreateTemp(dir, ".compat-active-*.json")
	if err != nil {
		return fmt.Errorf("crear temporal en %s: %w", dir, err)
	}
	name := tmp.Name()
	cleanup := func() { tmp.Close(); os.Remove(name) }
	if _, err := tmp.Write(b); err != nil {
		cleanup()
		return fmt.Errorf("escribir el pidfile: %w", err)
	}
	if err := tmp.Close(); err != nil {
		os.Remove(name)
		return fmt.Errorf("cerrar el pidfile: %w", err)
	}
	if err := os.Chmod(name, 0o644); err != nil {
		os.Remove(name)
		return fmt.Errorf("permisos del pidfile: %w", err)
	}
	if err := os.Rename(name, path); err != nil {
		os.Remove(name)
		return fmt.Errorf("publicar %s: %w", path, err)
	}
	return nil
}

// LoadCompatActive lee el pidfile global; ok=false si no está o está roto.
func LoadCompatActive() (CompatActive, bool) {
	path, err := compatActivePath()
	if err != nil {
		return CompatActive{}, false
	}
	b, err := os.ReadFile(path)
	if err != nil {
		return CompatActive{}, false
	}
	var a CompatActive
	if err := json.Unmarshal(b, &a); err != nil {
		return CompatActive{}, false
	}
	return a, true
}

// ClearCompatActive borra el pidfile global.
func ClearCompatActive() error {
	path, err := compatActivePath()
	if err != nil {
		return err
	}
	if err := os.Remove(path); err != nil && !errors.Is(err, os.ErrNotExist) {
		return err
	}
	return nil
}

// recordCompatGroup publica un grupo vivo de la conversión en el pidfile
// global: si el proceso muere, el reaper lo baja.
func recordCompatGroup(pgid int, id string) {
	if pgid <= 1 {
		return
	}
	a, ok := LoadCompatActive()
	// El pidfile de otra conversión viva no se pisa: su dueño sigue en pie.
	if ok && a.Owner > 1 && a.Owner != os.Getpid() && pidAlive(a.Owner) {
		return
	}
	if !ok || a.Owner != os.Getpid() {
		a = CompatActive{PGID: pgid, ID: id, Started: time.Now().Unix(), Owner: os.Getpid()}
	}
	if a.PGID <= 1 {
		a.PGID = pgid
	}
	encontrado := false
	for _, x := range a.Groups {
		if x.PGID == pgid {
			encontrado = true
		}
	}
	if !encontrado {
		a.Groups = append(a.Groups, CompatGroup{PGID: pgid, StartTime: procStartTime(pgid)})
	}
	_ = SaveCompatActive(a)
}

// clearCompatGroups borra el pidfile global si es de esta conversión.
func clearCompatGroups() {
	a, ok := LoadCompatActive()
	if !ok {
		return
	}
	if a.Owner > 1 && a.Owner != os.Getpid() {
		return
	}
	_ = ClearCompatActive()
}

// groupAlive dice si hay algún proceso vivo en el grupo pgid.
func groupAlive(pgid int) bool {
	if pgid <= 1 {
		return false
	}
	entries, err := os.ReadDir("/proc")
	if err != nil {
		return false
	}
	for _, e := range entries {
		if !e.IsDir() {
			continue
		}
		pid, err := strconv.Atoi(e.Name())
		if err != nil {
			continue
		}
		fields := procStatRest(pid)
		if len(fields) < 3 {
			continue
		}
		// fields[0] es el estado y fields[2] el pgrp de /proc/<pid>/stat.
		if fields[0] == "Z" || fields[0] == "X" {
			continue
		}
		if pgrp, err := strconv.Atoi(fields[2]); err == nil && pgrp == pgid {
			return true
		}
	}
	return false
}

// compatGlobalWait es cuánto espera una conversión por el lock global.
const compatGlobalWait = 90 * time.Second

// ReapCompatOrphans baja los grupos de una conversión que quedó huérfana y
// borra su pidfile. Sólo toca los pgid anotados: nunca se busca por patrón
// (el propio patrón puede matchear el shell). Devuelve cuántos grupos bajó.
//
// El lock global es la puerta: si una conversión vive en otro proceso, el
// lock lo dice y no se toca nada. Con el lock tomado por este proceso, lo
// que queda en el pidfile es de una conversión anterior.
func ReapCompatOrphans() (int, error) {
	if !compatGlobalLockFree() {
		return 0, nil
	}
	a, ok := LoadCompatActive()
	// El dueño de la conversión sigue en pie: su conversión no es huérfana.
	// El lock global puede haber desaparecido (borrado a mano, crashed de su
	// proceso) y el pidfile seguir ahí: matar sus grupos sería matar una
	// conversión viva.
	if ok && a.Owner > 1 && a.Owner != os.Getpid() && pidAlive(a.Owner) {
		return 0, nil
	}
	// Los temporales no tienen dueño vivo: el padre no corre sus defers si lo
	// matan. Con el lock global libre, cualquier dir es de una conversión muerta.
	cleanCompatTemp()
	if !ok {
		return 0, nil
	}
	grupos := a.Groups
	if a.PGID > 1 {
		ya := false
		for _, g := range grupos {
			if g.PGID == a.PGID {
				ya = true
			}
		}
		if !ya {
			grupos = append(grupos, CompatGroup{PGID: a.PGID, StartTime: procStartTime(a.PGID)})
		}
	}
	bajados := 0
	for _, g := range grupos {
		if g.PGID <= 1 || g.PGID == os.Getpid() || g.PGID == syscall.Getpgrp() {
			continue
		}
		// Un pid reciclado no se mata: el grupo sería de otro proceso. Si el
		// líder ya no está vivo, el grupo puede tener miembros huérfanos: ahí
		// no hay pid que reciclar.
		if pidAlive(g.PGID) && g.StartTime != 0 && procStartTime(g.PGID) != g.StartTime {
			continue
		}
		// Un grupo de otro usuario no se toca: sólo se bajan los grupos
		// nuestros (mismo uid), aunque el pidfile los mencione.
		if uid := procUID(g.PGID); uid > 0 && uid != os.Getuid() {
			continue
		}
		if !groupAlive(g.PGID) {
			continue
		}
		if err := syscall.Kill(-g.PGID, syscall.SIGKILL); err != nil {
			continue
		}
		bajados++
	}
	_ = ClearCompatActive()
	return bajados, nil
}

// procUID devuelve el uid real del proceso (campo Uid de /proc/<pid>/status);
// 0 si no se puede leer.
func procUID(pid int) int {
	b, err := os.ReadFile(fmt.Sprintf("/proc/%d/status", pid))
	if err != nil {
		return 0
	}
	for _, line := range strings.Split(string(b), "\n") {
		if !strings.HasPrefix(line, "Uid:") {
			continue
		}
		f := strings.Fields(line)
		if len(f) < 2 {
			return 0
		}
		uid, err := strconv.Atoi(f[1])
		if err != nil {
			return 0
		}
		return uid
	}
	return 0
}

// cleanCompatTemp borra los directorios temporales que dejó una conversión
// muerta: los frames PPM de 1080p son cientos de MB en tmpfs y el defer del
// padre no corre si lo matan. Sólo borra los de este usuario: en /tmp
// conviven los de los demás.
func cleanCompatTemp() {
	for _, pat := range []string{
		filepath.Join(os.TempDir(), "we-compat-frames-*"),
		filepath.Join(os.TempDir(), "we-compat-rt-*"),
	} {
		matches, _ := filepath.Glob(pat)
		for _, dir := range matches {
			if !dirOwnedByUID(dir, os.Getuid()) {
				continue
			}
			_ = os.RemoveAll(dir)
		}
	}
}

// dirOwnedByUID dice si el directorio pertenece al uid dado.
func dirOwnedByUID(path string, uid int) bool {
	fi, err := os.Stat(path)
	if err != nil {
		return false
	}
	st, ok := fi.Sys().(*syscall.Stat_t)
	if !ok {
		return false
	}
	return int(st.Uid) == uid
}

// compatGlobalLockFree dice que no hay ninguna conversión viva en otro
// proceso: el lock global está libre o es de este mismo proceso.
func compatGlobalLockFree() bool {
	path, err := compatGlobalLockPath()
	if err != nil {
		return true
	}
	pid := compatLockPID(path)
	if pid <= 0 || pid == os.Getpid() {
		return true
	}
	return !pidAlive(pid)
}

// compatGlobalLockPath es el lock global de conversión, junto al índice.
func compatGlobalLockPath() (string, error) {
	path, err := CompatIndexPath()
	if err != nil {
		return "", err
	}
	return filepath.Join(filepath.Dir(path), "compat-global.lock"), nil
}

// LockGlobal serializa las conversiones: sólo una corre a la vez. El lock por
// id sigue existiendo, pero dos ids distintos no pueden convertir a la vez:
// cada conversión levanta su compositor y su motor, y se pelean por la GPU.
// Con wait=0 falla enseguida; con wait espera ese plazo.
func LockGlobal(wait time.Duration) (*CompatLock, error) {
	path, err := compatGlobalLockPath()
	if err != nil {
		return nil, err
	}
	deadline := time.Now().Add(wait)
	stales := 0
	for {
		tomado, err := createLock(path)
		if err != nil {
			return nil, fmt.Errorf("tomar el lock global de conversión: %w", err)
		}
		if tomado {
			return &CompatLock{path: path}, nil
		}
		pid := compatLockPID(path)
		if pid > 0 && pidAlive(pid) {
			if wait <= 0 || !time.Now().Before(deadline) {
				return nil, fmt.Errorf("ya hay una conversión en curso (pid %d)", pid)
			}
			time.Sleep(200 * time.Millisecond)
			continue
		}
		if pid == 0 {
			// Lock sin pid legible: lo está creando otro proceso o quedó de
			// una corrida vieja. No se borra: se espera al deadline.
			if wait <= 0 || !time.Now().Before(deadline) {
				return nil, fmt.Errorf("ya hay una conversión en curso (lock en curso)")
			}
			time.Sleep(200 * time.Millisecond)
			continue
		}
		// Lock stale: se borra y se reintenta una vez.
		stales++
		if stales > 2 {
			return nil, fmt.Errorf("no pude tomar el lock global de conversión")
		}
		_ = os.Remove(path)
	}
}

// CompatGlobalConverting dice si hay una conversión viva en cualquier id.
func CompatGlobalConverting() bool {
	path, err := compatGlobalLockPath()
	if err != nil {
		return false
	}
	pid := compatLockPID(path)
	return pid > 0 && pidAlive(pid)
}
