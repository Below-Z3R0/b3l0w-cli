package settings

import (
	"encoding/json"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

// newTrialBackend arma un backend con TODAS las rutas en un temporal. El
// env var es el mismo que usan los tests del CLI: nunca se toca la config
// real del usuario.
func newTrialBackend(t *testing.T) (*Backend, string) {
	t.Helper()
	root := t.TempDir()
	t.Setenv("B3L0W_SETTINGS_HOME", filepath.Join(root, "state"))
	t.Setenv("B3L0W_SETTINGS_UMBRIEL_DIR", filepath.Join(root, "umbriel"))
	t.Setenv("B3L0W_SETTINGS_NOCTALIA_STATE", filepath.Join(root, "noctalia", "settings.toml"))
	t.Setenv("B3L0W_SETTINGS_PRESETS_DIR", filepath.Join(root, "presets"))
	return New(), root
}

const trialJSON = `{"id":"trial-1760000000000-output","kind":"structure","target":"output","previous":{"eDP-1":{"scale":2.0}},"created_at":1760000000,"expires_at":1760000015000}`

// previousValue decodifica el `previous` del trial. El backend lo guarda como
// JSON crudo: el valor vuelve idéntico (mismas claves, mismos tipos, mismos
// números) aunque el encoder le normalice el espacio en blanco.
func previousValue(t *testing.T, raw json.RawMessage) map[string]any {
	t.Helper()
	var value map[string]any
	if err := json.Unmarshal(raw, &value); err != nil {
		t.Fatalf("previous no parsea: %v (%s)", err, raw)
	}
	return value
}

// TestTrialSetYGet: el set persiste y el get devuelve lo mismo, con el
// `previous` intacto (es JSON crudo: no se reinterpreta).
func TestTrialSetYGet(t *testing.T) {
	backend, _ := newTrialBackend(t)
	if err := backend.TrialSet(trialJSON); err != nil {
		t.Fatalf("TrialSet: %v", err)
	}
	trial, err := backend.TrialGet()
	if err != nil {
		t.Fatalf("TrialGet: %v", err)
	}
	if trial == nil {
		t.Fatal("TrialGet devolvió nil con el archivo escrito")
	}
	if trial.ID != "trial-1760000000000-output" || trial.Kind != "structure" || trial.Target != "output" {
		t.Fatalf("trial = %+v", trial)
	}
	previous := previousValue(t, trial.Previous)
	edp, _ := previous["eDP-1"].(map[string]any)
	if edp == nil || edp["scale"] != 2.0 {
		t.Fatalf("previous = %s", trial.Previous)
	}
	if trial.CreatedAt != 1760000000 || trial.ExpiresAt != 1760000015000 {
		t.Fatalf("tiempos = %d / %d", trial.CreatedAt, trial.ExpiresAt)
	}
}

// TestTrialSetSobrescribe: un segundo set pisa al primero. El panel abre un
// trial nuevo sobre el anterior.
func TestTrialSetSobrescribe(t *testing.T) {
	backend, _ := newTrialBackend(t)
	if err := backend.TrialSet(trialJSON); err != nil {
		t.Fatalf("primer set: %v", err)
	}
	otro := `{"id":"trial-1760000001000-keybinds","kind":"keybinds","target":"keybinds","previous":{},"expires_at":1760000016000}`
	if err := backend.TrialSet(otro); err != nil {
		t.Fatalf("segundo set: %v", err)
	}
	trial, err := backend.TrialGet()
	if err != nil {
		t.Fatalf("TrialGet: %v", err)
	}
	if trial.Kind != "keybinds" || trial.Target != "keybinds" {
		t.Fatalf("el segundo set no pise al primero: %+v", trial)
	}
}

// TestTrialClear: clear borra el archivo y el get vuelve a nil. Clear sin
// archivo no es error.
func TestTrialClear(t *testing.T) {
	backend, _ := newTrialBackend(t)
	if err := backend.TrialSet(trialJSON); err != nil {
		t.Fatalf("set: %v", err)
	}
	if err := backend.TrialClear(); err != nil {
		t.Fatalf("clear: %v", err)
	}
	trial, err := backend.TrialGet()
	if err != nil {
		t.Fatalf("get: %v", err)
	}
	if trial != nil {
		t.Fatalf("quedó un trial: %+v", trial)
	}
	if _, err := os.Stat(backend.Paths.TrialPath()); !os.IsNotExist(err) {
		t.Fatal("clear no borró trial.json")
	}
	if err := backend.TrialClear(); err != nil {
		t.Fatalf("clear sin archivo: %v", err)
	}
}

// TestTrialGetSinArchivo: sin trial.json el get devuelve (nil, nil) y no
// error: el panel sigue con el guardado normal.
func TestTrialGetSinArchivo(t *testing.T) {
	backend, _ := newTrialBackend(t)
	trial, err := backend.TrialGet()
	if err != nil {
		t.Fatalf("get sin archivo: %v", err)
	}
	if trial != nil {
		t.Fatalf("get sin archivo devolvió %+v", trial)
	}
}

// TestTrialGetCorrupto: un trial.json ilegible es conflicto (exit 2), no un
// error de IO: el panel no puede auto-revertir algo que no entiende.
func TestTrialGetCorrupto(t *testing.T) {
	backend, _ := newTrialBackend(t)
	if err := os.MkdirAll(backend.Paths.StateDir, 0o755); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(backend.Paths.TrialPath(), []byte("{esto no es json"), 0o644); err != nil {
		t.Fatal(err)
	}
	_, err := backend.TrialGet()
	if err == nil {
		t.Fatal("el get de un trial corrupto no falló")
	}
	if CodeOf(err) != ExitConflict {
		t.Fatalf("código = %d, quería %d", CodeOf(err), ExitConflict)
	}
	if !strings.Contains(err.Error(), "trial.json ilegible") {
		t.Fatalf("error = %q", err.Error())
	}
}

// TestTrialSetJSONInvalido: un JSON que no parsea o que es un array se
// rechaza con conflicto y no escribe el archivo.
func TestTrialSetJSONInvalido(t *testing.T) {
	backend, _ := newTrialBackend(t)
	for _, raw := range []string{"{esto no es json", "[]", "null", `{"id":"x"}`} {
		err := backend.TrialSet(raw)
		if err == nil {
			t.Fatalf("aceptó %q", raw)
		}
		if CodeOf(err) != ExitConflict {
			t.Fatalf("%q: código = %d, quería %d", raw, CodeOf(err), ExitConflict)
		}
		if _, err := os.Stat(backend.Paths.TrialPath()); !os.IsNotExist(err) {
			t.Fatalf("%q dejó el archivo escrito", raw)
		}
	}
}

// TestTrialSetKindInvalido: sólo se aceptan `structure` y `keybinds`.
func TestTrialSetKindInvalido(t *testing.T) {
	backend, _ := newTrialBackend(t)
	for _, kind := range []string{"preset", "STRUCTURE", "", "salida"} {
		raw := `{"id":"trial-1-output","kind":"` + kind + `","target":"output","previous":{},"expires_at":1760000015000}`
		err := backend.TrialSet(raw)
		if err == nil {
			t.Fatalf("aceptó kind=%q", kind)
		}
		if CodeOf(err) != ExitConflict {
			t.Fatalf("kind=%q: código = %d, quería %d", kind, CodeOf(err), ExitConflict)
		}
	}
}

// TestTrialSetExigeCampos: id, kind, target, previous y expires_at > 0 son
// obligatorios.
func TestTrialSetExigeCampos(t *testing.T) {
	backend, _ := newTrialBackend(t)
	casos := map[string]string{
		"sin id":        `{"kind":"structure","target":"output","previous":{},"expires_at":1}`,
		"sin kind":      `{"id":"t","target":"output","previous":{},"expires_at":1}`,
		"sin target":    `{"id":"t","kind":"structure","previous":{},"expires_at":1}`,
		"sin previous":  `{"id":"t","kind":"structure","target":"output","expires_at":1}`,
		"expires_at 0":  `{"id":"t","kind":"structure","target":"output","previous":{}}`,
		"expires neg":   `{"id":"t","kind":"structure","target":"output","previous":{},"expires_at":-5}`,
		"id con slash":  `{"id":"a/b","kind":"structure","target":"output","previous":{},"expires_at":1}`,
		"previous null": `{"id":"t","kind":"structure","target":"output","previous":null,"expires_at":1}`,
	}
	for nombre, raw := range casos {
		err := backend.TrialSet(raw)
		if err == nil {
			t.Fatalf("%s: aceptó %q", nombre, raw)
		}
		if CodeOf(err) != ExitConflict {
			t.Fatalf("%s: código = %d, quería %d", nombre, CodeOf(err), ExitConflict)
		}
	}
}

// TestTrialSetEscribeAtomico: el archivo se escribe con temporal + rename y
// no quedan temporales sueltos.
func TestTrialSetEscribeAtomico(t *testing.T) {
	backend, _ := newTrialBackend(t)
	if err := backend.TrialSet(trialJSON); err != nil {
		t.Fatalf("set: %v", err)
	}
	raw, err := os.ReadFile(backend.Paths.TrialPath())
	if err != nil {
		t.Fatal(err)
	}
	if !strings.Contains(string(raw), `"id": "trial-1760000000000-output"`) {
		t.Fatalf("el archivo no tiene la forma esperada:\n%s", raw)
	}
	temporales, err := filepath.Glob(filepath.Join(backend.Paths.StateDir, "*.tmp"))
	if err != nil {
		t.Fatal(err)
	}
	if len(temporales) != 0 {
		t.Fatalf("quedaron temporales: %v", temporales)
	}
}

// TestTrialSetNoEscapaHTML: un previous con "<" o "&" no puede volver
// escapado: el panel no reconocería su propio valor.
func TestTrialSetNoEscapaHTML(t *testing.T) {
	backend, _ := newTrialBackend(t)
	raw := `{"id":"t","kind":"structure","target":"output","previous":{"a":"<b>&c"},"expires_at":1760000015000}`
	if err := backend.TrialSet(raw); err != nil {
		t.Fatalf("set: %v", err)
	}
	trial, err := backend.TrialGet()
	if err != nil {
		t.Fatalf("get: %v", err)
	}
	if !strings.Contains(string(trial.Previous), "<b>&c") {
		t.Fatalf("previous escapó el HTML: %s", trial.Previous)
	}
	previous := previousValue(t, trial.Previous)
	if previous["a"] != "<b>&c" {
		t.Fatalf("previous = %v", previous)
	}
}

// TestTrialSetCompletaCreatedAt: si el panel no manda created_at, el backend
// lo completa con su reloj (en segundos).
func TestTrialSetCompletaCreatedAt(t *testing.T) {
	backend, _ := newTrialBackend(t)
	raw := `{"id":"t","kind":"structure","target":"output","previous":{},"expires_at":1760000015000}`
	if err := backend.TrialSet(raw); err != nil {
		t.Fatalf("set: %v", err)
	}
	trial, err := backend.TrialGet()
	if err != nil {
		t.Fatalf("get: %v", err)
	}
	if trial.CreatedAt <= 0 {
		t.Fatalf("created_at = %d, quería el reloj del backend", trial.CreatedAt)
	}
}

// TestBackupRestoreCreaPreBackup: antes de escribir, el restore guarda el
// estado actual. Con ese id el restore se deshace.
func TestBackupRestoreCreaPreBackup(t *testing.T) {
	backend, root := newTrialBackend(t)
	archivo := filepath.Join(root, "config.toml")
	if err := os.WriteFile(archivo, []byte("antes\n"), 0o644); err != nil {
		t.Fatal(err)
	}
	backupID, err := backend.BackupFiles(archivo)
	if err != nil {
		t.Fatalf("BackupFiles: %v", err)
	}
	if err := os.WriteFile(archivo, []byte("despues\n"), 0o644); err != nil {
		t.Fatal(err)
	}

	result, err := backend.BackupRestore(backupID)
	if err != nil {
		t.Fatalf("BackupRestore: %v", err)
	}
	if !result.OK || result.ID != backupID {
		t.Fatalf("resultado = %+v", result)
	}
	if result.PreBackup == "" {
		t.Fatal("el restore no creó el backup previo")
	}
	if len(result.Restored) != 1 {
		t.Fatalf("restored = %v", result.Restored)
	}
	raw, err := os.ReadFile(archivo)
	if err != nil {
		t.Fatal(err)
	}
	if string(raw) != "antes\n" {
		t.Fatalf("no restauró: %q", raw)
	}
	// El backup previo guarda el estado anterior ("despues").
	preDir := filepath.Join(backend.Paths.BackupsDir(), result.PreBackup)
	preRaw, err := os.ReadFile(filepath.Join(preDir, filepath.Base(archivo)))
	if err != nil {
		t.Fatalf("leyendo el backup previo: %v", err)
	}
	if string(preRaw) != "despues\n" {
		t.Fatalf("el backup previo guarda %q, quería \"despues\"", preRaw)
	}
	// Y con ese id se vuelve atrás.
	if _, err := backend.BackupRestore(result.PreBackup); err != nil {
		t.Fatalf("restore del pre-backup: %v", err)
	}
	raw, err = os.ReadFile(archivo)
	if err != nil {
		t.Fatal(err)
	}
	if string(raw) != "despues\n" {
		t.Fatalf("el pre-backup no deshizo el restore: %q", raw)
	}
}

// TestBackupRestoreFallaSiNoSeLeeUnTarget: si un target no se puede leer, el
// restore aborta ANTES de escribir nada. Un restore a medias es peor que un
// restore que no ocurre.
func TestBackupRestoreFallaSiNoSeLeeUnTarget(t *testing.T) {
	backend, root := newTrialBackend(t)
	bueno := filepath.Join(root, "bueno.toml")
	if err := os.WriteFile(bueno, []byte("v1\n"), 0o644); err != nil {
		t.Fatal(err)
	}
	backupID, err := backend.BackupFiles(bueno)
	if err != nil {
		t.Fatalf("BackupFiles: %v", err)
	}
	if err := os.WriteFile(bueno, []byte("v2\n"), 0o644); err != nil {
		t.Fatal(err)
	}
	// El manifest a mano: un target que es un directorio no se puede leer
	// (EISDIR) aunque el usuario tenga permisos.
	dir := filepath.Join(backend.Paths.BackupsDir(), backupID)
	manifest := `{"created_at":1760000000,"files":[` +
		`{"name":"bueno.toml","target":"` + bueno + `"},` +
		`{"name":"roto.toml","target":"` + filepath.Join(root, "directorio") + `"}]}`
	if err := os.WriteFile(filepath.Join(dir, "manifest.json"), []byte(manifest), 0o644); err != nil {
		t.Fatal(err)
	}
	if err := os.MkdirAll(filepath.Join(root, "directorio"), 0o755); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(dir, "roto.toml"), []byte("roto\n"), 0o644); err != nil {
		t.Fatal(err)
	}

	_, err = backend.BackupRestore(backupID)
	if err == nil {
		t.Fatal("el restore con un target ilegible no falló")
	}
	raw, err := os.ReadFile(bueno)
	if err != nil {
		t.Fatal(err)
	}
	if string(raw) != "v2\n" {
		t.Fatalf("escribió a medias: %q", raw)
	}
}

