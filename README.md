# b3l0w

CLI de control de b3l0wz3r0-os. Actualiza el sistema base, los programas propios,
los plugins y los servicios desde un solo lugar, y muestra qué versión tiene cada cosa.

```bash
b3l0w status      # sistema base (novedades) + programas + plugins
b3l0w update      # CLI, sistema, programas, plugins y snapshots
b3l0w doctor      # dependencias, programas, scripts y plugins
```

Si recién instalaste el sistema, `b3l0w setup` deja todo listo.

## Comandos

| Comando | Qué hace |
|---|---|
| `b3l0w status` | Novedades del sistema base y versión de cada programa |
| `b3l0w list` | Programas registrados, versión y binario |
| `b3l0w doctor` | Chequeos del entorno: dependencias, programas, scripts, plugins |
| `b3l0w check` | Estado y snapshots de Limine |
| `b3l0w channel [stable\|edge]` | Canal del escritorio |
| `b3l0w extensions` | Lista las extensiones binarias del CLI |
| `b3l0w setup` | Repo `[b3l0w]`, clave del keyring y plugins |
| `b3l0w sync [cat]` | Refresca las DB del registry |

### Actualizar

```bash
b3l0w update                 # todo: CLI, sistema, programas, plugins, snapshots
b3l0w update --system        # solo el sistema base (cachy-update / arch-update)
b3l0w update --programs      # solo los programas propios
b3l0w update --plugins       # solo plugins y backends
b3l0w update --dotfiles      # TOML del repo sin pisar cambios locales
b3l0w update --adopt         # registra los TOML actuales como base (primera vez)
b3l0w update --desktop       # muestra el comando de pacman sugerido
b3l0w update --check         # reporta, no toca nada
b3l0w update --yes           # no pregunta
b3l0w update --keep=N        # snapshots de Limine a conservar (default 20)
b3l0w update --self          # actualiza el propio b3l0w
```

**Sin terminal**, `b3l0w update` solo puede tocar los programas: la actualización del
sistema base es interactiva (muestra las news y pide confirmación) y el CLI le entrega
la terminal en vez de fingir que la automatiza.

### Cómo se verifica lo que se instala

Todo release publica `SHA256SUMS` y `SHA256SUMS.asc`. El instalador baja los tres
archivos del **mismo** release, verifica la firma con la clave embebida en el binario y
después compara el hash. Si la firma no valida, **no se instala**.

`b3l0w update --self` no tiene forma de saltear la verificación: un binario sin firma
nunca reemplaza al que está corriendo. `b3l0w install --insecure` existe solo para
releases viejos, y lo avisa por pantalla.

Para ver el estado de firmas de todo lo instalado:

```bash
b3l0w doctor
b3l0w update --check
```

## Instalar programas

```bash
b3l0w install kitty-shapes
```

Baja el asset del último release del repo que dice el manifiesto, lo verifica y lo deja
en `~/.local/bin`. El manifiesto vive en `~/.config/b3l0w/programs.json` y se edita a
mano o con:

```bash
b3l0w program add <nombre> --source=github:Below-Z3R0/<repo> --asset=<archivo>
b3l0w program remove <nombre>
b3l0w uninstall <nombre>
```

`install` deja el **binario**. La configuración (configs de fastfetch, enganche de
fish) la hace el propio programa con su `install`.

## Instalar el sistema

```bash
b3l0w install system                        # simulación del perfil desktop
b3l0w install system --profile=desktop,dev  # varios perfiles
b3l0w install system --apply                # lo aplica
```

Compara la definición embebida contra la máquina y lista lo que falta, separado por
fuente:

| Fuente | Cómo se instala |
|---|---|
| `repo` | `pacman -S --needed` |
| `flatpak` | `flatpak install flathub` |
| `own` | `b3l0w install <programa>` |
| `services` | `systemctl enable` |
| `groups` | `usermod -aG` |
| `files` | copia de `--dotfiles` con backup |

Perfiles: `desktop` (default), `dev`, `gaming`, `tools`.

```bash
b3l0w system diff    # compara el system.json embebido con el remoto
```

## Apps (pacman)

`b3l0w apps` no reimplementa pacman: traduce banderas y agrega una regla que pacman no
tiene.

| Comando | Qué hace |
|---|---|
| `apps` | `pacman -Q` (lista instalados) |
| `apps -Syu` | sync + upgrade — **el correcto para actualizar** |
| `apps -S <pkg>` | instala, **solo si la DB tiene menos de 7 días** |
| `apps -Sy` / `-Syy` | **rechazado**: partial upgrade |
| `apps -R <pkg>` | se expande a `pacman -Rns` |
| `apps -Ss` / `-Si` / `-Q` | consultas, sin sudo |
| `--allow-stale` | fuerza `-S` con la DB vieja |

