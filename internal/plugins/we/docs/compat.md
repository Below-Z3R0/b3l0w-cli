# Compatibilidad de escenas (`we compat`)

Una escena de Wallpaper Engine que el motor no renderiza bien (shaders o scripts que no
compilan) o que satura la iGPU se puede seguir usando como wallpaper: se convierte **una
vez** a un MP4 loop en una carpeta de compatibilidad y se reproduce con `mpvpaper`. Este
módulo cubre el backend completo: detecta, convierte, cachea, reproduce el MP4 y bajan
`apply`/`stop`; la tarjeta y el borde warn quedan en el plugin de Noctalia.

El pipeline renderiza en una sesión **Wayland headless** (`umbriel` con
`WLR_BACKENDS=headless` en un runtime temporal, o una sesión headless existente con
`HEADLESS-*`) y captura el output con `grim` en bucle (o `wf-recorder` si está). Xvfb queda
solo como fallback: el motor no repinta ahí (medido: 2–3 frames únicos en 4 s) y el clip se
congela. No se usa el conversor de terceros `to91o`.

## Estados

| Estado | Cuándo |
|---|---|
| `full` | el motor arrancó y el log no tiene errores conocidos |
| `partial` | el motor arranca, pero el log tiene un error de shader/script: `GLSL`, `compilation error`, `Parsing Failed`, `Failed to setup object`, `ScriptEngine`, `createLayerScript failed`, `SyntaxError`, `mismatched #endif` |
| `unsupported` | reservado para una escena que muere al arrancar (hoy lo detecta `apply` como error) |
| `unknown` | no hay log que mirar o el id no está en el índice: es el default de `list`/`status` |

`ClassifyLog(text)` es una función pura sobre el log del motor: cualquier patrón conocido
devuelve `partial`, un log limpio `full` y un texto vacío `unknown`. La clasificación la
dispara `we apply`: después de que el proceso sobrevive la ventana de arranque, el CLI lee
el log de esa salida y guarda el estado. Un log todavía vacío **no** borra un estado
anterior.

## Índice

`~/.local/state/b3l0w/we/compat.json` es el estado por id. La ruta se resuelve en este
orden:

1. `WE_COMPAT_INDEX` (ruta exacta, la usan los tests);
2. `WE_STATE_DIR/compat/compat.json` (el directorio de estado del módulo: sesiones y tests
   quedan aislados; va en un subdirectorio porque `status`/`stop` leen los `*.json` de la
   raíz como pidfiles);
3. `XDG_STATE_HOME/b3l0w/we/compat.json` o `~/.local/state/b3l0w/we/compat.json`.

```json
{
  "version": 1,
  "entries": {
    "3619810336": {"state": "partial", "video": "/home/u/Videos/wallpaper-compat/3619810336.mp4", "updated": 1796088000}
  }
}
```

La escritura es **atómica** (temporal en el mismo directorio + `rename`). Un JSON corrupto
o ausente se rehace vacío: perder el estado es aceptable, bloquear el CLI no. `SetCompat`
fusiona una fila sin tocar las demás y **no borra el `video`** ya convertido cuando sólo se
reclasifica el estado.

`we list --json` y `we status --json` leen de acá: cada item trae
`compat: {"state": …, "video": …}` (`unknown` cuando el id no está en el índice; el `video`
sólo aparece si el archivo existe). Un `we status` de un video aplicado con `mpvpaper` tiene
el id igual a la ruta y por eso devuelve `unknown`: no es un error.

## Carpeta y sidecar

```
$XDG_VIDEOS/wallpaper-compat/     (o ~/Videos/wallpaper-compat)
├── 3619810336.mp4
└── 3619810336.json
```

`CompatDir()` acepta `WE_COMPAT_DIR`; si no, usa `xdg-user-dir VIDEOS` + `wallpaper-compat`
y cae a `~/Videos/wallpaper-compat`. El nombre es el **id del workshop**: `CompatPath`
rechaza cualquier id que no sea numérico (un `../` no puede salir de la carpeta).

El sidecar guarda la procedencia:

