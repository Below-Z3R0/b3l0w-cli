package docker

import (
	"encoding/json"
	"strconv"
	"strings"
	"time"
)

// Tipos que aceptan las dos formas de un mismo dato.
//
// Docker y podman no mandan el mismo JSON: podman manda "Names" como lista,
// "Labels" como mapa, "Ports" como lista de objetos y los tamaños como
// número, donde docker los manda como texto. Estos tipos aceptan las dos
// formas para que el parser no dependa del motor (M1).

// textoJSON acepta un texto o una lista de textos.
type textoJSON []string

func (t *textoJSON) UnmarshalJSON(b []byte) error {
	var s string
	if err := json.Unmarshal(b, &s); err == nil {
		*t = textoJSON{s}
		return nil
	}
	var lista []string
	if err := json.Unmarshal(b, &lista); err != nil {
		return err
	}
	*t = textoJSON(lista)
	return nil
}

// primero da el primer valor de la lista (o "" si no hay).
func (t textoJSON) primero() string {
	if len(t) == 0 {
		return ""
	}
	return t[0]
}

// unido junta la lista con espacios: es el comando de podman.
func (t textoJSON) unido() string { return strings.Join(t, " ") }

// creadoJSON acepta el texto de docker o el unix de podman.
type creadoJSON string

func (c *creadoJSON) UnmarshalJSON(b []byte) error {
	var s string
	if err := json.Unmarshal(b, &s); err == nil {
		*c = creadoJSON(s)
		return nil
	}
	var n int64
	if err := json.Unmarshal(b, &n); err != nil {
		return err
	}
	*c = creadoJSON(time.Unix(n, 0).UTC().Format("2006-01-02 15:04:05 -0700 MST"))
	return nil
}

// flexEntero acepta un número o el número como texto: docker escribe los
// contadores de `df` como texto ("12").
type flexEntero int

func (n *flexEntero) UnmarshalJSON(b []byte) error {
	var s string
	if err := json.Unmarshal(b, &s); err == nil {
		v, _ := strconv.Atoi(strings.TrimSpace(s))
		*n = flexEntero(v)
		return nil
	}
	var i int
	if err := json.Unmarshal(b, &i); err != nil {
		return err
	}
	*n = flexEntero(i)
	return nil
}

// flexTamano acepta el texto de docker ("20.49GB") o el número de bytes.
type flexTamano string

func (s *flexTamano) UnmarshalJSON(b []byte) error {
	var texto string
	if err := json.Unmarshal(b, &texto); err == nil {
		*s = flexTamano(texto)
		return nil
	}
	var n int64
	if err := json.Unmarshal(b, &n); err != nil {
		return err
	}
	*s = flexTamano(humanBytes(n))
	return nil
}

// humanBytes formatea bytes como docker: base 1000 y tres decimales.
func humanBytes(n int64) string {
	if n <= 0 {
		return "0B"
	}
	unidades := []string{"B", "kB", "MB", "GB", "TB", "PB"}
	v := float64(n)
	i := 0
	for v >= 1000 && i < len(unidades)-1 {
		v /= 1000
		i++
	}
	texto := strconv.FormatFloat(v, 'f', 3, 64)
	texto = strings.TrimRight(texto, "0")
	texto = strings.TrimSuffix(texto, ".")
	return texto + unidades[i]
}

// bytesDeTamano convierte un tamaño de docker ("20.49GB") en bytes.
// Un tamaño que no se entiende vale 0: el total es informativo, no vale la
// pena abortar el df por eso.
func bytesDeTamano(valor string) int64 {
	valor = strings.TrimSpace(valor)
	i := 0
	for i < len(valor) && (valor[i] == '.' || (valor[i] >= '0' && valor[i] <= '9')) {
		i++
	}
	num, err := strconv.ParseFloat(valor[:i], 64)
	if err != nil {
		return 0
	}
	mult := float64(1)
	switch strings.ToUpper(strings.TrimSpace(valor[i:])) {
	case "KB", "K":
		mult = 1e3
	case "MB", "M":
		mult = 1e6
	case "GB", "G":
		mult = 1e9
	case "TB", "T":
		mult = 1e12
	case "KIB":
		mult = 1 << 10
	case "MIB":
		mult = 1 << 20
	case "GIB":
		mult = 1 << 30
	case "TIB":
		mult = 1 << 40
	}
	return int64(num * mult)
}