`pacman -Sy <pkg>` mezcla paquetes nuevos con librerías viejas: es la forma clásica de
romper Arch. El CLI lo niega y ofrece `-Syu`.

## Servicios (Docker)

Cada servicio es un stack de contenedores con su propio repo: el compose, el
Dockerfile y los workflows viven ahí. `services/services.json` dice qué existe, qué
variantes hay publicadas y cómo se llama la imagen.

El CLI **consume** lo que el CI publica en GHCR; no compila nada en tu máquina.

```bash
b3l0w services list                  # tabla: estado, variante, imagen
b3l0w services hardware              # CPU, GPU y variante recomendada
b3l0w services images [id]           # tags publicados en el registry
b3l0w services sync                  # actualiza el manifiesto
b3l0w services install <id>          # pull + up + healthcheck
b3l0w services install <id> --variant=intel
b3l0w services update [id]           # digest nuevo + pull + recreate
b3l0w services status [id]           # contenedores y health
b3l0w services doctor                # docker, compose, GPU, grupos, disco
b3l0w services logs <id> [--tail=N]  # últimas líneas
b3l0w services restart|stop <id>
b3l0w services remove <id> [--purge]
b3l0w services variant <id> <var>    # cambia de variante sin reinstalar
b3l0w services rollback <id>         # vuelve a la imagen anterior
b3l0w services prune                 # borra imágenes colgantes
```

### La variante se elige por hardware

`b3l0w services hardware` detecta CPU y GPUs por sysfs (`/sys/class/drm`), clasifica
integrada vs dedicada y recomienda la variante:

| Hardware | Variante | Provider |
|---|---|---|
| NVIDIA dedicada | `cuda` | CUDA |
| AMD dedicada (gfx9+) | `amd` | MIGraphX |
| Intel Arc | `intel` | OpenVINO |
| Intel iGPU | `intel` | OpenVINO (oneDNN) |
| AMD APU | `amd` si es gfx9+, si no CPU | MIGraphX / CPU |
| Sin GPU | `cpu` | CPU |

`--variant=` siempre gana sobre la recomendación. Después de levantar el stack, el CLI
lee el provider real del `/status`: si pediste aceleración y el provider real es
`CPU`, la aceleración no está funcionando.

El update compara el digest local con el remoto, pregunta por cada servicio y, si el
healthcheck falla después del recreate, vuelve a la imagen anterior.

Los servicios son **opcionales**: `install system` no los instala.

## Plugins de Noctalia

El repo `b3l0w-plugins` es la fuente única: una carpeta por plugin y un `catalog.toml`
en la raíz. Noctalia clona ese repo, así que `main` es lo que ve el shell.

```bash
b3l0w plugins list             # instalado vs registry, con origen
b3l0w plugins install <id>     # agrega/refresca el source; no copia local
b3l0w plugins update [id]      # refresca el source
b3l0w plugins enable <id>      # habilita un plugin en Noctalia
b3l0w plugins disable <id>     # deshabilita un plugin en Noctalia
b3l0w plugins remove <id>      # borra local o deshabilita si viene del source
b3l0w plugins info <id>
b3l0w plugins search <texto>
```

Noctalia soporta un **rango** de API y su store resuelve la compatibilidad: cuando el
plugin más nuevo pide más API del que el shell soporta, instala la revisión compatible
y la etiqueta "older version". El CLI no bloquea nada; compara la versión
**materializada** contra la del catálogo y muestra la diferencia:

```
b3l0w/umbriel-companion   1.2.4   source/enabled (catálogo 1.3.0)
```

Los **backends** de los plugins vienen embebidos en el binario y se ejecutan con
`b3l0w plugin-exec <script>`. No se copian a `/usr/local/bin`.

## Extensiones del CLI

Los binarios `b3l0w-<nombre>` son **extensiones del CLI**, no plugins de Noctalia:
`b3l0w-anilist` (el binario) y `b3l0w/anilist` (el plugin de Noctalia) son cosas
distintas. Se buscan en dos lugares, en este orden:

1. `~/.local/lib/b3l0w/plugins/` (0700) — las del usuario; pisan a las del sistema.
2. `/usr/lib/b3l0w/plugins/` — las que instala el paquete `b3l0w-cli`
   (`b3l0w-anilist`, `b3l0w-docker`, `b3l0w-we`, `b3l0w-ytmusic`, `b3l0w-settings`):
   los plugins `b3l0w/anilist`, `b3l0w/containers`, `b3l0w/wallpaper` y
   `b3l0w/ytmusic` las invocan como `b3l0w <nombre>`.

