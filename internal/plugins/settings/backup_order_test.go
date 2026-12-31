package settings

import (
	"fmt"
	"os"
	"path/filepath"
	"testing"
	"time"
)

// fixedBackend arma un backend con TODAS las rutas en un temporal y un reloj
// congelado: todos los backups caen en el mismo segundo, que es justo el caso
// que antes se desempate mal (H-10).
func fixedBackend(t *testing.T) (*Backend, string) {
	t.Helper()
	backend, root := newTrialBackend(t)
	backend.Now = func() time.Time {
		return time.Date(2026, 12, 29, 18, 4, 12, 0, time.UTC)
	}
	return backend, root
}

// writeFile escribe un archivo de prueba.
func writeFile(t *testing.T, path, content string) {
	t.Helper()
	if err := os.WriteFile(path, []byte(content), 0o644); err != nil {
		t.Fatalf("escribiendo %s: %v", path, err)
	}
}

// TestBackupListPoneElUltimoCreadoPrimero: dos backups en el mismo segundo
// salen en orden inverso al de creacion: el ultimo creado va primero (H-10).
func TestBackupListPoneElUltimoCreadoPrimero(t *testing.T) {
	backend, root := fixedBackend(t)
	archivo := filepath.Join(root, "appearance.toml")
	writeFile(t, archivo, "radius = 10\n")
	primero, err := backend.BackupFiles(archivo)
	if err != nil {
		t.Fatalf("primer backup: %v", err)
	}
	writeFile(t, archivo, "radius = 20\n")
	segundo, err := backend.BackupFiles(archivo)
	if err != nil {
		t.Fatalf("segundo backup: %v", err)
	}
	entries, err := backend.BackupList()
	if err != nil {
		t.Fatalf("BackupList: %v", err)
	}
	if len(entries) != 2 {
		t.Fatalf("backups = %d, queria 2", len(entries))
	}
	if entries[0].ID != segundo || entries[1].ID != primero {
		t.Fatalf("orden = %s, %s; queria %s, %s", entries[0].ID, entries[1].ID, segundo, primero)
	}
	if entries[0].Seq <= entries[1].Seq {
		t.Fatalf("seq = %d, %d; queria el mas nuevo con seq mayor", entries[0].Seq, entries[1].Seq)
	}
}

// TestBackupRestoreDelUltimoDeshaceElUltimoCambio: restaurar el backup mas
// nuevo devuelve el valor anterior al ultimo cambio, no otro archivo.
func TestBackupRestoreDelUltimoDeshaceElUltimoCambio(t *testing.T) {
	backend, root := fixedBackend(t)
	archivo := filepath.Join(root, "appearance.toml")
	writeFile(t, archivo, "radius = 10\n")
	if _, err := backend.BackupFiles(archivo); err != nil {
		t.Fatalf("backup inicial: %v", err)
	}
	writeFile(t, archivo, "radius = 20\n")
	if _, err := backend.BackupFiles(archivo); err != nil {
		t.Fatalf("backup del cambio: %v", err)
	}
	writeFile(t, archivo, "radius = 30\n")
	entries, err := backend.BackupList()
	if err != nil {
		t.Fatalf("BackupList: %v", err)
	}
	if _, err := backend.BackupRestore(entries[0].ID); err != nil {
		t.Fatalf("BackupRestore: %v", err)
	}
	raw, err := os.ReadFile(archivo)
	if err != nil {
		t.Fatalf("leyendo: %v", err)
	}
	if string(raw) != "radius = 20\n" {
		t.Fatalf("contenido = %q, queria el valor anterior al ultimo cambio", string(raw))
	}
}

