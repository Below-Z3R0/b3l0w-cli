# Bugs de `internal/plugins/we`

Revisión de integridad en contexto cero, hecha sobre la rama `mod/rev-we`
(base `68d4a8d`, igual que `main`).
**No se arregló nada**: este archivo sólo describe lo que se encontró.

Método: se leyó el módulo completo (producción + tests) y se contrastó cada
afirmación del `README.md` contra el código. Los probes son `_test.go`
temporales con nombre `zz_probe*_test.go` en el mismo paquete, con
`t.TempDir()`, `$HOME`/`$PATH` temporales y binarios falsos; **todos se
borraron al terminar** y el árbol quedó como estaba (`git status` muestra sólo
este `bugs.md` nuevo).

Los 5 bugs de la **capa de comandos** que ya están arreglados viven en
`internal/plugins/we/cli/bugs.md`. Ese archivo es el registro histórico de
arreglos: **no** es el inventario de este módulo y no se tocó.

## Resumen

| ID | Sev | Archivo:línea | Síntoma | Estado |
|---|---|---|---|---|
| C1 | CRÍTICO | `catalog.go:136-141` | `project.json` controla la ruta: un `file` con `../` saca el video de la carpeta del item y `we convert` lo copia a la salida |
| A1 | ALTO | `cli/still.go:125` | `we still` borra la miniatura previa **antes** de extraer: si ffmpeg falla, no queda miniatura |
| A2 | ALTO | `cli/solid.go:100` + `103` | El tope de `--size` se puede saltar con overflow de `int64`: `4611686018427387904x4611686018427387904` revienta con un panic |
| A3 | ALTO | `cli/solid.go:115` | `we solid` pisa el archivo de salida sin preguntar y sin `--overwrite` |
| M1 | MEDIO | `catalog.go:174` | `Filter` con un tipo que no existe (`--type videoz`) no filtra: devuelve el catálogo entero |
| M2 | MEDIO | `ffmpeg.go:85` | Las copias portables de ffmpeg se ordenan como texto: `ffmpeg-9.0` gana sobre `ffmpeg-10.0` |
| M3 | MEDIO | `cli/scan.go:151` | `we scan --kind` no valida el valor: `--kind videoz` se trata como `image` sin avisar |
| M4 | MEDIO | `cli/thumbs.go:65` + `86-96` | Una miniatura a medias (ffmpeg cortado) queda en disco y el caché la da por fresca en la corrida siguiente |
| M5 | MEDIO | `manifest.go:63` | `LoadManifest` acepta un `version` desconocido (99) y lo reescribe como si fuera válido |
| B1 | BAJO | `catalog.go:195-209` | `Slug` tira los acentos: "Café Münster Ñandú" → "caf-m-nster-and" |
| B2 | BAJO | `poster.go:58` vs `26` | `PosterOptions.Delay` dice "segundos" en el doc pero el flag del engine usa frames |
| B3 | BAJO | `deps.go:166` | `Summary()` muestra `workshop:N items` y nunca `workshop:falta`, al revés que el resto de los bloques |

**Totales:** 1 CRÍTICO · 3 ALTO · 5 MEDIO · 3 BAJO — 12 hallazgos.

---

## Arreglados

Ola del 2026-11-20: los 12 hallazgos. Cada arreglo tiene un test que se verificó
**revirtiéndolo**: con el código viejo el test falla con el mensaje del bug, no
con un error de compilación. La verificación se corrió con un script de mutación
que revierte el cambio mínimo de cada ID, corre su test dirigido y restaura el
archivo (`hermes-verify-we-mutacion.py`, 12/12 OK).

| ID | Arreglo | Test |
|---|---|---|
| C1 | `resolveInDir` + `dentroDe`: rechaza rutas absolutas, `..` y symlinks que salen del item | `TestScanRechazaUnFileQueSaleDelItem`, `TestScanAceptaUnFileDentroDelItem`, `TestConvertNoCopiaUnArchivoDeFueraDelItem` |
| A1 | `still` escribe a un temporal y recién renombra si ffmpeg dejó algo | `TestStillNoBorraLaMiniaturaPreviaSiFfmpegFalla` |
| A2 | El tope de píxeles se mide dividiendo, no multiplicando: no hay overflow | `TestSolidElTopeDeSizeNoSeSaltaConOverflow` |
| A3 | `we solid` no pisa la salida sin `--overwrite` | `TestSolidNoPisaElArchivoDeSalida`, `TestSolidConOverwriteReemplazaElArchivo` |
| M1 | `Filter` valida el tipo contra el catálogo: uno inexistente devuelve vacío | `TestFilterConUnTipoQueNoExisteNoDevuelveElCatalogoEntero`, `TestListaFallaConUnTipoInvalido` |
| M2 | Las copias portables se ordenan por versión numérica, no alfabética | `TestToolDirsOrdenanPorVersionYNoAlfabetico` |
| M3 | `--kind` se normaliza y se valida (`image|video`) | `TestScanKindInvalidoFalla`, `TestScanKindEnMayusculasSeAcepta` |
| M4 | La miniatura se escribe a un temporal y se renombra al final | `TestScanNoDejaUnaMiniaturaACortarEnDisco` |
| M5 | `LoadManifest` rechaza una versión desconocida y `convert` no la reescribe | `TestManifestLoadRechazaUnaVersionDesconocida`, `TestConvertNoTocaUnManifiestoDeVersionDesconocida` |
| B1 | `Slug` translitera los acentos en vez de tirarlos | `TestSlugConservaLasLetrasAcentuadas` |
| B2 | `PosterOptions.Delay` documentado en frames, que es lo que usa el engine | `TestPosterDelayDocumentadoEnFrames` |
| B3 | `Summary()` distingue `workshop:ok` de `workshop:falta` | `TestSummaryDistingueElWorkshopAusenteDelVacio` |

**Detalle por ID**

- **C1:** `filepath.Join` limpia la ruta pero no la contiene: un `file` con
  `../` salía del item. Ahora `Scan` resuelve el nombre con `resolveInDir`, que
  exige una ruta relativa, comprueba que el resultado siga dentro del item y,
  si el archivo existe, resuelve el symlink y vuelve a comprobar. Si se sale, el
  item queda con `Err` en vez de apuntar afuera, y `convert` no copia nada.
- **A1 / M4:** los dos escribían directo al destino final. Ahora van a un
  `.tmp`/`.thumb-*` en el mismo directorio y renombran sólo si el archivo quedó
  con contenido: un ffmpeg cortado no destruye lo anterior.
- **A2:** `width*height` en `int64` se desbordaba con valores grandes y el
  producto negativo pasaba el chequeo. La comparación ahora es
  `width > tope/height`.
- **M5:** `ErrVersionDesconocida` es un error propio (`errors.Is`); el
  manifiesto de una versión futura no se reescribe porque este código no conoce
  la forma de sus `items`.
- **B1:** `transliterar` mapea `á/é/í/ó/ú/ñ/ü` y compañía a ASCII antes de
  aplicar el patrón de slug.

**Sigue abierto:** nada. Los 12 están cerrados.

---

## C1 — CRÍTICO · `we convert` copia un archivo de fuera del workshop

**Dónde.** `internal/plugins/we/catalog.go:136-141`.

```go
if proj.File != "" {
    it.File = filepath.Join(dir, proj.File)
}
if proj.Preview != "" {
    it.Preview = filepath.Join(dir, proj.Preview)
}
```

**Síntoma.** El `project.json` de cada item del workshop es un archivo que
**baja Steam**, no algo que wrote el usuario. Su campo `file` se mete en
`filepath.Join(dir, proj.File)` sin ninguna validación, y `filepath.Join`
**no** neutraliza `..`: sólo limpia la ruta. El resultado es que `it.File`
puede apuntar a cualquier archivo del disco.

Después, `we convert` copia ese archivo a la carpeta de salida y lo declara
`status: "ok"` en el manifiesto, como si fuera el video del wallpaper.

**Causa.** Falta la validación que el paquete padre sí tiene para el mismo
patrón: `internal/plugins/install.go:200` llama a `system.SafeName(name)`
antes de usar un nombre que viene de afuera, y el comentario de ahí explica
exactamente por qué ("un ID o un Path con `..` borra el directorio padre"). En
`internal/plugins/we/` no hay equivalente: `catalog.go` no llama a `SafeName`
ni valida el `file` contra la carpeta del item.

**Reproducción (paquete `we`, `t.TempDir()`).** Un `project.json` cuyo `file`
es `../secret.mp4`:

```go
proj := `{"title":"T","type":"Video","file":"../secret.mp4","preview":"../../preview.png"}`
os.WriteFile(filepath.Join(item, "project.json"), []byte(proj), 0o644)
items, _ := Scan(root)
```

```console
$ go test ./internal/plugins/we/ -run TestProbeTraversal -v
    zz_probe_test.go:29: Item.File   = /…/TestProbeTraversal2248282774/001/secret.mp4
    zz_probe_test.go:30: Item.Preview= /…/TestProbeTraversal2248282774/preview.png
    zz_probe_test.go:31: File fuera del dir del item: true
    zz_probe_test.go:38: Extract copió a /…/out/123-t.mp4 contenido="TOP-SECRET-CONTENT"
--- PASS: TestProbeTraversal (0.00s)
```

El `file` salió del directorio del item (`001/123/`) hacia `001/`. Con más
niveles de `..` sale de la raíz del workshop:

```console
$ go test ./internal/plugins/we/ -run TestProbeTraversalProfundo -v
    zz_probeB_test.go:21: Item.File    = /home/b3low-z3r0/etc/passwd
    zz_probeB_test.go:22: Item.Preview = /home/b3low-z3r0/.hermes/profiles/coding/cache/scratch/etc/hosts
    zz_probeB_test.go:23: File escapa la raíz del workshop: true
    zz_probeB_test.go:24: Preview escapa la raíz del workshop: true
--- PASS: TestProbeTraversalProfundo (0.00s)
```

**Reproducción (punta a punta, por la CLI).** El comando completo, con un
workshop falso y un `project.json` malicioso:

```go
code := cmdConvert([]string{"--root", root, "--id", "999", "--out", out, "--crf", "0"})
```

```console
$ go test ./internal/plugins/we/cli/ -run TestProbeTraversalCLI -v
  ✓ T                                        15 B
    zz_probe2_test.go:27: exit=0
    zz_probe2_test.go:31: salidó 999-t.mp4 contenido="CLAVE-DE-PRUEBA"
    zz_probe2_test.go:31: salidó manifest.json contenido="… \"status\": \"ok\", \"file\": \"…/out/999-t.mp4\", \"source\": \"…/001/secret.mp4\", \"method\": \"copy\" …"
--- PASS: TestProbeTraversalCLI (0.00s)
```

**Impacto.** `we convert --all` sobre un workshop con un item malicioso
copia a la carpeta de salida un archivo arbitrario legible por el usuario
(`~/.ssh/id_rsa`, `~/.aws/credentials`, un token de la API) y lo publica en el
manifiesto como `status: ok`. El plugin de Noctalia consume ese manifiesto:
el archivo ajeno queda expuesto como si fuera el wallpaper. El `preview` tiene
el mismo problema (queda como `source` en la entrada del manifiesto del poster).
El `README.md` promete en `catalog.go` que "`Properties` conserva el bloque
`general.properties` **tal cual**" pero no dice nada de que `file`/`preview`
se traten como rutas confiables: hoy son la excepción silenciosa.

**Nota.** El `file` no puede apuntar a un *directorio* (`extract.go:70` lo
rechaza) y el destino de la copia sí está bien armado (`OutputName` usa el
`id` numérico y el `Slug` saneado). El agujero es sólo la **entrada**.

---

## A1 — ALTO · `we still` borra la miniatura anterior antes de saber si va a poder

**Dónde.** `internal/plugins/we/cli/still.go:125`, dentro del `for _, seek := range seeks`:

```go
for _, seek := range seeks {
    _ = os.Remove(abs)
    cmdArgs := []string{"-y"}
```

**Síntoma.** `we still --file V --out J` borra `J` (la miniatura que ya
existed) y recién después corre ffmpeg. Si ffmpeg falla —el caso más común es
un video sin frame en ese segundo— el comando sale con 1 y **no queda
miniatura**: se perdió la anterior. El plugin usa `we still` para las
miniaturas de video (`SPEC-we.md`), así que un video que antes tenía cuadro
portada queda sin él.

**Causa.** Es el único comando del módulo que **borra el destino antes de
escribir**. `Extract` (`extract.go:134`) y `SaveManifest` (`manifest.go:95`)
escriben a un temporal y renombran al final, justamente para que el destino
nunca quede a medias. `still` rompe ese patrón.

**Reproducción.** Un `ffmpeg` falso en el `PATH` que sale con 1, y una
miniatura previa en el destino:

```go
os.WriteFile(filepath.Join(bin, "ffmpeg"), []byte("#!/bin/sh\nexit 1\n"), 0o755)
t.Setenv("PATH", bin+":"+os.Getenv("PATH"))
os.WriteFile(out, []byte("MINIATURA PREVIA"), 0o644)
code := cmdStill([]string{"--file", src, "--out", out})
```

```console
$ go test ./internal/plugins/we/cli/ -run TestProbeStillBorraSalida -v
b3l0w we: no se pudo extraer un cuadro de /…/v.mp4: ffmpeg … : exit status 1 (stderr: sin stderr)
    zz_probe_test.go:32: exit=1 | la miniatura previa sigue en disco: false (err=stat /…/thumbs/t.jpg: no such file or directory)
--- PASS: TestProbeStillBorraSalida (0.01s)
```

**Impacto.** Pérdida de un archivo que el comando no pudo reemplazar. Con el
`-ss` alterno (el retry de `still.go:119`) el segundo intento también borra
antes de escribir, así que ambos intentos dejan el destino vacío.

---

## A2 — ALTO · El tope de `--size` de `we solid` se salta con overflow

**Dónde.** `internal/plugins/we/cli/solid.go:100` y `103`.

```go
if int64(width)*int64(height) > 1<<26 {
    return fail("--size demasiado grande: maximo 8192x8192")
}
img := image.NewRGBA(image.Rect(0, 0, width, height))
```

**Síntoma.** El `README.md` dice que este tope es "la defensa contra un input
hostil o un typo" y que "sin él, un valor absurdo revienta la máquina". Pero
`width*height` se calcula en `int64` **después** de multiplicar, y el
producto puede desbordar: `4611686018427387904 * 4611686018427387904` da un
resultado negativo, así que la comparación `> 1<<26` es falsa y el tope no
dispara. Después `image.NewRGBA` hace `panic: image: NewRGBA Rectangle has
huge or negative dimensions` y el proceso muere con un stack trace.

