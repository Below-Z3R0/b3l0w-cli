package docker

import (
	"sort"
	"strconv"
	"strings"
)

// Port es un puerto publicado, ya deduplicado.
//
// `docker ps` lista el mismo puerto dos veces (0.0.0.0 y [::]) y a veces repite
// el interno cuando conviven tcp y tcp6: el original mostraba chips duplicados.
type Port struct {
	HostIP    string `json:"hostIp"`
	HostPort  int    `json:"hostPort"`
	Container int    `json:"containerPort"`
	Proto     string `json:"proto"`
	URL       string `json:"url,omitempty"`
}

// rangoPuertos es un tramo de puertos: "6333" o "6333-6334".
type rangoPuertos struct {
	desde int
	hasta int
}

// largo es la cantidad de ports del tramo.
func (r rangoPuertos) largo() int {
	return r.hasta - r.desde + 1
}

// parseRango parsea "6333" o "6333-6334".
func parseRango(texto string) (rangoPuertos, bool) {
	texto = strings.TrimSpace(texto)
	if texto == "" {
		return rangoPuertos{}, false
	}
	if idx := strings.Index(texto, "-"); idx > 0 {
		desde := atoi(texto[:idx])
		hasta := atoi(texto[idx+1:])
		if desde <= 0 || hasta < desde {
			return rangoPuertos{}, false
		}
		return rangoPuertos{desde, hasta}, true
	}
	n := atoi(texto)
	if n <= 0 {
		return rangoPuertos{}, false
	}
	return rangoPuertos{n, n}, true
}

// parseHost separa la IP del tramo de puertos del lado del host:
// "127.0.0.1:6333-6334" → ("127.0.0.1", 6333-6334).
func parseHost(spec string) (string, rangoPuertos, bool) {
	spec = strings.TrimSpace(spec)
	if spec == "" {
		return "", rangoPuertos{}, false
	}
	if idx := strings.LastIndex(spec, ":"); idx >= 0 {
		rango, ok := parseRango(spec[idx+1:])
		if !ok {
			return "", rangoPuertos{}, false
		}
		return strings.Trim(spec[:idx], "[]"), rango, true
	}
	rango, ok := parseRango(spec)
	if !ok {
		return "", rangoPuertos{}, false
	}
	return "", rango, true
}

// ParsePorts toma el campo Ports de `docker ps` y devuelve la lista limpia,
// ordenada por puerto de host.
//
// Un tramo de puertos ("6333-6334->6333-6334") se expande en un puerto por
// par: si los dos tramos miden lo mismo, el mapeo es 1:1 y cada puerto del
// rango tiene su URL. Si miden distinto, se usa el arranque de cada uno:
// inventar el resto sería mentir sobre lo que docker publica (B1).
func ParsePorts(raw string) []Port {
	// Slice vacío, nunca nil: un contenedor sin puertos publicados salía
	// con `"ports": null` en el JSON (D14).
	out := []Port{}
	if strings.TrimSpace(raw) == "" {
		return out
	}
	seen := map[string]bool{}
	for _, trozo := range strings.Split(raw, ",") {
		trozo = strings.TrimSpace(trozo)
		if trozo == "" {
			continue
		}
		// formato: 0.0.0.0:8080->80/tcp  |  [::]:8080->80/tcp  |  80/tcp
		proto := "tcp"
		if idx := strings.LastIndex(trozo, "/"); idx >= 0 {
			proto = trozo[idx+1:]
			trozo = trozo[:idx]
		}
		hostIP := ""
		hostRango := rangoPuertos{}
		contRango := rangoPuertos{}
		tieneHost := false
		if idx := strings.LastIndex(trozo, "->"); idx >= 0 {
			ip, rango, ok := parseHost(trozo[:idx])
			if !ok {
				continue
			}
			hostIP, hostRango, tieneHost = ip, rango, true
			cont, ok := parseRango(trozo[idx+2:])
			if !ok {
				continue
			}
			contRango = cont
		} else {
			cont, ok := parseRango(trozo)
			if !ok {
				continue
			}
			contRango = cont
		}
		pares := [][2]int{}
		// URL sólo si el mapeo es 1:1: el rango del host y el del
		// contenedor miden lo mismo y cada puerto tiene su URL.
		urlOK := tieneHost && hostRango.largo() == contRango.largo()
		switch {
		case !tieneHost:
			// Sólo puertos internos: uno por puerto del tramo.
			for i := 0; i < contRango.largo(); i++ {
				pares = append(pares, [2]int{0, contRango.desde + i})
			}
		case hostRango.largo() == contRango.largo():
			// Tramos del mismo tamaño: el mapeo es 1:1, un puerto por par.
			for i := 0; i < contRango.largo(); i++ {
				pares = append(pares, [2]int{hostRango.desde + i, contRango.desde + i})
			}
		default:
			// Tamaños distintos: el arranque de cada tramo y nada más.
			pares = append(pares, [2]int{hostRango.desde, contRango.desde})
		}
		for _, par := range pares {
			hostPort, container := par[0], par[1]
			if container == 0 {
				continue
			}
			// La clave ignora la IP: 0.0.0.0 y [::] son el mismo puerto publicado.
			clave := strconv.Itoa(hostPort) + ":" + strconv.Itoa(container) + "/" + proto
			if seen[clave] {
				continue
			}
			seen[clave] = true
			port := Port{
				Container: container,
				HostPort:  hostPort,
				HostIP:    hostIP,
				Proto:     proto,
			}
			if urlOK && hostPort > 0 {
				port.URL = "http://localhost:" + strconv.Itoa(hostPort)
			}
			out = append(out, port)
		}
	}
	sort.Slice(out, func(i, j int) bool { return out[i].HostPort < out[j].HostPort })
	return out
}

func atoi(s string) int {
	value, err := strconv.Atoi(strings.TrimSpace(s))
	if err != nil {
		return 0
	}
	return value
}