// TestBackupListOrdenaElSufijoDeDosDigitos: con doce backups en el mismo
// segundo el sufijo se compara como numero: -12 va antes que -9 (H-10).
func TestBackupListOrdenaElSufijoDeDosDigitos(t *testing.T) {
	backend, root := fixedBackend(t)
	archivo := filepath.Join(root, "appearance.toml")
	writeFile(t, archivo, "radius = 0\n")
	creados := []string{}
	for i := 0; i < 12; i++ {
		id, err := backend.BackupFiles(archivo)
		if err != nil {
			t.Fatalf("backup %d: %v", i, err)
		}
		creados = append(creados, id)
	}
	entries, err := backend.BackupList()
	if err != nil {
		t.Fatalf("BackupList: %v", err)
	}
	if len(entries) != 12 {
		t.Fatalf("backups = %d, queria 12", len(entries))
	}
	for i, entry := range entries {
		want := creados[len(creados)-1-i]
		if entry.ID != want {
			t.Fatalf("posicion %d = %s, queria %s (orden %v)", i, entry.ID, want, entries)
		}
	}
}

// TestBackupListConManifiestosViejos: un manifest viejo (sin el campo nuevo) y
// un backup sin manifest se listan igual y no rompen el orden (compat).
func TestBackupListConManifiestosViejos(t *testing.T) {
	backend, root := fixedBackend(t)
	archivo := filepath.Join(root, "appearance.toml")
	writeFile(t, archivo, "radius = 10\n")
	if _, err := backend.BackupFiles(archivo); err != nil {
		t.Fatalf("backup: %v", err)
	}
	legacyMod := time.Date(2026, 12, 29, 18, 4, 11, 0, time.UTC)
	legacy := filepath.Join(backend.Paths.BackupsDir(), "20261229-180411")
	if err := os.MkdirAll(legacy, 0o755); err != nil {
		t.Fatalf("creando backup viejo: %v", err)
	}
	writeFile(t, filepath.Join(legacy, "general.toml"), "x = 1\n")
	manifest := fmt.Sprintf(`{"created_at":%d,"files":[{"name":"general.toml","target":"/x/general.toml"}]}`, legacyMod.Unix())
	writeFile(t, filepath.Join(legacy, "manifest.json"), manifest)
	sinManifest := filepath.Join(backend.Paths.BackupsDir(), "20261229-180410")
	if err := os.MkdirAll(sinManifest, 0o755); err != nil {
		t.Fatalf("creando backup sin manifest: %v", err)
	}
	writeFile(t, filepath.Join(sinManifest, "general.toml"), "x = 1\n")
	// Sin manifest el backend usa la fecha de modificacion del directorio.
	mod := time.Date(2026, 12, 29, 18, 4, 10, 0, time.UTC)
	if err := os.Chtimes(sinManifest, mod, mod); err != nil {
		t.Fatalf("ajustando la fecha: %v", err)
	}
	entries, err := backend.BackupList()
	if err != nil {
		t.Fatalf("BackupList: %v", err)
	}
	if len(entries) != 3 {
		t.Fatalf("backups = %d, queria 3", len(entries))
	}
	if entries[0].ID != "20261229-180412" {
		t.Fatalf("primero = %s, queria el backup nuevo", entries[0].ID)
	}
	if entries[1].ID != "20261229-180411" {
		t.Fatalf("segundo = %s, queria el backup viejo con manifest", entries[1].ID)
	}
	if entries[2].ID != "20261229-180410" {
		t.Fatalf("tercero = %s, queria el backup viejo sin manifest", entries[2].ID)
	}
	if entries[1].Seq != 1 || entries[2].Seq != 1 {
		t.Fatalf("seq de los backups viejos = %d, %d; queria 1", entries[1].Seq, entries[2].Seq)
	}
	if len(entries[1].Targets) != 1 || entries[1].Targets[0] != "/x/general.toml" {
		t.Fatalf("targets del backup viejo = %v", entries[1].Targets)
	}
}

// TestBackupSeq: el sufijo del id se lee como numero, no como texto.
func TestBackupSeq(t *testing.T) {
	casos := map[string]int{
		"20261229-180412":    1,
		"20261229-180412-2":  2,
		"20261229-180412-9":  9,
		"20261229-180412-10": 10,
		"bk-1":               1,
	}
	for id, want := range casos {
		if got := backupSeq(id); got != want {
			t.Fatalf("backupSeq(%q) = %d, queria %d", id, got, want)
		}
	}
}