// TestBackupRestoreMultiplesArchivos: restaura todos los archivos del
// manifest y devuelve los destinos.
func TestBackupRestoreMultiplesArchivos(t *testing.T) {
	backend, root := newTrialBackend(t)
	uno := filepath.Join(root, "uno.toml")
	dos := filepath.Join(root, "dos.toml")
	for path, content := range map[string]string{uno: "uno v1\n", dos: "dos v1\n"} {
		if err := os.WriteFile(path, []byte(content), 0o644); err != nil {
			t.Fatal(err)
		}
	}
	backupID, err := backend.BackupFiles(uno, dos)
	if err != nil {
		t.Fatalf("BackupFiles: %v", err)
	}
	for path, content := range map[string]string{uno: "uno v2\n", dos: "dos v2\n"} {
		if err := os.WriteFile(path, []byte(content), 0o644); err != nil {
			t.Fatal(err)
		}
	}

	result, err := backend.BackupRestore(backupID)
	if err != nil {
		t.Fatalf("BackupRestore: %v", err)
	}
	if len(result.Restored) != 2 {
		t.Fatalf("restored = %v, quería 2", result.Restored)
	}
	if len(result.Targets) != 2 {
		t.Fatalf("targets = %v, quería 2", result.Targets)
	}
	for path, want := range map[string]string{uno: "uno v1\n", dos: "dos v1\n"} {
		raw, err := os.ReadFile(path)
		if err != nil {
			t.Fatal(err)
		}
		if string(raw) != want {
			t.Fatalf("%s = %q, quería %q", path, raw, want)
		}
	}
}