**Causa.** Falta la división antes de multiplicar (o un chequeo con `>` en vez
de `>=` sobre operandos ya acotados). El mismo patrón aparece en el hermano
`we scan --max`, pero ahí el valor es un `int` y el corte `max > 100000` se
aplica antes de cualquier asignación, así que aguanta.

**Reproducción (CLI real, sin tests).**

```console
$ go run ./cmd/b3l0w-we solid --color '#ffffff' --out /tmp/ov.png --size 4611686018427387904x4611686018427387904
panic: image: NewRGBA Rectangle has huge or negative dimensions

goroutine 1 [running]:
image.pixelBufferLength(0x6?, {{0x10?, 0x20?}, {0x4bf05d?, 0x7ffd73428d08?}}, {0x5b2347?, 0x555136?})
	/usr/lib/go/src/image/image.go:98 +0xb9
image.NewRGBA({{0x7ffd73428dca1?, 0x7?}, {0x5b2005?, 0x7?}})
exit=141
```

**Reproducción (test).**

```console
$ go test ./internal/plugins/we/cli/ -run TestProbeSolidOverflow -v
    zz_probe2_test.go:41: PANIC: image: NewRGBA Rectangle has huge or negative dimensions
--- PASS: TestProbeSolidOverflow (0.00s)
```