```json
{
  "version": 1,
  "id": "3619810336",
  "title": "Crimson Silence",
  "source": {"file": "scene.pkg", "size": 12345678, "mtime": 1796000000},
  "engine": "sha256:a0ddce58a0dd",
  "duration": 4.0,
  "fps": 30,
  "width": 1920,
  "height": 1080,
  "codec": "h264",
  "method": "wayland-grim",
  "output": "HEADLESS-1",
  "frames": 96,
  "video_frames": 121,
  "frames_unicos": 121,
  "created": "2026-11-30T20:00:00Z"
}
```

`frames` son las capturas del render, `video_frames` los frames del MP4 final y
`frames_unicos` los hashes distintos de esos frames (framemd5). Si `frames_unicos` es menor
que `video_frames`, el clip está repitiendo cuadros.

La fuente es `scene.pkg` (size+mtime), con `project.json` como respaldo. `engine` es la
versión que reporte el binario o, cuando no reporta ninguna (el binario del motor termina
en "At least one background ID"), el `sha256` de los primeros 12 hex del binario: sirve para
saber con qué motor se grabó. `ensure` no
reconvierte si el MP4 existe, no está vacío y el sidecar coincide con la fuente actual.
`--force` ignora esa comparación; el sidecar no detecta cambios del **motor**, así que si
el engine arregla la escena upstream el MP4 viejo se sigue usando hasta `clean` o
`ensure --force`.

## Comandos

```bash
b3l0w we compat status 3619810336 [--json]
b3l0w we compat ensure 3619810336 [--force] [--duration N] [--json]
b3l0w we compat clean --id 3619810336 [--json]
b3l0w we compat clean --orphans [--json]
```

| Comando | Qué hace | Contrato JSON |
|---|---|---|
| `status <id>` | estado, MP4, si está fresco y si hay una conversión viva | `{"id","state","video","exists","fresh","converting","sidecar"}` |
| `ensure <id>` | convierte si hace falta (caché primero) | `{"ok":true,"id","video","state","duration","size_bytes","elapsed_s","skipped"}` |
| `clean --id I` | borra MP4, sidecar y la fila del índice | `{"ok":true,"removed":["…"]}` |
| `clean --orphans` | borra los MP4 cuyo id ya no está en el catálogo (los ids no numéricos nunca se tocan) | `{"ok":true,"removed":["…"]}` |

`--duration` va de 1 a 600 segundos; sin él la duración sale del `preview.gif` de la escena
(`ffprobe`, **redondeada hacia arriba**: 3,84 s → 4) y sin preview son 30 s. Un `--duration`
que empieza con `-` es error de uso, no un número negativo aceptado.

`clean` sin `--id` ni `--orphans` es error: nada se borra solo. Un id ausente devuelve
`removed: []` y sale 0 (idempotente).

## Reproducción: `apply` con MP4

`we apply --id <id> --output <out>` resuelve el modo **antes** de lanzar nada:

1. Si `catalog.ItemForID(id)` devuelve `type = "scene"`, el MP4 es el modo normal: la escena
   se convierte si falta y se reproduce con `mpvpaper` aunque el índice todavía no la marque
   (una escena nueva o `full` también). Si el catálogo falla o el tipo es `video`/`web`, sigue
   con el motor.
2. Busca el MP4 en la carpeta de compatibilidad con el sidecar fresco
   (`CompatVideoFresh`, misma comparación size+mtime contra `scene.pkg`).
3. Si el MP4 falta o quedó viejo, llama a `CompatEnsure`: conversión **sincrónica** con el lock
   por id de `Convert`. El `apply` espera; dos `apply` simultáneos no convierten dos veces.
4. Si la conversión falla, **no se rompe el apply**: lanza el motor, escribe
   `b3l0w we: compat de <id>: <motivo>` como primera línea del log de la salida y devuelve el
   motivo en `notices` (`stderr` en el CLI). Una escena que arranca es mejor que un escritorio
   sin wallpaper.

El proceso del MP4 se lanza con `setsid` y el argv validado de mpvpaper 1.9:

```
mpvpaper -vs -p -a FULL -o "no-audio loop hwdec=auto-safe" <output> <mp4>
```

`hwdec=auto-safe` usa VAAPI: el mismo clip 1080p pasó de **57% a 3% de CPU** (medido en
esta máquina). Sin hwdec, mpv decodifica por software.