// TestBackupListIncluyeTargets: `backup list` dice a dónde restaura cada
// backup; sin eso la UI no puede mostrar el detalle.
func TestBackupListIncluyeTargets(t *testing.T) {
	backend, root := newTrialBackend(t)
	archivo := filepath.Join(root, "config.toml")
	if err := os.WriteFile(archivo, []byte("x\n"), 0o644); err != nil {
		t.Fatal(err)
	}
	if _, err := backend.BackupFiles(archivo); err != nil {
		t.Fatalf("BackupFiles: %v", err)
	}
	entries, err := backend.BackupList()
	if err != nil {
		t.Fatalf("BackupList: %v", err)
	}
	if len(entries) != 1 {
		t.Fatalf("backups = %d, quería 1", len(entries))
	}
	if len(entries[0].Targets) != 1 || entries[0].Targets[0] != archivo {
		t.Fatalf("targets = %v, quería [%s]", entries[0].Targets, archivo)
	}
}

// TestBackupRestoreIdInvalido: un id con separadores no sale del directorio
// de backups.
func TestBackupRestoreIdInvalido(t *testing.T) {
	backend, _ := newTrialBackend(t)
	for _, id := range []string{"", "..", "a/b", "a\\b", "."} {
		if _, err := backend.BackupRestore(id); err == nil {
			t.Fatalf("aceptó el id %q", id)
		}
	}
}

