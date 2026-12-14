package plugins

import "testing"

func TestCompareVersion(t *testing.T) {
	casos := []struct {
		a, b string
		want int
		ok   bool
	}{
		{"1.0.0", "2.0.0", -1, true},
		{"2.0.0", "1.0.0", 1, true},
		{"1.0.0", "1.0.0", 0, true},
		{"v1.1.0", "1.0.0", 1, true},
		{"1.0.0", "v1.0.0", 0, true},
		{"1.10.0", "1.9.0", 1, true},
		{"1.0.0-1", "1.0.0-2", -1, true},
		{"1.0.0", "1.0.0-rc1", 1, true},
		{"1.0.0+abc", "1.0.0", 0, true},
		{"dev", "1.0.0", 0, false},
		{"1.0", "1.0.0", 0, false},
	}
	for _, c := range casos {
		got, ok := CompareVersion(c.a, c.b)
		if ok != c.ok || (ok && got != c.want) {
			t.Errorf("CompareVersion(%q, %q) = %d, %v; quería %d, %v", c.a, c.b, got, ok, c.want, c.ok)
		}
	}
}

func TestVersionIsNewer(t *testing.T) {
	casos := []struct {
		latest, installed string
		want              bool
	}{
		{"1.0.0", "2.0.0", false}, // downgrade: catálogo atrasado
		{"1.0.0", "1.1.0", false},
		{"1.0.0", "1.1.1", false},
		{"1.0.0", "1.0.0", false}, // igual no es update
		{"1.1.0", "1.0.0", true},
		{"v1.1.0", "1.0.0", true},
		{"1.0.0", "v1.0.0", false},
		{"1.0.0", "v2.0.0", false},
		{"1.1.0", "", false},
		// no-semver: se conserva el comportamiento de strings
		{"beta", "alpha", true},
		{"alpha", "beta", true},
		{"alpha", "alpha", false},
	}
	for _, c := range casos {
		if got := VersionIsNewer(c.latest, c.installed); got != c.want {
			t.Errorf("VersionIsNewer(%q, %q) = %v; quería %v", c.latest, c.installed, got, c.want)
		}
	}
}

func TestVersionIsOlder(t *testing.T) {
	casos := []struct {
		latest, installed string
		want              bool
	}{
		{"1.0.0", "2.0.0", true},
		{"1.0.0", "1.1.0", true},
		{"1.0.0", "1.1.1", true},
		{"v1.0.0", "2.0.0", true},
		{"1.0.0", "1.0.0", false},
		{"2.0.0", "1.0.0", false},
		{"1.0.0", "", false},
		{"beta", "gamma", false},
	}
	for _, c := range casos {
		if got := VersionIsOlder(c.latest, c.installed); got != c.want {
			t.Errorf("VersionIsOlder(%q, %q) = %v; quería %v", c.latest, c.installed, got, c.want)
		}
	}
}