```bash
b3l0w extensions        # lista las extensiones (usuario + sistema)
b3l0w we <args>         # ejecuta una
```

**No se buscan en el PATH a propósito.** Cualquier cosa que pueda escribir un
`b3l0w-update` en un directorio del PATH lo haría correr con este usuario, y este CLI
pide sudo. `git` acepta ese riesgo; acá no.

### `b3l0w we` — Wallpaper Engine

Catálogo del Workshop de Steam, conversión a video, posters, miniaturas y fondos de
color. Es además el backend del plugin de Noctalia `b3l0w/wallpaper`.

```
b3l0w we list [--json]              catálogo del workshop
b3l0w we info <id> [--json]         un wallpaper con sus propiedades
b3l0w we convert --out DIR          convierte a video (extract o record)
b3l0w we poster --out DIR           PNG por wallpaper (usa el motor)
b3l0w we still --file V --out J     cuadro de un video (miniaturas)
b3l0w we scan --dir R --kind image  imágenes o videos de una carpeta
b3l0w we solid --color '#rrggbb'    wallpaper de un solo color
b3l0w we deps [--json]              qué falta en el sistema
```

Lo que no es obvio:

- `--crf 0` **copia** el archivo en vez de recodificar (md5 idéntico); es el modo para
  los wallpapers `video`, que no necesitan el motor.
- `we scan --thumbs DIR` genera miniaturas de 320 px con cuatro ffmpeg en paralelo y
  las cachea por hash de ruta: 55 fondos en 4 s la primera vez, 12 ms después.
- El nombre de las miniaturas (`v-<djb2(ruta)>.jpg`) es contrato con el plugin de
  Noctalia; cambiarlo acá implica cambiarlo allá.

### `b3l0w docker` — contenedores

```
b3l0w docker snapshot [--json]      estado completo en una pasada
b3l0w docker start|stop|restart ID
b3l0w docker logs ID [--tail N]
b3l0w docker stats [--json]
b3l0w docker inspect ID [--json]
b3l0w docker run --image IMG [--name N] [--network NET] [--port P] [--env K=V]
b3l0w docker remove|rmi|volume-rm|network-rm
```

### `b3l0w anilist` — biblioteca y carátulas

```
b3l0w anilist sync                  biblioteca + carátulas en un paso
b3l0w anilist discover trending|popular|top|new|seasonal
b3l0w anilist library               sólo la biblioteca
b3l0w anilist covers                sólo las carátulas
b3l0w anilist mutate                guarda progreso/estado de una entrada
b3l0w anilist status                token y caché
```

### `b3l0w ytmusic` — reproducción

```
b3l0w ytmusic search <texto>        canciones (filtro songs)
b3l0w ytmusic play <videoId>        reproduce en mpv
b3l0w ytmusic radio <videoId>       radio de automix (crea sesión)
b3l0w ytmusic pause|resume|stop     control de reproducción
b3l0w ytmusic next|prev --session ID
b3l0w ytmusic queue|shuffle --session ID
```

## Registry

Las DB de la distro (`system.json`, `services/services.json`,
`plugins/plugins.json`) se cargan con una sola jerarquía:

```
caché fresco (1 h) -> red -> caché viejo -> embebido
```

La red es `raw.githubusercontent.com/Below-Z3R0/b3l0w/main`. Los archivos del repo son
la fuente; no hay Pages ni workflow. `b3l0w update` sincroniza antes de comparar: sin
eso se actualiza contra un catálogo viejo.

**El embebido es el último recurso**, no la fuente normal: en una instalación limpia,
sin el repo clonado y sin red, el CLI igual tiene catálogo.

## Cómo está armado

Un core chico que **delega**. No sabe de GitHub, de assets ni de pacman: ejecuta el
`update` de cada programa y reporta. Así cada programa sigue siendo dueño de sus
operaciones y no hay dos implementaciones que se separen en el primer release.

Sin dependencias: solo la biblioteca estándar de Go.

## Roadmap

- Instalador propio (`b3l0w-iso`) con el set de paquetes de la distro.
- Panel de ajustes de escritorio, como plugin de Noctalia.
- Más extensiones del CLI.

## Desarrollo

Para compilar, empaquetar, firmar y publicar hay un documento aparte:
[`docs/maintainer.md`](docs/maintainer.md). El usuario final no lo necesita.
