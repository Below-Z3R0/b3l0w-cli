package main

import (
	"reflect"
	"testing"
)

// TestParsearFlagsLasDosFormas verifica que un flag con valor se
// acepta con "=" y con espacio.
//
// Es lo natural y que una de las dos falle es una trampa: el flag se
// consume como si fuera el valor siguiente.
func TestParsearFlagsLasDosFormas(t *testing.T) {
	f := parsearFlags([]string{"--manifest", "/tmp/x.json", "argos"})
	if got := f.valor("--manifest"); got != "/tmp/x.json" {
		t.Errorf("valor = %q, quiero /tmp/x.json", got)
	}
	if got := f.libre(); got != "argos" {
		t.Errorf("libre = %q, quiero argos", got)
	}

	f = parsearFlags([]string{"--manifest=/tmp/x.json", "argos"})
	if got := f.valor("--manifest"); got != "/tmp/x.json" {
		t.Errorf("valor = %q, quiero /tmp/x.json", got)
	}
	if got := f.libre(); got != "argos" {
		t.Errorf("libre = %q, quiero argos", got)
	}
}

// TestParsearFlagsNoConsumeElSiguiente verifica que un flag
// booleano no se come el argumento siguiente.
//
// "--dry-run argos": argos es el id del servicio, no el valor del
// flag.
func TestParsearFlagsNoConsumeElSiguiente(t *testing.T) {
	f := parsearFlags([]string{"--dry-run", "argos"})
	if !f.presente("--dry-run") {
		t.Error("no vio --dry-run")
	}
	if got := f.libre(); got != "argos" {
		t.Errorf("libre = %q, quiero argos", got)
	}
}

// TestParsearFlagsReportaDesconocidos verifica que un flag que no
// existe queda anotado.
//
// Antes se ignoraba en silencio: el usuario creia que --dry-run hacia
// algo y no hacia nada.
func TestParsearFlagsReportaDesconocidos(t *testing.T) {
	f := parsearFlags([]string{"--bogus", "argos"})
	if len(f.desconocidos) != 1 || f.desconocidos[0] != "--bogus" {
		t.Errorf("desconocidos = %v, quiero [--bogus]", f.desconocidos)
	}
}

// TestParsearFlagsVariosLibres verifica el orden de los posicionales.
func TestParsearFlagsVariosLibres(t *testing.T) {
	f := parsearFlags([]string{"--variant=cuda", "argos", "extra"})
	want := []string{"argos", "extra"}
	if !reflect.DeepEqual(f.libres, want) {
		t.Errorf("libres = %v, quiero %v", f.libres, want)
	}
}

// TestParsearFlagsValorVacio verifica que un flag con valor y "="
// queda con el valor vacio, no con el siguiente argumento.
func TestParsearFlagsValorVacio(t *testing.T) {
	f := parsearFlags([]string{"--manifest=", "argos"})
	if got := f.valor("--manifest"); got != "" {
		t.Errorf("valor = %q, quiero vacio", got)
	}
	if got := f.libre(); got != "argos" {
		t.Errorf("libre = %q, quiero argos", got)
	}
}

// TestParsearFlagsCheckEsBooleano verifica que `--check` no se come
// el flag que viene después.
//
// `--check` estaba en `banderaConValor`: en `--check --registry=/r`
// se comía `--registry=/r` como si fuera su valor y el check nunca
// llegaba al comando (que lo busca en `rest`).
func TestParsearFlagsCheckEsBooleano(t *testing.T) {
	f := parsearFlags([]string{"build", "--check", "--registry=/tmp/x"})
	if got := f.valor("--registry"); got != "/tmp/x" {
		t.Errorf("valor de --registry = %q, quiero /tmp/x", got)
	}
	if got, ok := f.valores["--check"]; ok {
		t.Errorf("--check tiene valor %q, quiero que no tenga", got)
	}
	if !f.presente("--check") {
		t.Error("no vio --check")
	}
	if !contiene(f.desconocidos, "--check") {
		t.Errorf("desconocidos = %v, quiero que incluya --check", f.desconocidos)
	}
	want := []string{"build"}
	if !reflect.DeepEqual(f.libres, want) {
		t.Errorf("libres = %v, quiero %v", f.libres, want)
	}
}

// TestParsearFlagsCheckSolo verifica que `--check` solo quede
// anotado como desconocido, sin valor y sin comerse nada.
func TestParsearFlagsCheckSolo(t *testing.T) {
	f := parsearFlags([]string{"build", "--check"})
	if !f.presente("--check") {
		t.Error("no vio --check")
	}
	if !contiene(f.desconocidos, "--check") {
		t.Errorf("desconocidos = %v, quiero que incluya --check", f.desconocidos)
	}
	if len(f.valores) != 0 {
		t.Errorf("valores = %v, quiero ninguno", f.valores)
	}
}

// TestPluginPathsCheckLlegaARest verifica que el `--check` de
// `plugins build` llegue al comando: `pluginsBuild` lo busca en
// `rest`, no en los flags con valor.
func TestPluginPathsCheckLlegaARest(t *testing.T) {
	_, registry, _, _, rest, _ := pluginPaths([]string{"build", "--check", "--registry=/r"})
	if registry != "/r" {
		t.Errorf("registry = %q, quiero /r", registry)
	}
	if !contiene(rest, "--check") {
		t.Errorf("rest = %v, quiero que incluya --check", rest)
	}
}

// contiene dice si una lista de strings tiene un elemento.
func contiene(lista []string, s string) bool {
	for _, v := range lista {
		if v == s {
			return true
		}
	}
	return false
}
