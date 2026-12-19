package main

import "testing"

// TestParseCheckArgs: `--yes`/`-y` se leen con presente() pero
// parsearFlags los deja en desconocidos; el filtro de parseCheckArgs
// tiene que dejarlos pasar (antes `b3l0w check --yes` fallaba siempre
// con "flag desconocido: --yes").
func TestParseCheckArgs(t *testing.T) {
	cases := []struct {
		name  string
		args  []string
		keep  int
		yes   bool
		errar string
	}{
		{"vacio", nil, 20, false, ""},
		{"keep y yes", []string{"--keep=25", "--yes"}, 25, true, ""},
		{"-y corto", []string{"-y"}, 20, true, ""},
		{"keep invalido", []string{"--keep=abc"}, 0, false, "--keep debe ser un entero positivo"},
		{"keep cero", []string{"--keep=0"}, 0, false, "--keep debe ser un entero positivo"},
		{"desconocido", []string{"--bogus"}, 0, false, "flag desconocido: --bogus"},
	}
	for _, c := range cases {
		keep, yes, errMsg := parseCheckArgs(c.args)
		if errMsg != c.errar {
			t.Errorf("%s: errMsg = %q, quería %q", c.name, errMsg, c.errar)
		}
		if c.errar == "" && (keep != c.keep || yes != c.yes) {
			t.Errorf("%s: keep/yes = %d/%v, quería %d/%v", c.name, keep, yes, c.keep, c.yes)
		}
	}
}