// TestBackupRestoreCreaElTargetSiNoExiste: si el destino no existe, el
// restore lo crea. El pre-backup se arma igual (aunque vacío) para que
// siempre haya un id al que volver.
func TestBackupRestoreCreaElTargetSiNoExiste(t *testing.T) {
	backend, root := newTrialBackend(t)
	origen := filepath.Join(root, "origen.toml")
	if err := os.WriteFile(origen, []byte("contenido\n"), 0o644); err != nil {
		t.Fatal(err)
	}
	backupID, err := backend.BackupFiles(origen)
	if err != nil {
		t.Fatalf("BackupFiles: %v", err)
	}
	// El manifest apunta a un destino que todavía no está en disco.
	destino := filepath.Join(root, "nuevo", "destino.toml")
	dir := filepath.Join(backend.Paths.BackupsDir(), backupID)
	manifest := `{"created_at":1760000000,"files":[{"name":"origen.toml","target":"` + destino + `"}]}`
	if err := os.WriteFile(filepath.Join(dir, "manifest.json"), []byte(manifest), 0o644); err != nil {
		t.Fatal(err)
	}

	result, err := backend.BackupRestore(backupID)
	if err != nil {
		t.Fatalf("BackupRestore: %v", err)
	}
	if result.PreBackup == "" {
		t.Fatal("no creó el pre-backup")
	}
	raw, err := os.ReadFile(destino)
	if err != nil {
		t.Fatalf("no creó el destino: %v", err)
	}
	if string(raw) != "contenido\n" {
		t.Fatalf("destino = %q", raw)
	}
}