`-vs` es verbose + auto-stop (mpv se detiene cuando el wallpaper no se ve), `-p` auto-pausa y
`-a FULL` extiende la pausa a pantalla completa. El pidfile queda con `kind:"mpv"`, el `id` de
la escena y la foto del índice en `compat`; el log es el mismo
`/run/user/<uid>/b3l0w-we/<output>-<hash>.log` del estado.

`--kind mpv` fuerza el modo sin mirar el índice (útil para probar un MP4 recién convertido) y
falla si el MP4 no se puede generar: pedirlo explícitamente no cae al motor.

**Contrato de `stop`/`status`.** `stop` baja por el PID del pidfile con la verificación de
`starttime` + `cmdline` (binario y salida), así que sirve igual para el motor y para mpvpaper;
nunca usa `pkill`/`killall`. `status --json` devuelve el `kind` del pidfile (`engine`/`video`/
`mpv`) y el `compat` del índice, y `list --json` expone el `compat` de cada item. Un `mpv` de
escena muestra `compat.state` real (no `unknown`: eso queda para los `--kind video` cuyo id es
la ruta).

## Procesos y limpieza

- Una sola conversión a la vez: lock global (`compat.lock`); el segundo `ensure`/`apply`
  espera hasta 90 s y si sigue ocupado devuelve `conversión en curso`.
- Cada conversión corre en su propio **grupo** (`setsid`) y se publica en
  `compat-active.json` (pgid + starttime + owner). El `starttime` evita matar un pid reciclado.
- Los hijos se lanzan con `Pdeathsig=SIGKILL` y `runtime.LockOSThread`: si el proceso padre
  muere, el kernel los baja (probado con SIGKILL a mitad de conversión: umbriel y engine
  desaparecen solos).
- Al arrancar una conversión, `ReapCompatOrphans` baja los grupos del pidfile de una
  conversión anterior y borra los temporales `we-compat-frames-*`/`we-compat-rt-*` (los
  frames PPM de 1080p son cientos de MB y el defer no corre si matan al padre).
- Nunca se mata por patrón: solo pgid/pid anotados.

## Pipeline de conversión

`Convert(ctx, item, opts)`:

1. Resuelve la duración (opción o preview) y la carpeta; crea el directorio de videos.
2. Toma el **lock por id** (`<estado>/compat/compat-<id>.lock`, `O_CREATE|O_EXCL` con el pid
   adentro). Un lock con pid muerto es *stale*: se borra y se reintenta una vez. Dos `ensure`
   simultáneos no convierten dos veces; el segundo recibe `conversión en curso`.
3. Revisa la caché **después** del lock: otro proceso pudo convertir mientras esperaba.
4. Busca `ffmpeg`, `linux-wallpaperengine`, `grim` y `wlr-randr`; si falta `ffmpeg` o `grim`,
   error accionable (no se instala nada).
5. Elige la sesión de render: una sesión headless existente (`pickHeadless`, outputs
   `HEADLESS-*`) o crea una privada con `umbriel -c <toml mínimo>` en un `XDG_RUNTIME_DIR`
   temporal con `WLR_BACKENDS=headless`; espera `wayland-0` y el output `HEADLESS-1`. El
   runtime y el compositor se borran al terminar. El output queda en su modo nativo (720p en
   umbriel): a 1080p llvmpipe tarda ~0,5 s por captura.
6. Lanza el motor como cliente Wayland: `WAYLAND_DISPLAY=<display>`,
   `XDG_SESSION_TYPE=wayland`. Argv: `--screen-root <output> --bg <id> --fps 30 --silent
   --disable-mouse --disable-parallax --disable-particles --no-audio-processing --noautomute`.
7. **Espera a que pinte**: sondea un cuadro de 96×54 con `grim` cada 400 ms y sigue cuando la
   luma media supera 10. El plazo es 12 s: una escena oscura legítima no bloquea.
8. Captura: `wf-recorder -o <output> -r 30` si está; si no, `grim -o <output>` en bucle
   durante la duración **+1 s** (el segundo extra alimenta el fundido del loop), midiendo el
   tiempo real y el número de capturas.
