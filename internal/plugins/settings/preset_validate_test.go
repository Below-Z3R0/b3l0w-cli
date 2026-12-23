package settings

import (
	"os"
	"path/filepath"
	"strings"
	"testing"
)

// presetValido tiene una barra con las tres lanes, una instancia numerada
// (`settings_2`), un grupo existente (`group:g4`) y un widget de plugin.
const presetValido = `
[bar]
order = [ "bar" ]

    [bar.bar]
    position = "top"
    start = [ "launcher", "settings_2" ]
    center = [ "clock" ]
    end = [ "tray", "group:g4", "plugin:foo/bar" ]

        [[bar.bar.capsule_group]]
        id = "g4"
        members = [ "bluetooth" ]
`

func TestValidatePresetDocAceptaUnPresetValido(t *testing.T) {
	doc, err := parseTOML(presetValido)
	if err != nil {
		t.Fatal(err)
	}
	if err := validatePresetDoc(doc); err != nil {
		t.Fatalf("un preset valido no deberia fallar: %v", err)
	}
}

// TestValidatePresetDocAceptaLosWidgetsIntegrados recorre los 32 nombres de
// la lista: si uno se cae de la lista, el preset propio del usuario deja de
// aplicar.
func TestValidatePresetDocAceptaLosWidgetsIntegrados(t *testing.T) {
	for name := range integratedWidgets {
		doc, err := parseTOML("[bar]\norder = [ \"bar\" ]\n\n[bar.bar]\nposition = \"top\"\nstart = [ \"" + name + "\" ]\n")
		if err != nil {
			t.Fatal(err)
		}
		if err := validatePresetDoc(doc); err != nil {
			t.Errorf("el widget integrado %q fue rechazado: %v", name, err)
		}
	}
}

// TestValidatePresetDocAceptaInstanciaNumerada: `settings_2` es una
// instancia de `settings`, no un widget nuevo.
func TestValidatePresetDocAceptaInstanciaNumerada(t *testing.T) {
	doc, err := parseTOML("[bar]\norder = [ \"bar\" ]\n\n[bar.bar]\nstart = [ \"settings_2\" ]\n")
	if err != nil {
		t.Fatal(err)
	}
	if err := validatePresetDoc(doc); err != nil {
		t.Fatalf("settings_2 deberia valer: %v", err)
	}
}

func TestValidatePresetDocRechazaWidgetDesconocido(t *testing.T) {
	doc, err := parseTOML("[bar]\norder = [ \"bar\" ]\n\n[bar.bar]\nstart = [ \"no_existe_widget\" ]\n")
	if err != nil {
		t.Fatal(err)
	}
	err = validatePresetDoc(doc)
	if err == nil {
		t.Fatal("un widget inexistente deberia fallar")
	}
	if !strings.Contains(err.Error(), "no_existe_widget") {
		t.Fatalf("el error no nombra el widget: %v", err)
	}
	if CodeOf(err) != ExitConflict {
		t.Fatalf("el error deberia ser conflicto (2), dio %d", CodeOf(err))
	}
}

func TestValidatePresetDocRechazaPositionInvalido(t *testing.T) {
	doc, err := parseTOML("[bar]\norder = [ \"bar\" ]\n\n[bar.bar]\nposition = \"arriba\"\n")
	if err != nil {
		t.Fatal(err)
	}
	err = validatePresetDoc(doc)
	if err == nil {
		t.Fatal("una position invalida deberia fallar")
	}
	if !strings.Contains(err.Error(), "position") {
		t.Fatalf("el error no nombra la clave: %v", err)
	}
}

// TestValidatePresetDocAceptaLasCuatroPositions: el enum tiene cuatro
// valores y los cuatro valen.
func TestValidatePresetDocAceptaLasCuatroPositions(t *testing.T) {
	for _, position := range []string{"top", "bottom", "left", "right"} {
		doc, err := parseTOML("[bar]\norder = [ \"bar\" ]\n\n[bar.bar]\nposition = \"" + position + "\"\n")
		if err != nil {
			t.Fatal(err)
		}
		if err := validatePresetDoc(doc); err != nil {
			t.Errorf("position %q deberia valer: %v", position, err)
		}
	}
}

func TestValidatePresetDocRechazaGrupoInexistente(t *testing.T) {
	doc, err := parseTOML("[bar]\norder = [ \"bar\" ]\n\n[bar.bar]\nend = [ \"group:g9\" ]\n")
	if err != nil {
		t.Fatal(err)
	}
	err = validatePresetDoc(doc)
	if err == nil {
		t.Fatal("un grupo inexistente deberia fallar")
	}
	if !strings.Contains(err.Error(), "g9") {
		t.Fatalf("el error no nombra el grupo: %v", err)
	}
}

// TestValidatePresetDocExigeElGrupoEnEsaBarra: el grupo existe, pero en otra
// barra: la referencia no resuelve.
func TestValidatePresetDocExigeElGrupoEnEsaBarra(t *testing.T) {
	doc, err := parseTOML(`
[bar]
order = [ "bar", "top" ]

    [bar.bar]
    start = [ "group:g1" ]

        [[bar.bar.capsule_group]]
        id = "g1"

    [bar.top]
    end = [ "group:g2" ]
`)
	if err != nil {
		t.Fatal(err)
	}
	err = validatePresetDoc(doc)
	if err == nil {
		t.Fatal("un grupo de otra barra deberia fallar")
	}
	if !strings.Contains(err.Error(), "g2") {
		t.Fatalf("el error no nombra el grupo: %v", err)
	}
}

