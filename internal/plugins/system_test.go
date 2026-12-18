package plugins

import (
	"os"
	"path/filepath"
	"sort"
	"testing"
)

// prepararDirs arma un directorio de usuario y uno de sistema temporales:
// el del usuario sale de XDG_DATA_HOME (paths.PluginsDir lo respeta) y el
// del sistema se inyecta con systemDir.
func prepararDirs(t *testing.T) (user, sys string) {
	t.Helper()
	base := t.TempDir()
	t.Setenv("XDG_DATA_HOME", filepath.Join(base, "xdg"))
	user = filepath.Join(base, "xdg", "b3l0w", "plugins")
	sys = filepath.Join(base, "sys", "plugins")
	if err := os.MkdirAll(user, 0o700); err != nil {
		t.Fatal(err)
	}
	if err := os.MkdirAll(sys, 0o755); err != nil {
		t.Fatal(err)
	}
	old := systemDir
	systemDir = func() string { return sys }
	t.Cleanup(func() { systemDir = old })
	return user, sys
}

func crearExtension(t *testing.T, dir, name string, mode os.FileMode) string {
	t.Helper()
	p := filepath.Join(dir, Prefix+name)
	if err := os.WriteFile(p, []byte("#!/bin/sh\n"), mode); err != nil {
		t.Fatal(err)
	}
	return p
}

// TestDiscoverSumaExtensionesDelSistema: las extensiones que instala el
// paquete en /usr/lib/b3l0w/plugins tienen que aparecer aunque el
// directorio del usuario esté vacío. Es el caso de una instalación limpia.
func TestDiscoverSumaExtensionesDelSistema(t *testing.T) {
	_, sys := prepararDirs(t)
	crearExtension(t, sys, "anilist", 0o755)
	crearExtension(t, sys, "docker", 0o755)
	crearExtension(t, sys, "roto", 0o644) // sin +x: no es extensión

	got := Discover()
	sort.Strings(got)
	if len(got) != 2 || got[0] != "anilist" || got[1] != "docker" {
		t.Errorf("Discover() = %v, quería [anilist docker]", got)
	}
}

// TestFindCaeAlSistema: si la extensión no está en el directorio del
// usuario, Find() la tiene que encontrar en el del sistema.
func TestFindCaeAlSistema(t *testing.T) {
	_, sys := prepararDirs(t)
	want := crearExtension(t, sys, "docker", 0o755)

	if got := Find("docker"); got != want {
		t.Errorf("Find(docker) = %q, quería %q", got, want)
	}
}

// TestFindPrefiereElUsuario: una extensión propia pisa a la del paquete.
func TestFindPrefiereElUsuario(t *testing.T) {
	user, sys := prepararDirs(t)
	crearExtension(t, sys, "anilist", 0o755)
	want := crearExtension(t, user, "anilist", 0o755)

	if got := Find("anilist"); got != want {
		t.Errorf("Find(anilist) = %q, quería la del usuario %q", got, want)
	}
}

// TestDiscoverNoRepiteNombres: el mismo nombre en los dos directorios
// (usuario y sistema) se lista una sola vez.
func TestDiscoverNoRepiteNombres(t *testing.T) {
	user, sys := prepararDirs(t)
	crearExtension(t, user, "anilist", 0o755)
	crearExtension(t, sys, "anilist", 0o755)

	got := Discover()
	if len(got) != 1 || got[0] != "anilist" {
		t.Errorf("Discover() = %v, quería [anilist] una sola vez", got)
	}
}

// TestFindIgnoraNoEjecutables: un archivo en el directorio del sistema sin
// permiso de ejecución no es una extensión; tiene que caer al usuario o "".
func TestFindIgnoraNoEjecutables(t *testing.T) {
	_, sys := prepararDirs(t)
	crearExtension(t, sys, "we", 0o644)

	if got := Find("we"); got != "" {
		t.Errorf("Find(we) = %q, esperaba vacío (644 no es ejecutable)", got)
	}
}