// TestBackupRestorePreBackupVacioEsListable: el pre-backup sin archivos
// igual aparece en la lista: el panel ofrece "volver atrás" con ese id.
func TestBackupRestorePreBackupVacioEsListable(t *testing.T) {
	backend, root := newTrialBackend(t)
	origen := filepath.Join(root, "origen.toml")
	if err := os.WriteFile(origen, []byte("contenido\n"), 0o644); err != nil {
		t.Fatal(err)
	}
	backupID, err := backend.BackupFiles(origen)
	if err != nil {
		t.Fatalf("BackupFiles: %v", err)
	}
	destino := filepath.Join(root, "destino.toml")
	dir := filepath.Join(backend.Paths.BackupsDir(), backupID)
	manifest := `{"created_at":1760000000,"files":[{"name":"origen.toml","target":"` + destino + `"}]}`
	if err := os.WriteFile(filepath.Join(dir, "manifest.json"), []byte(manifest), 0o644); err != nil {
		t.Fatal(err)
	}
	result, err := backend.BackupRestore(backupID)
	if err != nil {
		t.Fatalf("BackupRestore: %v", err)
	}
	entries, err := backend.BackupList()
	if err != nil {
		t.Fatalf("BackupList: %v", err)
	}
	encontrado := false
	for _, entry := range entries {
		if entry.ID == result.PreBackup {
			encontrado = true
		}
	}
	if !encontrado {
		t.Fatalf("el pre-backup %s no está en la lista: %v", result.PreBackup, entries)
	}
}
