package plugins

import (
	"strconv"
	"strings"
)

// CompareVersion compara dos versiones semver con el prefijo "v"
// opcional y el sufijo de build/pre-release ignorado en el núcleo.
//
// Devuelve -1 si a < b, 0 si son iguales y 1 si a > b. ok es false
// cuando alguna de las dos no es semver (sin tres números): ahí el
// llamador conserva la comparación de strings de siempre.
func CompareVersion(a, b string) (int, bool) {
	ac, apre, aok := parseSemver(a)
	bc, bpre, bok := parseSemver(b)
	if !aok || !bok {
		return 0, false
	}
	for i := 0; i < 3; i++ {
		if ac[i] != bc[i] {
			if ac[i] < bc[i] {
				return -1, true
			}
			return 1, true
		}
	}
	return comparePrerelease(apre, bpre), true
}

// VersionIsNewer dice si latest es una actualización real sobre
// installed. Una versión menor o igual no lo es; las versiones
// no-semver caen a la comparación de strings de siempre.
func VersionIsNewer(latest, installed string) bool {
	if installed == "" {
		return false
	}
	if latest == installed {
		return false
	}
	if cmp, ok := CompareVersion(latest, installed); ok {
		return cmp > 0
	}
	return latest != installed
}

// VersionIsOlder dice si latest quedó por detrás de installed
// (catálogo atrasado). Con versiones no-semver devuelve false.
func VersionIsOlder(latest, installed string) bool {
	if installed == "" || latest == "" {
		return false
	}
	cmp, ok := CompareVersion(latest, installed)
	return ok && cmp < 0
}

func parseSemver(v string) ([3]int, string, bool) {
	var out [3]int
	v = strings.TrimSpace(v)
	v = strings.TrimPrefix(v, "v")
	if i := strings.IndexByte(v, '+'); i >= 0 {
		v = v[:i]
	}
	pre := ""
	if i := strings.IndexByte(v, '-'); i >= 0 {
		pre = v[i+1:]
		v = v[:i]
	}
	parts := strings.Split(v, ".")
	if len(parts) != 3 {
		return out, "", false
	}
	for i, part := range parts {
		if part == "" {
			return out, "", false
		}
		n, err := strconv.Atoi(part)
		if err != nil || n < 0 {
			return out, "", false
		}
		out[i] = n
	}
	return out, pre, true
}

// comparePrerelease aplica la regla semver: una versión con
// pre-release es menor que la estable; entre dos pre-release se
// comparan identificadores (numéricos como números).
func comparePrerelease(a, b string) int {
	if a == b {
		return 0
	}
	if a == "" {
		return 1
	}
	if b == "" {
		return -1
	}
	ap := strings.Split(a, ".")
	bp := strings.Split(b, ".")
	for i := 0; i < len(ap) && i < len(bp); i++ {
		if ap[i] == bp[i] {
			continue
		}
		an, aerr := strconv.Atoi(ap[i])
		bn, berr := strconv.Atoi(bp[i])
		switch {
		case aerr == nil && berr == nil:
			if an < bn {
				return -1
			}
			return 1
		case aerr == nil:
			return -1
		case berr == nil:
			return 1
		case ap[i] < bp[i]:
			return -1
		default:
			return 1
		}
	}
	switch {
	case len(ap) < len(bp):
		return -1
	case len(ap) > len(bp):
		return 1
	}
	return 0
}