func TestValidatePresetDocRechazaEntradaNoTexto(t *testing.T) {
	doc, err := parseTOML("[bar]\norder = [ \"bar\" ]\n\n[bar.bar]\nstart = [ 7 ]\n")
	if err != nil {
		t.Fatal(err)
	}
	err = validatePresetDoc(doc)
	if err == nil {
		t.Fatal("una entrada que no es texto deberia fallar")
	}
	if !strings.Contains(err.Error(), "start") {
		t.Fatalf("el error no nombra la lane: %v", err)
	}
}

func TestValidatePresetDocRechazaBarSinOrder(t *testing.T) {
	doc, err := parseTOML("[bar]\n\n[bar.bar]\nposition = \"top\"\n")
	if err != nil {
		t.Fatal(err)
	}
	err = validatePresetDoc(doc)
	if err == nil {
		t.Fatal("una barra sin order deberia fallar")
	}
	if !strings.Contains(err.Error(), "order") {
		t.Fatalf("el error no nombra order: %v", err)
	}
}

// TestValidatePresetDocIgnoraUnPresetSinBarras: un preset que no toca las
// barras no se valida (no hay nada que romper).
func TestValidatePresetDocIgnoraUnPresetSinBarras(t *testing.T) {
	doc, err := parseTOML("[theme]\nmode = \"dark\"\n")
	if err != nil {
		t.Fatal(err)
	}
	if err := validatePresetDoc(doc); err != nil {
		t.Fatalf("un preset sin barras deberia pasar: %v", err)
	}
}

// TestValidatePresetDocAceptaInstanciaPropia: los widgets que el usuario
// creo en su config nativa viven en `[widget.<nombre>]` del mismo preset.
func TestValidatePresetDocAceptaInstanciaPropia(t *testing.T) {
	doc, err := parseTOML(`
[bar]
order = [ "bar" ]

    [bar.bar]
    start = [ "hover_zone" ]

[widget.hover_zone]
type = "b3l0w/hover-zones:hover_zone"
`)
	if err != nil {
		t.Fatal(err)
	}
	if err := validatePresetDoc(doc); err != nil {
		t.Fatalf("una instancia propia del usuario deberia valer: %v", err)
	}
}

// TestPresetApplyFallaSinEscribirNiBackup: el preset invalido se rechaza
// ANTES de tocar el state: no hay backup y el settings.toml queda igual.
func TestPresetApplyFallaSinEscribirNiBackup(t *testing.T) {
	home := t.TempDir()
	backend := &Backend{
		Paths: Paths{
			StateDir:       filepath.Join(home, "state"),
			UmbrielDir:     filepath.Join(home, "umbriel"),
			NoctaliaState:  filepath.Join(home, "noctalia", "settings.toml"),
			ShippedPresets: filepath.Join(home, "state", "presets"),
		},
		NoctaliaBin: "noctalia",
		UmbrielBin:  "umbriel",
	}
	state := "[bar]\norder = [ \"bar\" ]\n\n[bar.bar]\nposition = \"top\"\n"
	if err := os.MkdirAll(filepath.Dir(backend.Paths.NoctaliaState), 0o755); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(backend.Paths.NoctaliaState, []byte(state), 0o644); err != nil {
		t.Fatal(err)
	}
	if err := os.MkdirAll(backend.Paths.ShippedPresets, 0o755); err != nil {
		t.Fatal(err)
	}
	preset := "[bar]\norder = [ \"bar\" ]\n\n[bar.bar]\nposition = \"arriba\"\nstart = [ \"no_existe_widget\" ]\n"
	if err := os.WriteFile(filepath.Join(backend.Paths.ShippedPresets, "roto.toml"), []byte(preset), 0o644); err != nil {
		t.Fatal(err)
	}
	_, err := backend.PresetApply("roto", false)
	if err == nil {
		t.Fatal("aplicar un preset invalido deberia fallar")
	}
	if CodeOf(err) != ExitConflict {
		t.Fatalf("el error deberia ser conflicto (2), dio %d: %v", CodeOf(err), err)
	}
	raw, readErr := os.ReadFile(backend.Paths.NoctaliaState)
	if readErr != nil {
		t.Fatal(readErr)
	}
	if string(raw) != state {
		t.Fatalf("el settings.toml cambio:\n%s", raw)
	}
	backups, listErr := backend.BackupList()
	if listErr != nil {
		t.Fatal(listErr)
	}
	if len(backups) != 0 {
		t.Fatalf("se creo un backup sin aplicar nada: %v", backups)
	}
}

// TestPresetApplyAceptaUnPresetValido: el camino bueno sigue andando (con un
// binario de Noctalia que no existe la escritura se revierte, pero la
// validacion no es lo que falla).
func TestPresetApplyAceptaUnPresetValido(t *testing.T) {
	home := t.TempDir()
	backend := &Backend{
		Paths: Paths{
			StateDir:       filepath.Join(home, "state"),
			UmbrielDir:     filepath.Join(home, "umbriel"),
			NoctaliaState:  filepath.Join(home, "noctalia", "settings.toml"),
			ShippedPresets: filepath.Join(home, "state", "presets"),
		},
		NoctaliaBin: "noctalia",
		UmbrielBin:  "umbriel",
	}
	if err := os.MkdirAll(filepath.Dir(backend.Paths.NoctaliaState), 0o755); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(backend.Paths.NoctaliaState, []byte("[theme]\nmode = \"light\"\n"), 0o644); err != nil {
		t.Fatal(err)
	}
	if err := os.MkdirAll(backend.Paths.ShippedPresets, 0o755); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(backend.Paths.ShippedPresets, "bueno.toml"), []byte(presetValido), 0o644); err != nil {
		t.Fatal(err)
	}
	_, err := backend.PresetApply("bueno", false)
	if err != nil && strings.Contains(err.Error(), "preset") && strings.Contains(err.Error(), "no se puede aplicar") {
		t.Fatalf("la validacion rechazo un preset valido: %v", err)
	}
}