9. Ensambla con `ffmpeg -framerate <fps medido> -i frame-%05d.png -c:v libx264 -preset
   veryfast -crf 20 -pix_fmt yuv420p -movflags +faststart -f mp4 <id>.mp4.tmp`. El fps del
   contenedor es el medido, no 30 fijos. El `-f mp4` es obligatorio (`.tmp` no identifica el
   formato).
9b. **Loop**: si el método no es Xvfb, `loopCrossfade` recorta desde 0.8 s (el motor ya está
   asentado) y funde el final con esos 0.8 s previos al arranque, así el último frame queda
   pegado al primero. El clip final dura lo pedido.
10. `ffprobe` del `.tmp`; si no es un video válido, se borra y no se publica nada.
11. `rename` del `.tmp` a `<id>.mp4` (nunca queda un MP4 a medias), sidecar (`method`, `fps`
    y `frames` reales) y fila del índice.
12. `defer` que baja **sólo los PIDs hijos**: compositor, motor y capturador; `SIGTERM` al
    grupo (`setsid`) y `SIGKILL` si no sale. No hay `pkill`/`killall` por patrón.

Si no hay ninguna sesión headless ni `umbriel`, cae a Xvfb con el pipeline anterior y lo
declara en el sidecar (`method: xvfb`); ese render congela el motor y solo sirve de último
recurso. El timeout total es `duración + 90 s`. Los logs del compositor y del motor quedan en
`<estado>/compat-<id>.*.log` para diagnosticar un clip negro.

## Límites conocidos

- El MP4 graba **lo que el engine puede renderizar**: los efectos que no compilan no
  aparecen. La compatibilidad mejora el rendimiento y la continuidad, no la fidelidad.
- El headless de umbriel usa llvmpipe: ~10–43 frames únicos en 4 s (medido). El clip es
  fluido a esa tasa; `mpdecimate` puede reportar menos porque agrupa cambios suaves, pero
  `framemd5` da 122/122 únicos en la escena de prueba. Xvfb queda como fallback y congela el
  motor (2–3 únicos): no usarlo salvo que no haya headless.
- El modo del output headless es el nativo (720p en umbriel); a 1080p la captura baja a ~2 fps.
- `mpvpaper` va con `hwdec=auto-safe` (VAAPI): sin él, el clip 1080p consume ~57% de un core;
  con la VAAPI, ~3%. Si la VAAPI no está, mpv cae a software sin romper.
- Sin audio (el motor corre `--silent`).
- El loop se suaviza con un crossfade de 0.8 s sobre un segundo extra grabado (patrón de
  wp2video). Validado a ojo en la escena de prueba: el frame final y el inicial muestran la
  misma imagen. No es un loop matemáticamente exacto: el último frame de `xfade` siempre queda
  a ~1/fps del 100% del fundido.
- Espacio en disco: ~2–10 MB por escena en `~/Videos`; nada se borra solo.

## Tests

`compat_test.go` cubre la clasificación, `ProbeDuration`, rutas, índice (merge y JSON
corrupto), lock stale/vivo, sidecar, argv de Xvfb/motor/ffmpeg, el entorno X11, el umbral de
luma, `clean` por id y huérfanos. `apply_mpv_test.go` cubre el modo mpv: argv exacto de
`mpvpaper` sin lanzar el motor, conversión con el seam `compatEnsure`, la caída al motor con
el motivo en el log y `stop`/`status` sobre el proceso mpv. `cli/compat_test.go` cubre los
comandos y el campo `compat` en `list --json`; `cli/apply_compat_test.go` cubre el `apply` con
MP4 de punta a punta desde el CLI (incluida la caída al motor sin herramientas).
`compat_wayland_test.go` cubre el parseo de `wlr-randr`, la elección de display/output y los
argv de grim/ffmpeg/wf-recorder. `compat_integration_test.go` convierte la escena de prueba
con `--duration 2`, la verifica con `ffprobe`, comprueba la caché y que no queden hijos vivos;
se saltea si falta el motor, ffmpeg o la escena. `TestConvertIntegracionFramesUnicos` exige
movimiento real (se saltea sin sesión headless).