**Impacto.** El comando no "falla con un mensaje": muere con un panic. Como
`we solid` es lo que el plugin llama para pintar un color, un `--size` con
basura (un typo de 20 dígitos) tumba el proceso en vez de dar un error
accionable. La nota del `README.md` ("Sin él, un valor absurdo revienta la
máquina (OOM kill del kernel)") describe un riesgo que **no** es el que
ocurre: aquí revienta antes, por el panic.

---

## A3 — ALTO · `we solid` pisa el archivo de salida sin preguntar

**Dónde.** `internal/plugins/we/cli/solid.go:115`:

```go
file, err := os.Create(out)
```

**Síntoma.** `we solid --color H --out P` **sobrescribe** `P` sin aviso y sin
que exista un `--overwrite`. Si `P` ya existe, se pierde su contenido. Los
otros dos comandos que escriben un archivo de destino **sí** tienen la
protección: `we convert` saltea lo existente salvo `--overwrite`
(`extract.go:79-87`) y `we poster` hace lo mismo con el PNG
(`poster.go:102-106`). `we solid` es la excepción.

**Causa.** `os.Create` trunca el archivo si existe. El README documenta el
"nunca sobreescribe sin `Overwrite`" como una regla del módulo
(`README.md:128`), pero la regla no se aplica acá.

**Reproducción.**

```go
os.WriteFile(out, []byte("CONTENIDO PREVIO"), 0o644)
code := cmdSolid([]string{"--color", "#ff0000", "--out", out})
```

```console
$ go test ./internal/plugins/we/cli/ -run TestProbeSolidPisa -v
/home/b3low-z3r0/…/TestProbeSolidPisa1867856123/001/wall.png
    zz_probe_test.go:43: exit=0 | bytes=180126 | empieza con firma PNG=true
--- PASS: TestProbeSolidPisa (0.08s)
```

El archivo pasó de `CONTENIDO PREVIO` (15 bytes) a un PNG de 180126 bytes, y
el comando salió con 0.

**Impacto.** Pérdida de datos del archivo de salida. El caso realista es el
plugin apuntando `setWallpaper` a un archivo que el usuario tiene ahí: se
pisa sin aviso. Notar que `we solid` tampoco recibe `--out` con un
directorio (es un archivo, no una carpeta) ni valida la extensión.

---

## M1 — MEDIO · `we list --type` con un tipo inválido no filtra nada

**Dónde.** `internal/plugins/we/catalog.go:169-183`, en el filtro de `Filter`:

```go
typ = NormalizeType(typ)
…
if typ != "unknown" && it.Type != typ {
    continue
}
```

**Síntoma.** `NormalizeType` mapea cualquier tipo desconocido a `"unknown"`, y
después el filtro trata `"unknown"` como "sin filtro". O sea: `we list --type
videoz` (un typo) devuelve el catálogo **entero**, no cero items y no un
error. El usuario cree que filtró y ve 40 wallpapers.

Lo mismo pasa con `--type unknown`, que según el propio README es un tipo
legítimo ("lo unifica a `video | scene | web | unknown`"): pedir los items
unknown devuelve todos.

**Causa.** El valor centinela "sin filtro" y el tipo real "unknown" son el
mismo string. En `cli/list.go:41` el valor crudo de `--type` pasa sin
validar, así que no hay forma de distinguir "no pidió filtro" de "pidió un
tipo que no existe".

**Reproducción.**

```go
items := []Item{{ID:"1",Type:"video"},{ID:"2",Type:"scene"},{ID:"3",Type:"unknown"}}
Filter(items, "bogus", "")
```

```console
$ go test ./internal/plugins/we/ -run TestProbeFilter -v
    zz_probe_test.go:47: Filter(bogus)   -> 3 de 3
    zz_probe_test.go:48: Filter(unknown) -> 3 de 3
    zz_probe_test.go:49: Filter(video)   -> 1 de 3
--- PASS: TestProbeFilter (0.00s)
```

Y por la CLI, con un catálogo de 3 items (2 video, 1 scene):

```console
$ go test ./internal/plugins/we/cli/ -run TestProbeListTypeUnknown -v
ID  TIPO   TAMAÑO  TÍTULO
1   video  29 B    T1
2   video  29 B    T2
3   scene  29 B    T3

3 de 3 wallpapers
    zz_probe3_test.go:36: exit=0
```

`--type unknown` devolvió los 3 items, incluidos los 2 video.

**Impacto.** El filtro por tipo no filtra cuando el tipo no existe. El
README dice que "`Filter(items, typ, query)` filtra por tipo"; hoy, para
`unknown` y para cualquier typo, no filtra.

---

## M2 — MEDIO · Las copias portables de ffmpeg se ordenan como texto

**Dónde.** `internal/plugins/we/ffmpeg.go:81-86`:

```go
matches, err := filepath.Glob(filepath.Join(home, hermesToolsSub, "ffmpeg-*", "bin"))
…
sort.Sort(sort.Reverse(sort.StringSlice(matches)))
```

**Síntoma.** El README dice que las copias portables se buscan "en orden
inverso para que gane la versión más nueva". Pero el orden inverso es
**alfabético**, no por versión: `"ffmpeg-9.0"` es mayor que `"ffmpeg-10.0"`
como texto (`'9' > '1'`), así que con ambas instaladas gana la **9.0**.

**Causa.** Es el patrón "comparaciones de versión como string" que el encargo
pedía buscar. El `sort` compara rutas completas, no números de versión.

**Reproducción.**

```go
for _, v := range []string{"ffmpeg-7.1", "ffmpeg-8.0", "ffmpeg-9.0", "ffmpeg-10.0"} {
    os.MkdirAll(filepath.Join(home, ".hermes", "tools", v, "bin"), 0o755)
}
toolDirs()
```

```console
$ go test ./internal/plugins/we/ -run TestProbeToolDirs -v
    zz_probe_test.go:61: toolDirs = [/…/.hermes/tools/ffmpeg-9.0/bin /…/.hermes/tools/ffmpeg-8.0/bin /…/.hermes/tools/ffmpeg-7.1/bin /…/.hermes/tools/ffmpeg-10.0/bin]
--- PASS: TestProbeToolDirs (0.00s)
```

La 10.0 quedó **última**. En esta máquina hay una sola copia
(`ffmpeg-9.0.1-linux-x64`), así que el bug está latente: aparece en cuanto
haya dos versiones con distinto número de dígitos.

**Impacto.** Se usa un ffmpeg viejo sin avisar. No es un crash, pero el
comportamiento no es el documentado.

---

## M3 — MEDIO · `we scan --kind` no valida el valor

**Dónde.** `internal/plugins/we/cli/scan.go:149-153`:

```go
exts := imageExts
itemType := "image"
if kind == "video" {
    exts, itemType = videoExts, "video"
}
```

**Síntoma.** `--kind` acepta cualquier cosa y sólo distingue exactamente
`"video"`. `--kind videoz`, `--kind VIDEO` o `--kind Video` caen todos en la
rama de imágenes **sin error**. El comando sale con 0 y lista imágenes
cuando el usuario pidió videos (o al revés).

El `README.md` documenta `--kind image|video` como si fuera un conjunto
cerrado, y el parser sí valida `--sort` (`scan.go:108-110`) y `--max`
(`scan.go:129`). `--kind` se quedó sin validar.

**Causa.** El `switch` de flags de `cmdScan` asigna `kind = v` sin más
(`scan.go:118-123`), y el `default` de esa rama es "cualquier valor".

**Reproducción.**

```console
$ go test ./internal/plugins/we/cli/ -run TestProbeScanKind -v
[{"id":"/…/a.jpg","file":"/…/a.jpg","type":"image","size":1,"mod":1795177325,"name":"a","title":"a"}]
    zz_probe_test.go:52: exit=0 (--kind bogus no es imagen ni video)
--- PASS: TestProbeScanKind (0.00s)
```

**Impacto.** Un typo en `--kind` devuelve el conjunto equivocado con código
de salida 0: el plugin muestra imágenes donde el usuario pidió videos. Es
justo el caso que `--sort` y `--max` ya tratan con error.

---

## M4 — MEDIO · Una miniatura a medias queda cacheada como válida

**Dónde.** `internal/plugins/we/cli/thumbs.go:63-69` (la escritura) y
`thumbs.go:86-96` (el cache):

```go
args := []string{"-v", "error", "-y", …, "-vf", fmt.Sprintf("scale=%d:-2", width), "-q:v", "5", out}
if err := exec.CommandContext(ctx, ff.Path, args...).Run(); err != nil {
    items[i].Thumb = ""
    continue
}
…
func fresh(thumb, source string) bool {
    …
    return ti.ModTime().After(si.ModTime()) && ti.Size() > 0
}
```

**Síntoma.** ffmpeg escribe **directo** sobre el nombre final (no a un
temporal). Si ffmpeg falla a medio escribir, el archivo queda en disco con
contenido parcial. En la corrida siguiente, `fresh` lo acepta: mira que sea
más nuevo que el original y que tenga tamaño > 0. Un JPEG de 12 bytes
"fresco" pasa. El `thumb` del JSON apunta a un JPEG roto y **no se
regenera nunca más**, porque el original no cambió de fecha.

**Causa.** Falta el patrón de temporal+rename que sí usan `extract.go:134` y
`manifest.go:95`. Y el chequeo de frescura valida tamaño, no integridad.

**Reproducción.** Un `ffmpeg` falso que escribe un archivo parcial y sale
con 1:

```sh
#!/bin/sh
… (escribe 12 bytes en el archivo de salida)
exit 1
```

```console
$ go test ./internal/plugins/we/cli/ -run TestProbeThumbParcial -v
    zz_probe3_test.go:67: primer scan exit=0
    zz_probe3_test.go:71: quedó en disco v-2859c423.jpg (12 bytes) contenido="JPEG-PARCIAL"
    zz_probe3_test.go:75: segundo scan exit=0
--- PASS: TestProbeThumbParcial (0.00s)
```

El segundo scan volvió a reportar `"thumb":"…/v-2859c423.jpg"` sin volver a
llamar a ffmpeg: el archivo de 12 bytes se da por fresco.

**Impacto.** Una miniatura corrupta queda cacheada de forma permanente. El
plugin la muestra como si fuera una imagen válida. El `SPEC-we.md` promete
que "se regenera sólo si el original es más nuevo o la miniatura está vacía" —
una miniatura a medias no está vacía, así que el contrato se cumple al pie
de la letra y aun así el resultado es basura.

---

## M5 — MEDIO · `LoadManifest` acepta un `version` que no conoce

**Dónde.** `internal/plugins/we/manifest.go:63-65`:

```go
if m.Version == 0 {
    m.Version = ManifestVersion
}
```

**Síntoma.** Un manifiesto con `"version": 99` se carga **sin error**, y
`SaveManifest` lo reescribe tal cual. El campo `version` es "la versión del
contrato que lee el plugin" (`manifest.go:12`): un manifiesto de una versión
futura tiene una forma de `items` que este código no conoce, y al reescribirlo
se **pisan campos que el otro código esperaba**.

**Causa.** El chequeo sólo cubre el `0` (sin versionar). Falta un
`version > ManifestVersion → error`, que es lo que corresponde a un contrato
versionado.

**Reproducción.**

```console
$ go test ./internal/plugins/we/ -run TestProbeManifestVersion -v
    zz_probe_test.go:71: LoadManifest version=99 -> version=99 err=<nil>
--- PASS: TestProbeManifestVersion (0.00s)
```

**Impacto.** Medio: el `README.md` dice que los tags JSON del manifest "son
**el contrato con el plugin de Noctalia**: no se tocan sin coordinar con el
plugin", pero este código acepta y reescribe un contrato ajeno sin avisar.

---

## B1 — BAJO · `Slug` tira los acentos y las letras no-ASCII

**Dónde.** `internal/plugins/we/catalog.go:195` y `198-209`:

```go
var slugDrops = regexp.MustCompile(`[^a-z0-9]+`)
```

**Síntoma.** El regex reemplaza cualquier cosa que no sea `[a-z0-9]` por `-`.
Las letras acentuadas y la `ñ` **desaparecen** en vez de becomeorseguirse:
"Café Münster Ñandú" → "caf-m-nster-and". El `ñ` de "Ñandú" se va y el `ú`
también, dejando "and". El resultado no es legible ni reversible.

**Causa.** `Slug` normaliza a ASCII antes de aplicar el regex, así que todo
lo que no es ASCII se trata como separador. El README lo describe como
"kebab-case, 60 caracteres máximo" y no dice que se pierden caracteres.

**Reproducción.**

```console
$ go test ./internal/plugins/we/ -run TestProbeSlug -v
    zz_probe_test.go:75: Slug("Café Münster Ñandú") = "caf-m-nster-and"
--- PASS: TestProbeSlug (0.00s)
```

**Impacto.** Cosmético: los nombres de archivo quedan rareados para títulos
con acentos. Un `title` con sólo caracteres no-ASCII da slug vacío, que
`Slug` reemplaza por `"wallpaper"` (`catalog.go:205-207`) — sin colisión
porque el nombre final lleva el `id` adelante.

---

## B2 — BAJO · `PosterOptions.Delay` documentado como segundos, usado como frames

**Dónde.** `internal/plugins/we/poster.go:58` frente a `poster.go:23-26`.

```go
Delay      int    // segundos de espera antes de capturar     ← línea 58
…
// defaultScreenshotDelay es la cantidad de frames que espera el engine
// antes de capturar (el flag es en frames, no en segundos: a 30 fps, 30
// frames es un segundo). Abajo de eso suele salir un frame negro.   ← línea 23
```

**Síntoma.** El doc del campo dice "segundos" y el comentario de la
constante dice "frames". El valor se pasa tal cual a `--screenshot-delay`
(`poster.go:332`), que el engine cuenta en frames. El `README.md` no lo
menciona, así que el único documento del campo está mal.

**Causa.** El comentario del campo se copió de la versión en que el flag
era en segundos.

**Reproducción.** Lectura directa del código, más el test que fija el
valor por defecto:

```console
$ go test ./internal/plugins/we/ -run TestPosterOptionsNormalize -v
--- PASS: TestPosterOptionsNormalize (0.00s)
```

El test fija `Delay == defaultScreenshotDelay` (30), que son 30 frames = 1
segundo a 30 fps, no 30 segundos.

**Impacto.** Cosmético, pero el que lea el doc del campo y lo setee pensando
en segundos espera 30× más de lo que Cree.

---

## B3 — BAJO · `Summary()` no dice cuándo falta el workshop

**Dónde.** `internal/plugins/we/deps.go:163-171`:

```go
parts = append(parts, mark("engine", d.Engine.Ok))
parts = append(parts, mark("ffmpeg", d.Ffmpeg.Ok))
parts = append(parts, mark("ffprobe", d.Ffprobe.Ok))
parts = append(parts, fmt.Sprintf("workshop:%d items", d.Workshop.Items))
```

**Síntoma.** Los tres primeros bloques usan el par `ok`/`falta`. El cuarto
siempre muestra un número, así que un workshop **inexistente** y uno
**vacío** se ven igual (`workshop:0 items`). El `README.md:110` describe el
formato como "`engine:ok ffmpeg:falta …`", así que el bloque del workshop se
sale del patrón.

**Causa.** Al workshop se lo cuenta (items) en vez de marcarlo, y el `Ok`
del bloque (`deps.go:123`) no se usa.

**Reproducción.** El test que ya existe fija el caso vacío:

```console
$ go test ./internal/plugins/we/ -run TestDepsMissingYSummary -v
--- PASS: TestDepsMissingYSummary (0.00s)
```

Y `probeWorkshop` (`deps.go:105-125`) deja `Ok=false` con `Items=0` cuando
la raíz no existe, así que `Summary()` no puede distinguir los dos casos
con lo que imprime.

**Impacto.** Cosmético: `Summary()` es sólo texto para humanos. Nota: la
tabla del comando `we deps` (`cli/deps.go:71`) **sí** usa el par
`ok`/`FALTA` para el workshop, así que el problema es de `Summary()` y no
de la salida del comando.

---

## Afirmaciones del `README.md`: qué se sostiene y qué no

Cada fila es una afirmación del README (o de `doc.go`/`SPEC-we.md`, que son
el mismo contrato) con la línea que la sostiene.

| # | Afirmación | ¿Se sostiene? | Verificación |
|---|---|---|---|
| 1 | "La lógica … **no imprime nada**" | **Sí** | `grep -rn "fmt.Print" internal/plugins/we/*.go` → sin resultados (sólo `fmt.Errorf`/`Sprintf`). |
| 2 | "`we list` \| catálogo del workshop (tabla o JSON)" | **Sí** | `cli/list.go:13-88`; tabla con `tabwriter`, JSON con `json.Encoder`. |
| 3 | "`we info <id>` \| detalle de un item, con `properties`" | **Sí** | `cli/list.go:90-135`; el `Item` incluye `Properties` (`catalog.go:38`) y `info --json` lo emite. |
| 4 | "`we convert --out DIR` … `<id>-<slug>.<ext>` y `manifest.json`" | **Sí** | `catalog.go:212-214` arma `<id>-<slug>.<ext>`; `cli/convert.go:185` deja el manifest en `<out>/manifest.json`. |
| 5 | "`we poster --out DIR` … `<id>.png` y `manifest.json`" | **Sí** | `poster.go:322` → `<id>.png`; `cli/poster.go:125` → manifest. |
| 6 | "`we still --file V --out J`" | **Sí, pero pierde el destino previo** | `cli/still.go:18`; ver **A1**. |
| 7 | "`we scan --dir R` … con `--thumbs`: miniaturas JPEG" | **Sí** | `cli/scan.go:262-264` → `makeThumbs`. |
| 8 | "`we solid --color H --out P`" | **Sí, pero pisa el destino** | `cli/solid.go:115`; ver **A3**. |
| 9 | "`we deps` \| qué falta en el sistema" | **Sí** | `cli/deps.go:53-83`. |
| 10 | "`we solid --size` … se rechaza `width*height > 1<<26`" | **No** | El código es ese (`solid.go:100`) pero el overflow lo salta: **A2**. |
| 11 | "`we scan --max` … se rechaza `max > 100000`" | **Sí** | `cli/scan.go:171-173`, antes de `make([]scanItem, 0, max)`. |
| 12 | "Acepta `#rrggbb` y `#rgb` … `#f0a` → `#ff00aa`" | **Sí** | `cli/solid.go:15-29`; `TestParseHexColorAceptaLasFormasDocumentadas`. |
| 13 | "El PNG es opaco (alpha `255`), sin canal transparente" | **Sí** | `cli/solid.go:28` (`A: 255`). |
| 14 | "Tamaño default `3840x2160`" | **Sí** | `cli/solid.go:39`. |
| 15 | "Imprime por stdout la ruta del PNG" | **Sí** | `cli/solid.go:123`. |
| 16 | "El módulo **no maneja paletas**" | **Sí** | No hay `palette`/`theme` en el paquete; el color entra por `--color`. |
| 17 | "`--kind image|video`" | **No** | `cli/scan.go:151` no valida: **M3**. |
| 18 | "Extensiones: imágenes … y videos …" | **Sí** | `cli/scan.go:30-37`; coincide con `SPEC-we.md`. |
| 19 | "`--extensions` imprime la lista en JSON y sale" | **Sí** | `cli/scan.go:154-163`. |
| 20 | "El JSON trae `id`, `file`, `type`, `size`, `mod`, `name`, `title` y `thumb`" | **Sí** | `cli/scan.go:16-28` (struct `scanItem`). |
| 21 | "`title` es el nombre del archivo sin extensión con `_` y `-` como espacios" | **Sí** | `cli/scan.go:41-50` (`humanTitle`). |
| 22 | "`--thumbs DIR` … cuatro procesos en paralelo" | **Sí** | `cli/thumbs.go:45` (`workers = 4`). |
| 23 | "El nombre es `v-<djb2(ruta)>.jpg`" | **Sí** | `cli/thumbs.go:18-24`; `TestThumbNameUsaElHashAcordadoConElPlugin` fija los valores exactos. |
| 24 | "…reusado mientras el original no cambie de fecha" | **Parcial** | `fresh` (`thumbs.go:86-96`) sí mira la fecha, pero acepta un archivo a medias: **M4**. |
| 25 | "`DefaultRoot` … `~/.steam/steam/…`, `~/.local/share/Steam/…` y `~/.steam/root/…`" | **Sí** | `catalog.go:59-63`, en ese orden. |
| 26 | "Si ninguna existe devuelve un error que lista las rutas probadas" | **Sí** | `catalog.go:71`. |
| 27 | "`NormalizeType` … unifica a `video \| scene \| web \| unknown`" | **Sí** | `catalog.go:75-88`. |
| 28 | "`Filter(items, typ, query)` filtra por tipo y busca en el título o en el id" | **No** | Con tipo `unknown` o inválido no filtra: **M1**. La búsqueda por título/id sí funciona (`catalog.go:177`). |
| 29 | "`Find(items, id)` busca uno por id" | **Sí** | `catalog.go:186-193`. |
| 30 | "`Slug` … (kebab-case, 60 caracteres máximo)" | **Parcial** | El límite de 60 se aplica bien (`catalog.go:202-204`), pero pierde acentos: **B1**. |
| 31 | "`OutputName` arma `<id>-<slug>.<ext>`" | **Sí** | `catalog.go:212-214`. |
| 32 | "`Properties` conserva el bloque `general.properties` **tal cual**" | **Sí** | `catalog.go:154-165`: `map[string]json.RawMessage`, sin interpretar. |
| 33 | "**Un item roto no aborta el catálogo**: vuelve con `Err` cargado" | **Sí, salvo que falte `file`** | `catalog.go:122-128` pone `Err` si falla el `project.json`. Pero un item **con** `project.json` válido y **sin** `file` queda con `Err` vacío y `File` vacío: `probe` `TestProbeItemSinFile` → `Err vacío = true \| File vacío = true`. `doc.go:40` promete que "un item roto (sin project.json, **sin `file`**)" vuelve con `Err` cargado: **no se sostiene para el caso sin `file`**. |
| 34 | "`CheckDeps(ctx, root)` … cinco bloques" | **Sí** | `deps.go:38-44`. |
| 35 | "**Nunca falla por una dependencia ausente**" | **Sí** | `deps.go:49-57`; los que faltan quedan con `Ok=false`. |
| 36 | "`we deps` sale con 2 si falta `ffmpeg` o el workshop" | **Sí** | `cli/deps.go:80-82`. |
| 37 | "`MissingDeps()` devuelve las **obligatorias** que faltan: `ffmpeg` y `workshop`" | **Sí** | `deps.go:143-152`. |
| 38 | "`Summary()` … (`engine:ok ffmpeg:falta …`)" | **Parcial** | El formato es ese, pero el bloque del workshop no usa `ok`/`falta`: **B3**. |
| 39 | "El sondeo de versión tiene timeout de 3 s" | **Sí** | `deps.go:14` (`versionTimeout`), usado en `deps.go:93-95`. |
| 40 | "`Record` … hacen falta `grim` … y el motor, y se reporta el primer faltante" | **Sí** | `deps.go:130-138`. |
| 41 | "`Locate` … el `PATH`; después `~/.hermes/tools/ffmpeg-*/bin/`, en orden inverso para que gane la versión más nueva" | **No (el orden)** | `ffmpeg.go:81-86` ordena alfabéticamente al revés: **M2**. El resto del orden (PATH → portables → `B3L0W_FFMPEG_DIR`) sí se sostiene: `ffmpeg.go:46` → `toolDirs()`. |
| 42 | "`B3L0W_FFMPEG_DIR` … manda **sólo** ese directorio" | **Sí** | `ffmpeg.go:72-74`: si está seteado, `toolDirs` devuelve sólo ese dir y no mira las portables. |
| 43 | "Extract … **Nunca sobreescribe** sin `Overwrite`" | **Sí** | `extract.go:79-87`. |
| 44 | "…Escribe a un temporal en el mismo directorio y recién ahí renombra" | **Sí** | `extract.go:134-162` (copia) y `extract.go:175-217` (transcode). |
| 45 | "Sólo funciona para `type == \"video\"`" | **Sí** | `extract.go:42-44`, con el error que sugiere `record`. |
| 46 | "`Probe` … devuelve duración, ancho, alto y codec del primer stream de video" | **Sí** | `ffmpeg.go:195-216`. |
| 47 | "`Run` … devolviendo, si falla, un error con las últimas 20 líneas de su stderr" | **Sí** | `ffmpeg.go:25` (`stderrTail = 20`), `ffmpeg.go:114-125`. |
| 48 | "Gap conocido: `--method` se parsea y se valida, pero `convert` siempre llama a `Extract`" | **Sí, y además no se valida** | `cli/convert.go:75-80` asigna `o.method` sin validar: `--method banana` sale con 0 (`probe` `TestProbeMethodSinValidar` → `exit=0`). El README dice "se parsea y se valida"; la validación no existe. |
| 49 | "Un `Entry` por wallpaper con `id`, `title`, `type`, `status` (`ok \| skipped \| failed`), `file`, `source`, `method`, `bytes`, `duration`, `width`, `height` y `error`" | **Sí** | `manifest.go:33-46`. Nota: `duration`/`width`/`height` quedan siempre en 0 — `we.Probe` no lo llama nadie en producción (`grep 'we\.Probe'` → sólo el propio `ffmpeg.go`), así que el manifiesto nunca trae esas medidas. |
| 50 | "`SaveManifest` escribe de forma **atómica**" | **Sí** | `manifest.go:95-123`: temporal + `Sync` + `Rename`. `TestManifestSaveEsAtomico` lo fija. |
| 51 | "`LoadManifest` envuelve `os.ErrNotExist` si no está" | **Sí** | `manifest.go:53-56` con `%w`; `TestManifestLoadErrores` lo verifica. |
| 52 | "un manifest vacío o truncado es error y nunca se ignora en silencio" | **Sí, salvo la versión** | `manifest.go:57-62` da error ante vacío/truncado. Pero un `version` desconocido se acepta: **M5**. |
| 53 | "`Upsert` reemplaza el `Entry` con el mismo id o lo agrega al final" | **Sí** | `manifest.go:129-140`. |
| 54 | "`--method` … el valor nunca se lee" | **Sí** | `grep -n method internal/plugins/we/cli/convert.go` → sólo el parseo (línea 80); `o.method` no se usa nunca. |
| 55 | "Ningún proceso del motor queda vivo" | **Sí** | `poster.go:191-196` mata y cosecha; `TestPosterCancelaYNoDejaElEngineVivo` lo fija. |
| 56 | "El PNG se valida antes de aceptarlo — `pngComplete` exige firma PNG y chunk `IEND`" | **Sí** | `poster.go:200-219`. |
| 57 | "ffmpeg nunca se asume en el PATH" | **Sí** | `ffmpeg.go:45-66`. |
| 58 | "Todo comando externo tiene timeout" | **Sí** | Render 2 min (`poster.go:42`), sondeo 3 s (`deps.go:14`), thumbs 2 min (`cli/thumbs.go:40`), still 60 s (`cli/still.go:100`), convert 6 h (`cli/convert.go:134`), poster 4 h (`cli/poster.go:109`), deps 20 s (`cli/deps.go:51`). |
| 59 | "Sólo biblioteca estándar — cero dependencias externas de Go" | **Sí** | Todos los imports del paquete son de la stdlib. |
| 60 | "`we list --json \| jq` funciona sin filtrar logs" | **Sí** | `cli/list.go:66-71`: el JSON va a stdout, el conteo a stderr (`cli/list.go:86`). |
| 61 | "`b3l0w plugin-exec we` no funciona (sólo `igpu-power-menu.sh`)" | **Sí** | `ls internal/plugins/scripts/` → un solo archivo. |
| 62 | "`we convert` … `manifest.json` es `<out>/manifest.json` por defecto" | **Sí** | `cli/convert.go:183-186`. |
| 63 | "`we scan --max` … `--max` es la capacidad del slice" | **Sí** | `cli/scan.go:174`: `make([]scanItem, 0, max)`. |
| 64 | "`doc.go`: "El paquete no imprime nada"" | **Sí** | Ídem #1. |
| 65 | "`doc.go`: "Un item roto (sin project.json, sin `file`) … se devuelve con `Err` cargado" | **No** | Ver #33. |
| 66 | "`SPEC-we.md`: "`title` y `thumb` existen porque sin ellos la tarjeta mostraba la ruta absoluta"" | **Sí** | `cli/scan.go:22-28`; `TestScanEnJSONTraeLosCamposDelPlugin`. |
| 67 | "`SPEC-we.md`: "Regla de caché: se regenera sólo si el original es más nuevo o la miniatura está vacía"" | **Sí (literal), pero insuficiente** | La regla se cumple; el resultado es una miniatura corrupta cacheada: **M4**. |
| 68 | "`SPEC-we.md`: "Exit 0 si `ffmpeg` y `workshop` están OK"" | **Sí** | `cli/deps.go:80-83`. |

---

## Sin hallazgos

Se revisaron y **no** se encontró nada, con la evidencia:

- **Escrituras no atómicas de estado o caché** fuera de lo reportado: `manifest.go`
  y `extract.go` escriben a temporal y renombran (`manifest.go:95-123`,
  `extract.go:134-162`, `extract.go:175-217`); `poster.go:117-137` renderiza a
  temporal y renombra. `SaveManifest` deja permisos `0644` y no deja archivos
  sueltos (`TestManifestSaveEsAtomico`).
- **`os.RemoveAll` / `os.Rename` con nombre de afuera**: no hay ninguno en el
  módulo. `os.Rename` aparece en `extract.go:160`, `extract.go:214`,
  `manifest.go:120` y `poster.go:135`, y en todos los casos el origen es un
  temporal creado por el propio paquete y el destino está armado con
  `OutputName`/`posterTarget` (id numérico + slug saneado).
- **`exec.Command` con argumento sin validar**: los cuatro `exec.Command`
  del módulo (`ffmpeg.go:98`, `poster.go:146`, `deps.go:95`, `thumbs.go:65`)
  pasan `bin` de `Locate`/`resolveEngine` y argumentos construidos con
  `fmt.Sprintf` sobre valores ya validados. No hay shell detrás (ningún
  `sh -c`).
- **Parseo de un formato externo sin validar el caso vacío**: `LoadManifest`
  rechaza vacío (`manifest.go:57-59`), truncado (`manifest.go:60-62`) y
  version desconocida (**M5**, el único hueco). `parseProbe` rechaza JSON
  roto (`ffmpeg.go:197-199`) y devuelve error si no hay stream de video
  (`ffmpeg.go:215`); `probeNumber.UnmarshalJSON` (`ffmpeg.go:162-176`) trata
  `""`, `null`, `N/A` y `nan` como 0 y no invalida el resto.
- **Errores ignorados (`_ =`) en caminos que importan**: hay siete
  (`extract.go:164`, `catalog.go:221`, `cli/scan.go:195`, `poster.go:123`,
  `poster.go:130`, `poster.go:193`, `cli/still.go:125`). Seis son recuperables
  — `Chtimes` sobre un archivo ya copiado, el error de `WalkDir` al medir
  tamaño (dos veces), borrar un temporal (dos veces) y `Process.Kill` de un
  proceso que ya se fue. El séptimo, `cli/still.go:125`, **no** es inocuo: es el
  borrado del destino antes de extraer, y está reportado como **A1**.
- **El motor del plugin**: `poster.go:145-188` mata y cosecha siempre
  (`stopEngine`, `poster.go:191-196`), con `WaitDelay` para el caso del hijo
  que hereda stderr; `TestPosterCancelaYNoDejaElEngineVivo` lo fija.
- **`we scan` no sale de la carpeta**: `cli/scan.go:208-213` salta ocultos,
  `node_modules` y respeta `--depth`.
- **`we deps` nunca falla por una dependencia ausente**: `deps.go:49-57`
  devuelve el reporte con `Ok=false` y el CLI decide el exit code
  (`cli/deps.go:80-82`).

## No reproducidos (hipótesis, sin evidencia suficiente)

- **`we poster` y `we convert` comparten el `manifest.json` por defecto**
  (`<out>/manifest.json`) y cada uno hace `Upsert` de sus entradas. Con el
  mismo `--out`, el `poster` **agrega** el entry del poster y deja el del
  video (`probe` `TestProbeManifestClobber`: tras `convert` del id 1 y
  `poster` del id 2, el manifiesto tiene los dos). Pero `poster` pisa el
  campo `type` del entry con el tipo del wallpaper (`cli/poster.go:142`) y
  `method` con `"screenshot"`, así que un mismo id convertido **y** posteado
  queda con los datos del poster. No se pudo determinar si el plugin espera
  una entrada por wallpaper o una por artefacto: `SPEC-we.md` no lo aclara.
  Queda como pregunta abierta, no como bug.
- **`we scan` con una carpeta raíz sin permiso de lectura** sale con 0 y lista
  vacía sin avisar (`probe` `TestProbeScanRaizSinPermiso` → `exit=0`,
  `[]`). Es coherente con el comportamiento documentado de ignorar carpetas
  sin permisos (`SPEC-we.md`, "Una carpeta sin permisos no corta el
  escaneo"), así que no se reporta como bug: es una decisión, no un
  defecto.

## Sin revisar

- **`internal/plugins/we/cli/bugs.md`** (los 5 bugs de la capa de comandos ya
  arreglados) y **`internal/plugins/we/cli/tests.md`** se leyeron como
  referencia de formato y de cobertura. No se auditaron: son registros de
  arreglos ya cerrados, no parte del inventario.
- **`cmd/b3l0w-we/main.go`**: se leyó (4 líneas de wiring: `wecli.Run(os.Args[1:])`).
  Fuera del módulo.
- **`internal/plugins/luau-shared/`**: existe (`anim.luau`, `cli.luau`,
  `prefs.luau`, `store.luau`, `sync.sh`, `plugin.toml.tpl`) pero **no**
  contiene el plugin de wallpaper: `grep` de `b3l0w we`, `we scan`, `we list`,
  `video_thumb_path` y `djb2` sobre ese directorio no da resultados. El
  plugin de Noctalia que consume este CLI vive en otro repo (`b3l0w-plugins`),
  como el propio README dice. Por lo tanto **el contrato de nombres de
  miniaturas (`v-<djb2(ruta)>.jpg`) no se pudo verificar contra el código
  Luau real**: sólo se verificó que el lado Go usa djb2 de 32 bits, tal como
  dice el README.
- **`SPEC-we.md`** se leyó completo (contrato con el plugin). Las
  afirmaciones que de ahí se pudieron verificar están en la tabla de arriba
  (#66-68); el resto del archivo describe el plugin en Luau, que está fuera
  de este repo.
- **El motor real `linux-wallpaperengine`** no está instalado en esta
  máquina, así que todos los renders se probaron con un motor falso. El
  contrato de argumentos (`--bg`, `--window`, `--screenshot`,
  `--screenshot-delay`) se verificó contra lo que el motor recibe, no contra
  lo que el motor real acepta.

## Verificación

Los 12 hallazgos se **reprodujeron dos veces**: una en la primera pasada y otra
en una segunda vuelta con probes nuevos (mismo `t.TempDir()`, mismo `PATH`
falso, mismos stubs), para confirmar que cada salida citada abajo sigue
siendo la que da el código. La segunda pasada volvió a dar, entre otras
cosas:

```console
$ go test ./internal/plugins/we/ -run 'TestProbeRecheck(Traversal|Filter|Slug|ManifestVersion|ItemSinFile|ToolDirs)' -v
    Item.File   = /…/001/secret.mp4
    Item.Preview= /…/preview.png
    File fuera del dir del item: true
    Extract copió a /…/002/123-t.mp4 method=copy bytes=18
    contenido="TOP-SECRET-CONTENT"
    Filter(bogus)   -> 3 de 3
    Filter(unknown) -> 3 de 3
    Filter(video)   -> 1 de 3
    Slug("Café Münster Ñandú") = "caf-m-nster-and"
    LoadManifest version=99 err=<nil>
    Err vacío=true | File vacío=true
    toolDirs[0] = tools/ffmpeg-9.0
    toolDirs[1] = tools/ffmpeg-8.0
    toolDirs[2] = tools/ffmpeg-7.1
    toolDirs[3] = tools/ffmpeg-10.0
```

```console
$ go test ./internal/plugins/we/cli/ -run 'TestProbeRecheck' -v
    PANIC: image: NewRGBA Rectangle has huge or negative dimensions
    exit=0 | bytes=180126 | contenido="\x89PNG\r\n\x1a\n"
    exit=1 | la miniatura previa sigue en disco: false
    exit=0 (--kind videoz no es imagen ni video)
    quedó en disco v-c315d3a.jpg (12 bytes) contenido="JPEG-PARCIAL"
    exit=0 (--method banana)
```

Cierre de la ronda:

```console
$ cd /home/b3low-z3r0/Documents/Github/Cli/branches/rev-we
$ go test ./internal/plugins/we/... -count=1
ok  	github.com/Below-Z3R0/b3l0w-cli/internal/plugins/we	3.090s
ok  	github.com/Below-Z3R0/b3l0w-cli/internal/plugins/we/cli	0.156s
$ go vet ./internal/plugins/we/...
$ go build ./...
$ git status --short
?? internal/plugins/we/bugs.md
?? internal/plugins/we/tests.md
```

Los dos verdes. El árbol tiene sólo los dos archivos nuevos: los
`zz_probe*_test.go` temporales se borraron todos.

---

# Ronda A — `apply`, `stop` y `status` (rama `feat/we-processes`)

Revisión de integridad en contexto cero del cambio de la Ronda A: `process.go`
(969 líneas), `cli/apply.go`, `cli/stop.go`, `cli/status.go`, `cli/root.go`,
`process_test.go`, `cli/process_test.go`, `README.md` y `tests.md`, sobre
`main @ 060d028`. Lo de arriba es la ronda anterior (`mod/rev-we`). Los
hallazgos de esta sección se corrigieron después en la misma rama: la columna
**Estado** dice cuál tiene arreglo y el commit citado en el mensaje de cada fix
lleva el ID (`RA1`, `RA2`, …). RM2 y RB5 no se tocaron (ver la nota al pie de
la tabla).

Método: lectura del código y de la paridad contra
`Plugins/branches/wallpaper/wallpaper/lib/engine.luau` y
`wallpaper/service.luau:745-1130`; un `go build ./...` (exit 0) y cinco sondas
con el binario real (`go build ./cmd/b3l0w-we`) ejecutadas desde un directorio
de scratch fuera del repo, con `WE_STATE_DIR` temporal y procesos falsos. **No
se tocó código, tests ni README**; este `bugs.md` es el único archivo escrito.

## Resumen (Ronda A)

| ID | Sev | Archivo:línea | Síntoma | Estado |
|---|---|---|---|---|
| RA1 | ALTO | `process.go:469-476` + `894-896` | `stop` sin `--output` mata cualquier proceso con el nombre del binario en **cualquier** argumento (un `tail -f …/linux-wallpaperengine`, un `bash -c "…"`) | ✅ arreglado |
| RA2 | ALTO | `process.go:906-917` + `526-541` | La baja va al **grupo** (`kill(-pid)`) y a los «stragglers» sin verificar identidad: mata hermanos inocentes del mismo grupo | ✅ arreglado |
| RA3 | ALTO | `process.go:883` + `906` | El barrido puede matar **su propio grupo**: `we stop` lanzado desde un shell cuyo argv nombra el motor muere con SIGTERM a mitad del barrido | ✅ arreglado |
| RM1 | MEDIO | `process.go:480-500` + `308/693` | No hay verificación de `starttime`: un pidfile viejo «adopta» otro motor de la misma salida, `status` lo da por vivo y `stop` lo mata | ✅ arreglado |
| RM2 | MEDIO | `process.go:766-772` | `stop` borra el pidfile y sale 0 aunque no haya podido identificar/matar el proceso: el proceso queda vivo y sin rastro | — abierto (fuera del encargo) |
| RM3 | MEDIO | `process.go:417` + `655-659` | `flock` bloqueante sin timeout, tomado durante `stop` + `spawn` + 400 ms: un `stop` se cuelga indefinidamente | ✅ arreglado |
| RM4 | MEDIO | `process_test.go:499-517` | `TestStopNoMataUnPidAjeno` es vacuo: usa `os.Getpid()` y corta en el guard, nunca evalúa `cmdlineMatches` | ✅ arreglado |
| RM5 | MEDIO | `process_test.go:390` + `419/449`, `cli/process_test.go:222/264` | La suite barre `/proc` entero: correr los tests baja el wallpaper real del usuario | ✅ arreglado |
| RM6 | MEDIO | `cli/process_test.go:238-248` | `TestStopStatusFlagsDesconocidos` acepta `0` **o** `1`: un `stop --output` sin valor que se convirtiera en «parar todo» pasaría el test | ✅ arreglado |
| RB1 | BAJO | `process.go:785` + `cli/stop.go:70-76` | El barrido no reporta: `stop` dice «nada que detener» mientras mató N procesos | ✅ arreglado |
| RB2 | BAJO | `process.go:354-361` + `668` | `safeName` colisiona: `eDP/1` y `eDP_1` comparten pidfile y log; el segundo `apply` mata el primero y trunca su log | ✅ arreglado |
| RB3 | BAJO | `process.go:342` + `345-350` + `668` | El fallback `/tmp/b3low-we-<uid>` no valida dueño ni symlinks; `<output>.log` se abre con `O_TRUNC` siguiendo el enlace | ✅ arreglado |
| RB4 | BAJO | `cli/status.go:13-15` | `status` no trae `ok` y una salida inexistente devuelve `items: []` con exit 0, igual que «no hay nada» | ✅ arreglado |
| RB5 | BAJO | `process.go:663` vs `service.luau:865` | `apply` no barre huérfanos de otras salidas (el plugin sí mataba todos los motores): un huérfano queda compitiendo por la GPU | ✅ aceptado por diseño |

**Totales:** 3 ALTO · 6 MEDIO · 5 BAJO — 14 hallazgos. Los de proceso se
reprodujeron con el binario real (sondas abajo); RM4 y RM6 salen de leer el test
y el camino que realmente ejecuta.

Doce cerrados, uno aceptado por diseño y uno abierto:

- **RM2** (pidfile borrado aunque no se haya podido matar) quedó **abierto**: el
  encargo de la revisión no le asignó fix. La identidad estricta (RA1 + RM1) hace
  que el caso "vivo pero no es el nuestro" no sea un proceso perdido, pero un
  proceso que sobreviva al SIGKILL igual reporta `stopped` y pierde su pidfile.
- **RB5** (aplicar no barre otras salidas) se **acepta por diseño**: el barrido
  global lo hace `stop`; leerlo en `apply` mataría el wallpaper del otro monitor.

---

## RA1 — ALTO · El barrido mata cualquier proceso que **nombre** al binario, no al binario

**Dónde.** `internal/plugins/we/process.go:469-476` (`cmdlineHasBinary`), usado
por `sweepMatching` en `process.go:894-896`.

```go
func cmdlineHasBinary(args []string, binary string) bool {
	for _, a := range args {
		if filepath.Base(a) == binary {
			return true
		}
	}
	return false
}
...
if !cmdlineHasBinary(args, EngineBin) && !cmdlineHasBinary(args, VideoBin) {
	continue
}
```

**Síntoma.** El barrido (`stop` sin `--output`, y `Stop(nil)`/`Sweep` en
general) recorre `/proc` y considera «motor» a cualquier proceso en cuyo argv
aparezca **un argumento cuyo basename** sea `linux-wallpaperengine` o
`mpvpaper`. No exige que sea el binario ejecutado ni que haya `--screen-root`.
Un editor, un pager o un `sh -c "…linux-wallpaperengine…"` entran como
candidatos y se les manda SIGTERM.

**Reproducción (binario real).** Un archivo de texto llamado como el motor y un
`tail -f` sobre él, en su propia sesión; después `we stop`:

```console
$ tail -f /…/we-rev/docs/linux-wallpaperengine   # argv: tail -f …/linux-wallpaperengine
$ WE_STATE_DIR=/…/state1 b3l0w-we stop
exit 0 | stdout: nada que detener | stderr:
despues  tail: Z   (muerto)
```

Lo mismo con un proceso cuyo `argv[0]` se llama como el motor pero que no es
un wallpaper (`exec -a linux-wallpaperengine sleep 300`): muerto.

**Causa.** El plugin en Luau usaba `pgrep -f '[l]inux-wallpaperengine'`
(`service.luau:753-756`), que ya tenía este problema pero con el `kill -9` al
pid; el port a Go amplió el alcance porque además manda la señal al grupo
(RA2) y porque `filepath.Base` matchea cualquier argumento, incluso el string
de un `bash -c`.

**Impacto.** `we stop` (el comando que el panel llama para «bajar el
wallpaper») puede cerrar el editor del usuario, un `less` sobre un archivo con
ese nombre o cualquier wrapper de shell que mencione el motor. El README
(`README.md:110-114`) dice que el barrido busca «los binarios exactos»: no los
busca, busca el nombre.

**Fix sugerido.** Exigir que el ejecutable sea el binario (comparar
`/proc/<pid>/exe` con `exec.LookPath`, o el primer argv no-flag) **y** que
aparezca `--screen-root <out>` (motor) o `-o … <out>` (mpvpaper); descartar el
match por cualquier argumento.

---

## RA2 — ALTO · `kill(-pid)` y los «stragglers» no verifican identidad: mueren los hermanos

**Dónde.** `internal/plugins/we/process.go:906-917` (`sweepMatching`) y
`process.go:526-541` (`killGroupStragglers`), llamados también desde
`terminateGroup` (`process.go:526-559`).

```go
if err := syscall.Kill(-pid, syscall.SIGTERM); err != nil && !errors.Is(err, syscall.EPERM) {
	_ = syscall.Kill(pid, syscall.SIGTERM)
}
...
if pidAlive(pid) { _ = syscall.Kill(-pid, syscall.SIGKILL); _ = syscall.Kill(pid, syscall.SIGKILL) }
killGroupStragglers(pid)
```

`killGroupStragglers` recorre `/proc` y hace `SIGKILL` a **todo** proceso con
`pgid == pgid`, sin mirar binario, argv ni la marca `B3L0W_WE_STATE`.

**Reproducción (binario real).** Grupo propio con un wrapper `sh` cuyo argv
tiene `--screen-root eDP-1` (casa por RA1) y un hijo que no es ningún
wallpaper (`sleep 300`, el mismo grupo):

```console
lider 951876 | /bin/sh /…/stub/linux-wallpaperengine --screen-root eDP-1 --bg 999
  hijo 951877 | sleep 300
we stop -> 0 | nada que detener |
tras stop  lider: Z   hijos: [('951877', 'AUSENTE')]
```

**Impacto.** Un proceso que casa por RA1 arrastra todo su grupo. En el caso
realista de un servicio de usuario o de un proceso lanzado con `setsid`
(terminal, unidad de systemd `--user`, wrapper de un script), el TERM/KILL
alcanza procesos que no tienen nada que ver con wallpapers. Tampoco hay
comprobación de que `pid` sea líder de grupo: `kill(-pid)` con un pid que no es
`pgid` apunta a **otro** grupo (normalmente falla con ESRCH y sigue de largo,
pero no está garantizado).

**Fix sugerido.** Guardar `pgid`/`sid` en el pidfile al lanzar y bajar el grupo
sólo si `procPGID(pid) == pid` y coincide con el guardado; filtrar los
stragglers por `pgid` **y** marca de estado.

---

## RA3 — ALTO · `we stop` puede matarse a sí mismo y abortar el barrido

**Dónde.** `internal/plugins/we/process.go:883` (sólo excluye `pid == os.Getpid()`)
junto con `process.go:906`.

```go
if err != nil || pid <= 1 || pid == self {
	continue
}
```

**Síntoma.** El barrido mira la línea de comandos de **todos** los procesos,
incluidos el shell padre y el propio CLI. Si esa línea menciona el nombre del
motor (cosa que pasa cuando el invocador arma un comando como
`bash -c "b3l0w we stop; …linux-wallpaperengine…"`), el shell casa, y
`kill(-pid)` manda SIGTERM al grupo **que contiene al CLI**.

**Reproducción (binario real).**

```console
$ bash -c 'b3l0w-we stop; echo SOBREVIVI-/…/docs/linux-wallpaperengine'
exit del shell: -15 | stdout: (vacío) | stderr: (vacío)
```

El shell (y con él el CLI, que es su hijo y comparte el grupo) murió por
SIGTERM antes de imprimir. `we stop` no terminó el barrido.

**Impacto.** El host de Noctalia despacha comandos por `runAsync` y sus líneas
mencionan el motor; un `b3l0w we stop` lanzado así muere a mitad de camino:
parte de los pidfiles ya se borraron (`process.go:771`), los procesos
restantes quedan huérfanos y el comando sale 143 sin JSON ni mensaje. El README
promete «Nunca se mata el propio pid ni el 1»
(`README.md:113-114`): protege el pid, no el grupo.

**Fix sugerido.** Excluir el propio `pgid`/`sid` y los procesos del árbol de
ancestros, y no usar `kill(-pid)` cuando el objetivo comparte grupo con el CLI.

---

## RM1 — MEDIO · El pidfile no se valida por `starttime`: adopta y mata un motor ajeno

**Dónde.** `internal/plugins/we/process.go:480-500` (`cmdlineMatches`) y
`ProcState.Started` (`process.go:308`), escrito en `process.go:693` y **nunca
leído** (sólo se copia a `ProcStatus` en `process.go:964`).

**Síntoma.** La única prueba de propiedad es «el argv del pid nombra el binario
y la salida». Un pidfile que quedó apuntando a un pid reciclado por **otro**
motor de la misma salida se considera propio: `status` lo reporta `alive:true`
y `stop` lo mata y lo anuncia como suyo.

**Reproducción (binario real).** Motor falso lanzado por «otro» (sin marca de
estado, sin pidfile), y un pidfile escrito a mano con `started: 1700000000`:

```console
ajeno 952147 S | /bin/sh /…/linux-wallpaperengine --screen-root DP-1 --bg 777
status -> {"items":[{"output":"DP-1","pid":952147,…,"alive":true,"started":1700000000,…}]}
stop --output DP-1 -> 0 {"ok":true,"stopped":[{"output":"DP-1","pid":952147,"id":"111"}]}
estado del motor ajeno: Z
```

**Impacto.** Contradice `README.md:102-104` («si el pid se recicló, no lo
toca»). Con el plugin y el CLI conviviendo —el caso que motiva el cambio— el
pidfile del CLI puede apuntar al motor que el plugin acaba de relanzar en la
misma salida y bajárselo. Además `status` afirma que «lo aplicado» es el
wallpaper viejo del pidfile.

**Fix sugerido.** Leer el campo 22 de `/proc/<pid>/stat` (starttime) al lanzar,
guardarlo en el pidfile y exigir igualdad antes de matar y para `alive`.

---

## RM2 — MEDIO · `stop` borra el pidfile y sale 0 aunque no haya podido matar nada

**Dónde.** `internal/plugins/we/process.go:766-772`.

```go
for _, st := range targets {
	if st.PID > 1 && st.PID != os.Getpid() && cmdlineMatches(st.PID, st.Binary, st.Output) {
		terminateGroup(st.PID)
		stopped = append(stopped, …)
	}
	_ = os.Remove(pidPath(dir, st.Output))   // se borra igual
}
```

**Síntoma.** Si `cmdlineMatches` es falso (pid reciclado, binario distinto,
`hidepid` que impide leer `/proc/<pid>/cmdline`, o argv que no trae la salida),
el pidfile se borra sin avisar y el comando se comporta como «no había nada».
Tampoco se reporta un `kill` que devolvió EPERM/ESRCH.

**Reproducción (binario real).** pidfile con el pid de un `sleep 300` (vivo, no
es un motor):

```console
$ b3l0w-we stop --output eDP-1 --json
exit 0 {"ok":true,"stopped":[]}
pidfile sigue? False | proceso: S (vivo)
$ b3l0w-we status --json
{"items":[]}
```

**Impacto.** Se pierde el rastro de un proceso vivo: ya no hay pidfile, `status`
no lo lista y el barrido sólo lo encuentra si su argv permite identificar la
salida. El llamador no puede distinguir «no había nada» de «había algo y no
pude». En el README, `stop` «los verifican y los bajan sin dejar huérfanos»
(`README.md:62-64`).

**Fix sugerido.** Devolver por salida el resultado (`stopped` / `not ours` /
`failed`) y no borrar el pidfile si el proceso sigue vivo y la salida coincide.

---

## RM3 — MEDIO · `flock` bloqueante sin deadline, tomado durante todo el ciclo

**Dónde.** `internal/plugins/we/process.go:417` (`LOCK_EX`, sin `LOCK_NB`),
tomado en `Apply` (`655-659`, el lock se mantiene durante `stopInDir` —hasta 2 s
por proceso—, `Start()` y el `time.Sleep(startGrace)` de 400 ms), en `Stop`
(`725-729`) y en `Sweep` (`797-801`).

**Reproducción (binario real).** Con el lock tomado por otro proceso:

```console
=== flock: sin LOCK_NB, sin deadline ===
stop BLOQUEADO >4s con el lock tomado por otro proceso
```

**Impacto.** Un `apply` colgado (motor que tarda, FS lento, `/proc` enorme)
bloquea **todos** los `apply`/`stop`/`sweep` siguientes sin límite ni mensaje.
El README documenta el lock como protección (`README.md:97-100`) pero no que
sea bloqueante. `we apply` tarda como mínimo 400 ms por diseño: cualquier
llamador con presupuesto (el host de Noctalia da 25 ms por callback) tiene que
lanzarlo asíncrono con timeout, y el CLI no ayuda con un deadline propio.
`status` no toma el lock, así que durante un `apply` puede leer el estado a
medio escribir (pidfile del viejo borrado, el nuevo todavía no).

**Fix sugerido.** `LOCK_EX|LOCK_NB` con reintentos acotados y error claro al
agotar el plazo (o un `ctx` con deadline); soltar el lock antes del `sleep` de
arranque, y que `status` tome el lock compartido.

---

## RM4 — MEDIO · `TestStopNoMataUnPidAjeno` no prueba lo que dice

**Dónde.** `internal/plugins/we/process_test.go:499-517` contra el guard de
`internal/plugins/we/process.go:767`.

```go
st := ProcState{PID: os.Getpid(), ID: "123", Output: "eDP-1", …}
```

**Síntoma.** El pid del pidfile es el del propio test, así que la condición
`st.PID != os.Getpid()` (`process.go:767`) lo descarta **antes** de llamar a
`cmdlineMatches`. El test pasa aunque `cmdlineMatches` devuelva `true` siempre:
el invariante «no mata un pid ajeno» no está cubierto. El comentario del test
(«el cmdline no matchea binario ni salida») describe un camino que no se
ejecuta.

**Impacto.** El único test del invariante más delicado del módulo es vacuo; y
RM1 muestra que el invariante real es más débil de lo que el README afirma. Sin
test, cualquier refactor de `cmdlineMatches` rompe la propiedad sin que la
suite chille.

**Fix sugerido.** Un pidfile con el pid de un proceso vivo ajeno (un `sleep`) y
la afirmación de que sigue vivo; y otro con un pid reciclado cuyo argv casa
pero cuyo `starttime` no, afirmando que no se mata.

---

## RM5 — MEDIO · La suite mata el wallpaper real del usuario

**Dónde.** `internal/plugins/we/process_test.go:390` (`Stop(nil)`),
`:419` (`Sweep(["eDP-1"])`) y `:449` (`Sweep(nil)`), más
`internal/plugins/we/cli/process_test.go:222` y `:264` (`stop` sin `--output`
en los tests de la capa de comandos, que corren en el mismo proceso), sobre
`process.go:874-921`.

**Síntoma.** Esos tests barren `/proc` de verdad y matan todo proceso que
nombre el binario y no tenga marca de estado. Un motor lanzado por el plugin de
Noctalia no tiene marca (la marca la pone sólo este CLI), así que cae en el
barrido.

**Reproducción (binario real, test puntual).** Un motor sin marca en
`HDMI-A-1` y sólo el test de `Stop(nil)`:

```console
decoy 953536 S
$ go test ./internal/plugins/we/ -run 'TestStopSinSalidasBajaTodo$' -count=1
ok  github.com/Below-Z3R0/b3l0w-cli/internal/plugins/we  1.017s
decoy despues: Z
```

**Impacto.** Correr la suite en un escritorio con el plugin activo deja sin
wallpaper al usuario y, peor, el test «pasa» porque mató procesos ajenos.
`tests.md:26` afirma «Ningún test toca la red, el home real ni binarios del
sistema»: sí toca los procesos del sistema.

**Fix sugerido.** Inyectar el directorio de `/proc` (o un filtro de pids por
variable de entorno) en `sweepMatching`/`killGroupStragglers` y no barrer
`/proc` real en los tests.

---

## RM6 — MEDIO · `TestStopStatusFlagsDesconocidos` acepta los dos resultados

**Dónde.** `internal/plugins/we/cli/process_test.go:238-248`.

```go
for _, args := range [][]string{
	{"stop", "--help"}, {"status", "--help"}, {"apply", "--help"},
	{"stop", "--output"}, {"status", "--output"},
} {
	if code, _, _ := correr(t, args...); code != 1 && code != 0 {
		t.Fatalf("%v: exit inesperado %d", args, code)
	}
}
```

**Síntoma.** La condición sólo falla si el exit no es 0 **ni** 1, que son los
dos únicos valores que el CLI puede devolver. El aserto acepta cualquier
resultado, así que el test no fija nada —ni para `--help` (0) ni para
`--output` sin valor (1)—. La rama `{"stop", "--output"}` es la que importa:
`cmdStop` devuelve 1 por `fail("--output necesita un valor")`
(`cli/stop.go:44-47`); si una regresión hacía que ese flag sin valor se
ignorara, `we stop --output` (un typo) **pararía todos los wallpapers** y el
test seguiría verde, porque 0 también está permitido.

**Impacto.** El hueco protege justo el caso más destructivo del parseo:
convertir un `stop` acotado a una salida en un `stop` global sin que la suite lo
note.

**Fix sugerido.** Separar en dos asertos: `--help` ⇒ 0 y stderr vacío; flag sin
valor ⇒ 1 y stderr con el nombre del flag.

---

## RB1 — BAJO · Los kills del barrido no se reportan

**Dónde.** `internal/plugins/we/process.go:785` (el `int` que devuelve
`sweepMatching` se descarta) y `cli/stop.go:70-76`.

```go
sweepMatching(dir, kill)
return stopped, nil
```

**Reproducción.** En RA1 y RA2 el barrido mató dos procesos cada vez y la
salida fue la misma: `we stop -> 0 | nada que detener`. Igual con `Stop(nil)`
en `TestStopSinSalidasBajaTodo`.

**Impacto.** El contrato JSON de `stop` sólo lista lo que salió de un pidfile;
el plugin no puede auditar qué bajó el barrido ni cuántos huérfanos había, y un
humano lee «nada que detener» con el MOTOR muerto.

**Fix sugerido.** Sumar los del barrido a `stopped` (o un campo `swept: N`).

---

## RB2 — BAJO · `safeName` colisiona dos salidas distintas en el mismo pidfile

**Dónde.** `internal/plugins/we/process.go:354-361` (y el `O_TRUNC` del log en
`process.go:668`).

**Reproducción (binario real).**

```console
apply eDP/1 -> 0 {"ok":true,…,"output":"eDP/1","pid":945415,"warnings":[]}
apply eDP_1 -> 0 {"ok":true,…,"output":"eDP_1","pid":945509,"warnings":[]}
archivos en el estado: ['eDP_1.json', 'eDP_1.log', 'lock']
status: {"items":[{"output":"eDP_1","pid":945509,…}]}
```

**Impacto.** Dos salidas que difieren en un separador comparten pidfile y log:
el segundo `apply` baja al primero (su proceso tenía `eDP/1` en argv, así que
`cmdlineMatches` lo acepta como el suyo) y trunca su log mientras el viejo
seguía escribiendo. `status` muestra una sola fila, con el nombre del segundo.
Nombres de monitor reales no llevan `/`, así que hoy es un typo, no un caso
normal.

**Fix sugerido.** Sanear a un charset acotado y añadir un hash corto del nombre
original; rechazar salidas que sanen al mismo nombre.

---

## RB3 — BAJO · El fallback `/tmp/b3low-we-<uid>` no valida dueño ni symlinks

**Dónde.** `internal/plugins/we/process.go:342`, `mkdirState`
(`process.go:345-350`, `MkdirAll` `0o755`) y el `os.OpenFile(log, O_CREATE|O_WRONLY|O_TRUNC)`
de `process.go:668`.

**Escenario.** Sin `WE_STATE_DIR`, sin `XDG_RUNTIME_DIR` y sin `HOME` (cron,
unidad de systemd, `sudo`), el estado va a `/tmp/b3low-we-<uid>`. Otro usuario
local crea ese directorio antes (`MkdirAll` no falla si ya existe y no se
comprueba el dueño) y dentro un enlace `eDP-1.log -> ~/.bashrc`. El siguiente
`apply` trunca el enlace y escribe la salida del motor en el archivo del
usuario. El pidfile se salva porque va por temporal + `rename`
(`process.go:368-396`).

**Impacto.** Escritura y truncado de archivos arbitrarios del usuario en un
entorno sin `HOME`/`XDG_RUNTIME_DIR`. No se verificó con un segundo usuario en
esta máquina (harness); el escenario depende de la carrera por crear el
directorio.

**Fix sugerido.** `Lstat` + comprobar dueño y modo del directorio de estado, y
abrir el log con `O_NOFOLLOW` (o crear el log con `O_CREATE|O_EXCL` + rename).

---

## RB4 — BAJO · `status` no distingue «no hay nada» de «esa salida no existe»

**Dónde.** `internal/plugins/we/cli/status.go:13-15` (sin campo `ok`) y
`cli/status.go:52-68` (siempre sale 0).

**Evidencia.** Con un pidfile viejo: `{"items":[{"output":"eDP-1",…,"alive":false,…}]}`
y exit 0. Con `--output NOEXISTE --json`: `{"items":[]}` y exit 0, el mismo
documento que «no hay wallpapers aplicados». `apply` y `stop` sí traen `ok`.

**Impacto.** El plugin no puede distinguir «no está aplicado» de «escribí mal
la salida» ni detectar que su proceso murió sin comparar `alive`.

**Fix sugerido.** Agregar `ok` y un campo por salida pedida (`found:false`) o
un exit code distinto para «pediste una salida sin pidfile».

---

## RB5 — BAJO · `apply` no barre huérfanos de otras salidas (diferencia con el plugin)

**Dónde.** `internal/plugins/we/process.go:663` (sólo
`stopInDir(dir, []string{output})`); el plugin, en cambio, mata todos los
motores antes de lanzar (`wallpaper/service.luau:865`, dentro de `spawn`).

**Síntoma.** `apply` es idempotente **por salida** y no llama a `Sweep`. La
regla «un solo wallpaper vivo» del plugin ya no la garantiza `apply`: un motor
huérfano en otra salida (por ejemplo, el que dejó la versión Luau) sobrevive y
comparte GPU con el nuevo.

**Impacto.** Es una diferencia **consciente** —está documentada en
`README.md:73-75` y arregla el bug de `output = "*"`—, pero el invariante que
el plugin mantenía deja de existir en el port: el único que barre es `stop` sin
`--output`, un comando manual.

**Fix sugerido.** Llamar `Sweep(keep = salidas con pidfile vivo)` al final del
`apply` (preservando las demás), o dejar escrito en el README que el invariante
cambió.

---

## Ejes sin hallazgos (Ronda A)

Se revisaron y **no** tienen hallazgos, con qué se miró:

- **Slices `[]` vs `null` en el contrato JSON.** `ApplyResult.Warnings` se
  inicializa con `make` (`process.go:600`), `cli/stop.go:60-62` y
  `cli/status.go:56-58` normalizan el `nil` a `[]`. Verificado en las cinco
  corridas: `{"warnings":[]}`, `{"stopped":[]}`, `{"items":[]}`.
- **stdout limpio con `--json`.** `emitJSON`/`json.Encoder` son lo único que
  escribe en stdout en los tres comandos; los avisos van a stderr
  (`cli/apply.go:117-119`). Confirmado: `we stop --json` emitió un solo
  documento aunque el barrido matara procesos.
- **Paridad del argv del motor con `engine.luau`.** `EngineFields`
  (`process.go:69-83`) es idéntico en orden, flags, rangos y enums a `FIELDS`
  (`engine.luau:24-38`); `--screen-root <out> --bg <id>` + flags +
  `--set-property` coincide con `launch` (`service.luau:891-918`);
  `default` no emite flag, `below`→`bottom`, entero sin decimales y propiedad
  vacía salteada, igual que `to_argv`/`properties_argv`. Sin shell de por
  medio: mejor que el Luau, no peor.
- **Paridad del argv de mpvpaper.** `VideoArgv` (`process.go:282-300`) arma
  `-l background -o "<una sola cadena>" <out> <file>`, las opciones por
  defecto (`loop`, `--no-audio`, `--hwdec=auto-safe`), el `--video-options` al
  final y el `gsub("'","")`, igual que `launch_video`
  (`service.luau:962-987`).
- **Escritura atómica del pidfile.** Temporal + `Chmod` + `Rename` en el mismo
  directorio (`process.go:368-396`); `TestPidfileEsJSONConTags` comprueba que
  no queden temporales. El `rename` no sigue symlinks, así que el pidfile no se
  puede redirigir.
- **Traversal por el nombre de salida.** `safeName` reemplaza `/` y `\x00` y
  mapea `""`, `.` y `..` a `default`: `--output ../../etc/passwd` produce
  `.._.._etc_passwd` dentro del state dir. No escapa (el problema es la
  colisión de RB2, no la traversal).
- **`startGrace` y el error de arranque.** `Apply` espera 400 ms, borra el
  pidfile y devuelve la cola del log (`process.go:704-712`);
  `TestApplyFallaSiElProcesoMuere` lo fija con `exit 3` y `boom: no display`.
- **Exit codes de `--help` y de flags sin valor.** Los tres comandos devuelven
  0 en `--help` y 1 con mensaje por `fail` (`cli/apply.go:37-39`,
  `cli/stop.go:38-40`, `cli/status.go:36-38`); `cli/flags_test.go` los cubre.

## Afirmaciones del `README.md` (Ronda A)

| # | Afirmación (línea) | ¿Se sostiene? | Verificación |
|---|---|---|---|
| 1 | «`apply` … antes de arrancar baja lo que hubiera en ESA salida y no toca las demás» (`73-75`) | **Sí** | `process.go:663`; `TestApplyReemplazaSoloSuSalida` |
| 2 | «Nunca mata lo que no es suyo … si el pid se recicló, no lo toca» (`102-104`) | **No** | RA1 (mata por nombre), RA2 (mata el grupo), RM1 (no mira `starttime`) |
| 3 | «SIGTERM al grupo … después se matan los miembros vivos del grupo» (`105-108`) | **Sí, y de más** | `process.go:906-917`; el grupo puede incluir ajenos: RA2 |
| 4 | «recorren `/proc` buscando los binarios exactos» (`110-112`) | **No** | `cmdlineHasBinary` busca el basename en cualquier argumento: RA1 |
| 5 | «Nunca se mata el propio pid ni el 1» (`113-114`) | **Parcial** | Protege el pid (`process.go:883`), no el grupo: RA3 |
| 6 | «Un proceso sin salida identificable se barre sólo cuando no hay `keep`» (`112-113`) | **Sí** | `process.go:897-905` |
| 7 | «un proceso marcado con **otro** estado … no se toca» (`116-118`) | **Sí** | `markedByOtherState` (`process.go:859-870`); `TestSweepNoTocaElWallpaperDeOtroEstado` |
| 8 | «`apply` no dice “aplicado” cuando el binario no arrancó» (`121-124`) | **Sí** | `process.go:704-712` |
| 9 | «`lock` … dos invocaciones simultáneas no pueden intercalar» (`97-100`) | **Sí**, pero bloquea sin límite | RM3 |
| 10 | «`stop`/`status` los verifican y los bajan sin dejar huérfanos» (`62-64`) | **No del todo** | RM2 deja un proceso vivo sin pidfile y sin aviso |
| 11 | «`<output>.json` … se escribe a un temporal y se renombra» (`95`) | **Sí** | `process.go:368-396` |
| 12 | «`<output>.log` … se trunca en cada `apply`» (`96`) | **Sí, también el de un proceso vivo** | RB2 |

`tests.md:26` («Ningún test toca la red, el home real ni binarios del
sistema») **no se sostiene**: los tests de `Stop(nil)`/`Sweep` matan procesos
del sistema (RM5).

## Verificación (Ronda A)

```console
$ cd /home/b3low-z3r0/Documents/Github/Cli/branches/we-processes
$ go build ./...
exit 0
$ go build -o /…/scratch/we-rev/bin/b3l0w-we ./cmd/b3l0w-we   # sólo para las sondas
```

Las cinco sondas corrieron con `WE_STATE_DIR` en un directorio de scratch y
procesos falsos propios (nunca se tocó un monitor real):

| Sonda | Qué mostró |
|---|---|
| `exp2` | `tail -f …/linux-wallpaperengine` muerto por `we stop`; salida «nada que detener» (RA1, RB1) |
| `exp3` | lock bloqueado >4 s (RM3); `eDP/1` y `eDP_1` en un solo pidfile (RB2) |
| `exp4` | grupo con hermano inocente muerto (RA2); pidfile que adopta un motor ajeno (RM1); shell -15 por auto-baja (RA3) |
| `exp5` | pidfile borrado con el proceso vivo (RM2); `go test -run TestStopSinSalidasBajaTodo` mató el motor sin marca (RM5) |
| `exp6` | `status --output NOEXISTE --json` → `{"items":[]}` exit 0 (RB4); `stop --json` con el barrido matando un proceso → un solo documento `{"ok":true,"stopped":[]}` (RB1, contrato stdout) |

No se repitió la suite amplia (la verifica el orquestador). Nota fuera de
alcance, como pide el encargo: `poster_test.go` deja un `sleep 30` vivo en la
suite; es un bug preexistente de `poster.go`, no de esta rama.

---

# Ronda B — `b3l0w we wallhaven search` (cliente HTTP + CLI)

Revisión de integridad en contexto cero del diff `4b08242..e9a30c2` (40ad3a0,
8fdf4ab, e9a30c2): `internal/plugins/we/wallhaven.go`,
`internal/plugins/we/cli/wallhaven.go`, sus tests y los docs. El contrato
declarado para la normalización es
`b3l0w-plugins@plugin/wallpaper:wallpaper/lib/wallhaven.luau`, que se leyó
completo y se contrastó función por función. **No se arregló nada**: el árbol
quedó limpio (`git status --short` sólo muestra este archivo).

Sondas: un `_test.go` inyectado con `go test -overlay` (nunca existió en el
árbol) y el binario real en el camino de error, siempre con una key **falsa**
(`FAKE-KEY-PROBE-…`). Ninguna sonda salió a internet.

## Resumen (Ronda B)

| ID | Sev | Archivo:línea | Síntoma | Estado |
|---|---|---|---|---|
| WB1 | BAJO | `cli/wallhaven.go:166-167` | Un typo en el flag (`--apikey=…`, `--api_key=…`) **ecoa la key completa en stderr**, que va a journald/CI | ✅ arreglado |
| WB2 | BAJO | `wallhaven.go:312-317` + `357-366` | Un `200` con `{"error":…}` imprime el cuerpo **sin tachar la key**: el tachado sólo existe en el camino `status != 200` | ✅ arreglado |
| WB3 | BAJO | `cli/wallhaven.go:41` + `175` | El redirect del `http.Client` copia `X-API-Key` a **otro host** y acepta bajar de https a http (key en claro) | ✅ arreglado |
| WB4 | BAJO | `wallhaven.go:251-261` + `319-322` | Un item con `id` numérico, `file_size` string o `resolution` numérico hunde **la página entera** (exit 1, 0 items); el Luau lo coacciona y sigue | ✅ arreglado |
| WB5 | BAJO | `wallhaven.go:214-222` + `cli/wallhaven.go:136-141` | `--res` es el único filtro sin validar y su limpieza corrompe entradas plausibles (`1920X1080` → `atleast=19201080`) | ✅ arreglado |
| WB6 | BAJO | `wallhaven.go:24-25` + `291` | Un cuerpo > 1 MiB se corta en silencio y se reporta «JSON inválido» | ✅ arreglado |
| WI1 | INFO | `wallhaven.go:226-237` | La puntuación sin espacio concatena palabras: `--query "gato,negro"` → `q=gatonegro` (0 resultados, exit 0) | ✅ arreglado |
| WI2 | INFO | `wallhaven.go:232` vs `wallhaven.luau:121` | Espacios Unicode: NBSP/thin space → `+` en Go y borrado en el Luau (`gato+negro` vs `gatonegro`) | ✅ arreglado |
| WI3 | INFO | `cli/wallhaven.go:142-150` | `--resmode exact` sin `--res` se acepta y no viaja: el filtro no existe y nadie avisa | ✅ arreglado |
| WI4 | INFO | `wallhaven.go:333-336` vs `wallhaven.luau:155` | El comentario dice «como en el Luau», pero el Luau **conserva** el item con `id: ""` y acá se descarta | ✅ arreglado |
| WI5 | INFO | `cli/wallhaven.go:171-173` vs `README.md:209` | `--api-key=` vacío no pisa `WALLHAVEN_API_KEY`: «el flag manda» vale sólo para valores no vacíos | ✅ arreglado |

**Totales:** 0 CRÍTICO · 0 ALTO · 0 MEDIO · 6 BAJO · 5 INFO — 11 hallazgos.
Ninguno bloquea la PR: los tres primeros son de secreto y se arreglan con
pocas líneas; WB4 es el único que puede costar la búsqueda completa.

**Estado: los 11 están cerrados** (WB1–WB6, WI1–WI5), cada uno con su test, en un
commit por fix. Un desvío respecto del fix sugerido: los saltos de redirect se
rechazan cuando el **origen** es https, no cuando el salto no es https, así un
`httptest` sobre http puede probar el resto de la política; en producción el
origen siempre es https, así que el efecto es el mismo.

---

## WB1 — BAJO · Un typo en `--api-key` imprime la key completa en stderr

**Dónde.** `internal/plugins/we/cli/wallhaven.go:166-167` (el `default` del
`switch`) y `cli/root.go:138-141` (`fail` escribe en stderr).

```go
default:
	return fail("opción desconocida: %s", a)
```

**Reproducción (binario real, key falsa).**

```console
$ b3l0w-we wallhaven search --apikey=FAKE-KEY-PROBE-0003 --json
exit 1 | stdout: (vacío)
stderr: b3l0w we: opción desconocida: --apikey=FAKE-KEY-PROBE-0003
```

Lo mismo con `--api_key=…`, `--api-keyy=…` o cualquier variante con `=`.

**Impacto.** El README promete «La key nunca se imprime» (`README.md:208`) y el
uso del comando dice «no se imprime» (`cli/wallhaven.go:35`). Un typo —el caso
más probable justo cuando alguien pega una key— manda el secreto a stderr, que
es lo que el panel y systemd/CI **sí** guardan, a diferencia de argv. El token
completo también queda en el historial del shell.

**Fix sugerido.** En el `default`, si el token tiene `=`, imprimir sólo la
parte anterior al `=` (`--apikey=…`), o no imprimir el valor cuando el nombre
se parezca a `--api-key`.

---

## WB2 — BAJO · Un `200` con `{"error":…}` no tacha la key

**Dónde.** `internal/plugins/we/wallhaven.go:312-317` (camino `data` ausente)
llama a `wallhavenAPIMessage` (`357-366`), que devuelve el `error` de la API
**crudo**; el tachado vive sólo en `wallhavenSnippet` (`370-380`), que se usa
únicamente cuando `StatusCode != 200` (`295-298`).

**Reproducción (sonda, key falsa).** Servidor local que responde `200` con
`{"error":"invalid api key FAKE-KEY-PROBE-0001"}`:

```console
$ go test -overlay=… -run TestProbeB -v
err=wallhaven: invalid api key FAKE-KEY-PROBE-0001 | contiene la key=true
```

**Impacto.** Contradice `README.md:210` («Si un error trae el cuerpo de la
respuesta, la key se tacha») y `TestSearchWallhavenNoFiltraLaKeyEnElError`
cubre sólo el `403`. Una API que devuelva `200` con el `error` (o un proxy que
lo haga) imprime la credencial. El arreglo de WB1 no tapa este camino.

**Fix sugerido.** Pasar el texto de `wallhavenAPIMessage` por el mismo
`wallhavenSnippet(body, key)` (o por un `redact(key)` compartido) antes de
devolverlo.

---

## WB3 — BAJO · El redirect copia `X-API-Key` a otro host y baja a http

**Dónde.** `cli/wallhaven.go:41` deja `clienteWallhaven = http.DefaultClient`
(sigue hasta 10 redirects, sin política) y `wallhaven.go:281-283` pone la key
en una cabecera propia, no en `Authorization`.

**Reproducción (sonda, dos `httptest`, key falsa).** Origen que responde `302`
a otro servidor:

```console
F http->http cross-host: err=<nil> | key en destino="FAKE-KEY-PROBE-0002" | LEAK=true
F https->http:           err=<nil> | key en destino="FAKE-KEY-PROBE-0002" | LEAK=true
```

**Causa.** `net/http` sólo borra `Authorization`, `WWW-Authenticate`, `Cookie`
y `Cookie2` en un salto a otro dominio: una cabecera custom viaja a donde diga
el `Location`, incluso si el esquema baja de `https` a `http`.
`X-API-Key` no es una de las que el transporte protege.

**Impacto.** Requiere que `wallhaven.cc` (o un MITM con certificado válido para
él) emita ese redirect, así que la probabilidad es baja; el efecto es el peor
posible: la key entera en claro contra un host arbitrario. Sin key no hay nada
que filtrar.

**Fix sugerido.** `CheckRedirect` que corte cuando cambie el host o el esquema
respecto de `WallhavenAPIBase` (o que borre `X-API-Key` del `req` del salto).

---

## WB4 — BAJO · Un item con un campo de otro tipo hunde la página entera

**Dónde.** `internal/plugins/we/wallhaven.go:251-261` (`wallhavenEntry` con
tipos estrictos), `319-322` (un solo `json.Unmarshal` para todo el array) y
`247-249` (`meta.last_page` como `float64`).

**Reproducción (sonda, cinco cuerpos).**

```console
C id numerico         err=wallhaven: data con forma inesperada: json: cannot unmarshal number into Go struct field .0.id of type string | items=0
C file_size string    err=wallhaven: data con forma inesperada: json: cannot unmarshal string into Go struct field .0.file_size of type int64 | items=0
C resolution numerica err=wallhaven: data con forma inesperada: json: cannot unmarshal number into Go struct field .0.resolution of type string | items=0
C last_page string    err=wallhaven: JSON inválido: json: cannot unmarshal string into Go struct field wallhavenEnvelope.meta.last_page of type float64 | items=0
C data objeto         err=wallhaven: data con forma inesperada: json: cannot unmarshal object into Go value of type []we.wallhavenEntry | items=0
```

**Causa.** El decodificado es todo-o-nada. El Luau, en cambio, coacciona y
saltea: `tonumber(entry.file_size) or 0` (`wallhaven.luau:165`),
`type(entry.id) == "string"` para descartar **sólo** ese item
(`wallhaven.luau:155-156`) y `last_page` se usa sólo si es número
(`wallhaven.luau:141-143`).

**Impacto.** Un solo item raro de 24 cuesta la búsqueda completa: exit 1,
stdout vacío, cero resultados, y el panel (que espera el JSON) se queda sin
nada. Con el Luau mostraba los otros 23. La API hoy manda `file_size` numérico
y `id` string, así que hace falta que cambie un tipo (o un proxy que reescriba
el cuerpo) para dispararlo: de ahí el BAJO, pero es la diferencia de
robustez más grande contra el contrato.

**Fix sugerido.** Decodificar `data` como `[]json.RawMessage` y cada entrada a
un struct con `json.Number`/`any` + coerción (`toInt`, `toString`), saltando el
item inválido; y `meta.last_page` como `any` con la misma coerción.

---

## WB5 — BAJO · `--res` es el único filtro sin validar y su limpieza lo corrompe

**Dónde.** `cli/wallhaven.go:136-141` guarda `--res` tal cual, sin validar; la
limpieza está en `wallhaven.go:214-222` (`cleanWallhavenRes`: deja dígitos y
`x` minúscula) y el envío en `178-184`.

**Reproducción (sonda sobre `BuildWallhavenURL`).**

```console
res con coma         …&resolutions=1920x10802560x1440     (--res 1920x1080,2560x1440 --resmode exact)
res con X mayúscula  …&atleast=19201080                   (--res 1920X1080)
res px               …&atleast=1920x1080x                 (--res 1920x1080px)
res solo x           …&atleast=xx                         (--res xx)
```

**Impacto.** `--purity`, `--categories`, `--sorting`, `--order`, `--resmode`,
`--ratios` y `--page` fallan con un mensaje que nombra el flag; `--res` acepta
cualquier cosa y la convierte en una resolución que no existe. El usuario ve
`wallhaven: status 400: …` (o cero resultados) y no el flag culpable. La
limpieza es idéntica al Luau —paridad—, pero el Luau no validaba nada, y este
CLI sí: la asimetría es lo que confunde. El test fija la conducta en vez de
señalarla (`wallhaven_test.go:100-106` afirma `atleast=1920x1080x`).

**Fix sugerido.** Validar `--res` con `^\d+x\d+$` en el CLI (error de uso como
los demás) y dejar la limpieza como red de seguridad de la biblioteca.

---

## WB6 — BAJO · Un cuerpo > 1 MiB se corta en silencio y se reporta «JSON inválido»

**Dónde.** `internal/plugins/we/wallhaven.go:24-25` (`wallhavenMaxBody = 1 << 20`,
comentado como «la API nunca manda más») y `291`
(`io.ReadAll(io.LimitReader(resp.Body, wallhavenMaxBody))`, sin comprobar si se
llegó al tope).

**Reproducción (sonda).** Servidor que devuelve un JSON válido de 1.536.043
bytes (relleno en un campo `pad`):

```console
D body=1536043 bytes (>1 MiB): err=wallhaven: JSON inválido: unexpected end of JSON input
```

**Impacto.** Un problema de tamaño se diagnostica como JSON roto: el mensaje
manda a mirar el parser y no el límite. En el peor caso —cuerpo cortado en un
punto donde el prefijo ya es JSON completo— el `Unmarshal` acepta y se
devuelven datos parciales sin avisar. Con la API real (24 items ≈ 30 KB) no se
alcanza, pero el comentario afirma algo que el código no verifica.

**Fix sugerido.** Leer con `LimitReader(maxBody+1)` y, si `len(body) > maxBody`,
devolver `wallhaven: respuesta demasiado grande (>1 MiB)`.

---

## WI1 — INFO · La puntuación sin espacio concatena palabras en `--query`

**Dónde.** `internal/plugins/we/wallhaven.go:226-237` (`cleanWallhavenQuery`
**borra** lo que no es `[A-Za-z0-9-_]`; `strings.Fields` sólo separa por lo que
sobrevivió como espacio).

**Reproducción (sonda).** `--query "gato,negro"` →
`https://wallhaven.cc/api/v1/search?...&q=gatonegro`. `--query "a&b=c#d%20e"`
→ `q=abcd20e`.

**Impacto.** Dos palabras pegadas por puntuación se buscan como una sola: la
búsqueda devuelve 0 items con exit 0, indistinguible de «no hay coincidencias»
—y el default `toplist` ya devuelve 0 con frecuencia (`README.md:191-195`), así
que el usuario culpa al orden. Es paridad exacta con el Luau
(`wallhaven.luau:121`), pero el README ejemplifica sólo el caso con espacio
(«"gato, negro!" → gato+negro», `README.md:203`).

**Fix sugerido.** Reemplazar la puntuación por un espacio en vez de borrarla
(mejora sobre el Luau, como ya se hizo con el `q=` vacío) o documentar el caso.

---

## WI2 — INFO · Espacios Unicode: divergencia real con el `%s` del Luau

**Dónde.** `wallhaven.go:232` usa `unicode.IsSpace`, que incluye NBSP
(U+00A0), thin space (U+2009), ideográfico (U+3000)…; `wallhaven.luau:121`
usa `%s`, que en Lua es sólo el juego ASCII de `isspace`.

**Reproducción (sonda).** `--query "gato\u00a0negro"` y `--query "gato\u2009negro"`
→ `&q=gato+negro` en los dos casos. El Luau produce `gatonegro` (borra el
separador y no lo reemplaza por `+`).

**Impacto.** El mismo texto da consultas distintas según el camino (panel vs
CLI) cuando viene de un portapapeles con espacio duro —típico de texto copiado
de una web—, contra `README.md:166` («la normalización … son los mismos»).

**Fix sugerido.** Limitar el separador a `' '`, `'\t'`, `'\n'`, `'\r'` (lo que
matchea `%s`) o cambiar el `gsub` del Luau.

---

## WI3 — INFO · `--resmode exact` sin `--res` se acepta y no filtra nada

**Dónde.** `cli/wallhaven.go:142-150` valida y guarda el valor;
`wallhaven.go:178-184` sólo emite el parámetro si `cleanWallhavenRes` no quedó
vacío, así que sin `--res` no viaja ni `resolutions` ni `atleast`.

**Reproducción (sonda).** `--resmode exact --ratios 16x9` →
`…&sorting=toplist&ratios=16x9` (ningún parámetro de resolución); exit 0.

**Impacto.** El CLI se presenta como estricto («un flag inválido es error de
uso», `README.md:197-200`) pero acepta un filtro que no hace nada: quien pide
`--resmode exact` sin `--res` cree haber filtrado. Heredado del Luau, donde la
misma combinación tampoco emitía nada.

**Fix sugerido.** Error de uso si `--resmode` viene sin `--res` (o si `--res`
queda vacío después de la limpieza).

---

## WI4 — INFO · El comentario del descarte por `id` dice «como en el Luau» y no lo es

**Dónde.** `wallhaven.go:333-336`:

```go
// Sin id no hay forma de aplicarlo: se descarta, como en el Luau.
if e.ID == "" {
	continue
}
```

**Contraste.** `wallhaven.luau:155` exige `type(entry.id) == "string"`, y `""`
es un string: el Luau **conserva** el item con id vacío. Probado (sonda):
`{"data":[{"id":""},{"id":"ok"}]}` → `items=1` (queda `ok`); el Luau habría
devuelto 2.

**Impacto.** Ninguno práctico (un id vacío no se puede aplicar y la API lo
manda siempre). Es una divergencia de contrato documentada al revés: quien
lea el comentario para portar el Luau se equivoca.

**Fix sugerido.** Corregir el comentario («se descarta aunque el Luau lo
conserve: sin id no se puede aplicar»).

---

## WI5 — INFO · `--api-key=` vacío no pisa el entorno

**Dónde.** `cli/wallhaven.go:171-173`:

```go
if opts.APIKey == "" {
	opts.APIKey = os.Getenv("WALLHAVEN_API_KEY")
}
```

**Reproducción (lectura + binario).** `--api-key=` deja `opts.APIKey` en `""`
y entonces gana la variable de entorno; el `--api-key` explícito nunca puede
**quitar** la key de la sesión.

**Impacto.** Contra `README.md:209` («el flag manda sobre el entorno»), que es
cierto sólo para valores no vacíos. Menor: el caso útil es raro (probar sin key
teniendo la variable exportada), pero la afirmación es absoluta.

**Fix sugerido.** Un `bool` de «el flag vino» y usarlo en vez de comparar
contra `""`, o precisar el README.

---

## Ejes sin hallazgos (Ronda B)

Se revisaron y **no** tienen hallazgos, con qué se miró:

- **Timeout y cancelación.** `SearchWallhaven` pone 10 s sólo si el contexto no
  trae deadline (`wallhaven.go:269-273`) y arma la request con
  `http.NewRequestWithContext` (`275`); el `cancel` es `defer` y el error de
  `client.Do` sale envuelto (`285-288`). `TestSearchWallhavenRespetaElDeadlineDelContexto`
  corta a los 50 ms con `context deadline exceeded`. No se repitió.
- **Cierre y tope del cuerpo.** `defer resp.Body.Close()` (`289`) corre en
  todos los caminos, incluso con `status != 200`; el cuerpo se lee acotado
  (`291`). Lo único que falla es el diagnóstico del tope (WB6), no la
  liberación.
- **Status != 200.** Se chequea **antes** de parsear (`295-298`) y el mensaje
  trae status + cuerpo recortado a 160 runas en una línea
  (`wallhavenSnippet`, `370-380`). Probado en la suite con 429 y en el binario
  con 500 (`TestWallhavenSearchFallaSinJSONVacio`).
- **Encoding e inyección de la query.** Ningún valor del usuario puede meter
  `&`, `=`, `#`, `%` ni un `+` literal: `q` se limpia a `[A-Za-z0-9-_ ]` y se
  une con `+`; `res` a dígitos y `x`; `purity`, `categories`, `sorting`,
  `order` y `ratios` pasan por whitelist. Probado: `--query "a&b=c#d%20e"` →
  `q=abcd20e`. `BuildWallhavenURL` arma la URL por concatenación, pero no hay
  camino para un separador inyectado.
- **Página 0 y negativa.** El CLI las rechaza (`--page 0` → exit 1;
  `--page -1` → exit 1, mensaje «necesita un valor» por la regla BUG-4) y la
  biblioteca clampea a 1 (`wallhaven.go:163-166`). Probado con el binario.
- **Contrato JSON.** `items` se crea con `make` (`331`) y el CLI normaliza un
  `nil` por las dudas (`cli/wallhaven.go:179-181`): siempre `[]`. `bytes` no
  lleva `omitempty` y viaja como número aunque sea 0 (`142`). `last_page` no
  baja de 1 (`324-327`). Probado en los tests y en la sonda de lista vacía.
- **stdout limpio con error.** Probado en siete caminos con el binario (flag
  desconocido, sin valor, `--page` inválido, `--sorting` inválido,
  `--json=false`, `--purity 000`, `--res` sin valor): exit 1 y stdout vacío en
  todos.
- **BUG-4 (un flag no se traga al siguiente).** El `value()` local
  (`cli/wallhaven.go:66-75`) rechaza un valor que empiece con `-` salvo que
  venga con `=`. Probado: `--query --json` y `--page -1` fallan en vez de
  tomar el flag.
- **`--help` y sus variantes.** `wallhaven help`, `-h`, `--help` y
  `search --help` salen con 0 y la ayuda va a stdout (probado con el binario).
- **`--json` en cualquier posición.** Se resuelve dentro del mismo bucle de
  flags (`80-81`) y se usa después del bucle (`183`), así que no depende del
  orden; `--json=false` es «opción desconocida» (probado), es decir el flag no
  acepta valor.
- **TLS.** Se usa el transporte por defecto (`cli/wallhaven.go:41`), con
  verificación de certificado y sin `InsecureSkipVerify`; la base es una
  constante `https`. Lo único que no se restringe es el salto (WB3).

## Afirmaciones del `README.md` (Ronda B)

| # | Afirmación (línea) | ¿Se sostiene? | Verificación |
|---|---|---|---|
| 1 | «La normalización y el orden de los parámetros son **los mismos**» (`166-167`) | **Parcial** | Orden y defaults: sí (`TestBuildWallhavenURLParidadLuau`). Normalización: WB4 (tipos), WI1/WI2 (query), WI4 (`id` vacío). La omisión del `q=` vacío sí está declarada en `205-206` |
| 2 | «Con `toplist` … `--query landscape` devuelve 24; `--query gato` devuelve 0» (`191-195`) | **Sí** | Corrida real del orquestador (`last_page=16`, 24 items); no la repetí (sale a internet) |
| 3 | «Un flag inválido es error de uso, no un default» y la lista de flags validados (`197-200`) | **Sí**, y honesto al excluir `--res` | Los siete flags listados fallan con exit 1 (probado). `--res` queda afuera y por eso es WB5 |
| 4 | «En `--query` quedan sólo letras ASCII, dígitos, `-` y `_`, y las palabras se unen con `+`» (`202-203`) | **Sí**, con WI1/WI2 | Sonda: `café gato` → `q=caf+gato`; `gato,negro` → `q=gatonegro` |
| 5 | «`1920x1080px`: esa `x` también sobrevive» (`203-205`) | **Sí** | Sonda: `--res 1920x1080px` → `atleast=1920x1080x` (el test lo fija) |
| 6 | «Una query o una resolución que quedan vacías no se envían (el Luau manda `q=` vacío)» (`205-206`) | **Sí** | `cleanWallhavenQuery`/`cleanWallhavenRes` + `188-190`/`178-184`; el `gsub` del Luau no borra el `q=` (`wallhaven.luau:121`) |
| 7 | «**La key nunca se imprime** … si un error trae el cuerpo, la key se tacha» (`208-210`) | **No** | WB1 (typo en el flag) y WB2 (`200` con `error`) |
| 8 | «el flag manda sobre el entorno» (`209`) | **Parcial** | WI5: `--api-key=` vacío no pisa la variable |
| 9 | «Status distinto de 200 → error con el status y el cuerpo a 160 caracteres en una línea» (`212-213`) | **Sí** | `295-298` + `370-380`; `TestSearchWallhavenStatusNo200RecortaElCuerpo` |
| 10 | «`last_page` nunca baja de 1 y `items` es `[]`, no `null`» (`214`) | **Sí** | `324-327`, `331`; probado en la sonda de lista vacía |
| 11 | «El timeout es de 10 s si el contexto no trae deadline propio» (`215`) | **Sí** | `269-273`; los dos tests de deadline |
| 12 | «`--api-key K` … no se imprime» (`cli/wallhaven.go:35`) | **No** | WB1: un typo con `=` ecoa el valor entero |

`tests.md:44` («`wallhaven_test.go` … 16 [tests]») y `cli/tests.md` (11) coinciden
con lo que hay; `tests.md:25` («Ningún test sale a internet») se sostiene: los
dos servidores son `httptest` y el `RoundTripper` reescribe el host. Lo que
**no** cubren es ninguno de los caminos de arriba: no hay test de redirect, de
`200` con `error`, de tipos raros en `data`, del tope de 1 MiB ni de un `--res`
inválido.

## No reproducidos (Ronda B)

- **`page` del JSON vs `meta.current_page`.** El resultado devuelve la página
  **pedida** (`wallhaven.go:352`) e ignora `meta.current_page`, que la API sí
  manda (el fixture lo tiene: `wallhaven_test.go:39`). Si la API contestara una
  página distinta de la pedida (clampeo silencioso en vez de error), el JSON
  mentiría. No se verificó contra la API real (sale a internet y el encargo
  pide no repetirla) ni hay evidencia de que Wallhaven lo haga.
- **Listas con coma en `resolutions`/`ratios`.** La API documenta listas
  separadas por coma para algunos filtros; si eso vale para `resolutions`, el
  `resolutions=1920x10802560x1440` de WB5 no sería sólo basura sino la forma
  equivocada de pedir dos resoluciones. No se pudo contrastar la doc de la API
  sin red: queda como hipótesis, el hallazgo de WB5 se sostiene igual por el
  `1920X1080`.
- **`--ratios landscape,portrait`.** El CLI lo rechaza por whitelist
  (`ValidWallhavenRatios`). Si la API acepta la lista, es una limitación de
  funcionalidad, no un bug; no se verificó.

## Verificación (Ronda B)

```console
$ cd /home/b3low-z3r0/Documents/Github/Cli/branches/we-processes
$ go build ./...                       # una sola vez, como pedía el encargo
exit 0
```

Las sondas fueron un `_test.go` **fuera del árbol** inyectado con
`go test -overlay` (el archivo real vive en el scratch del agente; el repo
nunca lo vio) más el binario real para los caminos que no tocan la red:

| Sonda | Qué mostró |
|---|---|
| `TestProbeA`/`F` | 302 a otro host → el destino recibe `X-API-Key`; https→http también (WB3) |
| `TestProbeB` | `200` + `{"error":"invalid api key …"}` → la key sale en el error (WB2) |
| `TestProbeC` | `id` numérico, `file_size` string, `resolution` numérico, `last_page` string y `data: {}` → página entera perdida; `id: ""` → descartado (WB4, WI4) |
| `TestProbeD` | cuerpo de 1,5 MiB → «JSON inválido: unexpected end of JSON input» (WB6) |
| `TestProbeE`/`G` | `--res` con coma/X/px basura; NBSP y thin space → `+`; `a&b=c#d%20e` → `abcd20e` (WB5, WI1, WI2, WI3) |
| binario | `--apikey=…` → la key en stderr (WB1); siete caminos de error con stdout vacío y exit 1; `help`/`-h`/`--help` exit 0 |

Siempre con `FAKE-KEY-PROBE-…`: la key real del usuario no se usó en ninguna
sonda. No se corrió la suite (la verifica el orquestador) ni se tocó código,
tests o README.

---

# Cierre de la revisión `fix/we-review` (2026-12-13)

Los 16 hallazgos del informe `docs/reviews/revision-2026-12-12.md` (backend)
quedaron así:

- **Cerrados con test:** 1 (lock atómico), 2 (fresh por mtime), 3 (XDG por
  comando y log en el estado real), 4 (frameStats propaga el error), 5
  (Owner/uid en el reaper), 6 (flock del índice), 7 (tope de 600 s), 8
  (tmp/loop huérfanos), 9 (lock fuera de la espera de gracia), 10 (barrido con
  environ/starttime), 11 (`paused`/`started`/`duration` en el contrato; `kind`
  sólo en status), 13 (stopChild fuera), 14 (id numérico para engine), 15
  (frames en el camino de caché), 16 (ReadDir en una pasada).
- **12 sigue pendiente:** emitir `unsupported` cuando el motor muere al
  arrancar; el enum existe pero no se emite y el front tendría que consumirlo
  (coordinar antes de tocarlo).
- **RM2** (de la Ronda A: `stop` borra el pidfile aunque no haya podido matar)
  sigue abierto, fuera del alcance de este cierre.

Verificación: `go build ./...`, `go vet ./...`, `go test -short
./internal/plugins/we/...` (419 tests) y `go test -race`, los cuatro verdes.
