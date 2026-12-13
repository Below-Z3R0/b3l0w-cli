# internal/plugins/docker

Plugin de Docker para `b3l0w`. Habla con el daemon y devuelve un snapshot
JSON que el plugin de Noctalia renderiza sin parsear nada.

El plugin original hacía `docker ps --format '{{json .}}'` + `awk`/`cut` por
contenedor y decodificaba de a 25 filas por tick. Acá el trabajo pesado y el
parseo de puertos viven en Go y el service sólo publica estado.

## El runner inyectable

El paquete no llama a `docker` directamente: todo pasa por un `Runner`.

```go
type Runner func(ctx context.Context, args ...string) (string, error)
```

`Exec` es el runner real (ejecuta el binario `docker`). Todas las funciones
públicas lo reciben como argumento, así que un test pasa una func falsa y
nunca toca el daemon:

```go
f := nuevoFake().con("ps --no-trunc --format {{json .}}", lineaJSON)
lista, err := Containers(context.Background(), f.run, false)
```

El runner falso (`fakes_test.go`) indexa por los argumentos unidos por
espacio, así que un comando que no se registró es un error y el test falla en
vez de devolver vacío en silencio.

**Contrato del `nil`**: `runnerDe(run)` (en `containers.go`) devuelve `Exec`
si el runner es `nil`, y todas las funciones pasan por ahí. Antes el
contrato era desigual: tres lo chequeaban (`ComposeAction`, `Events`,
`GetInfo`) y las demás reventaban con un panic. Ahora es el mismo en todas.

**El CLI**: `cli/root.go` tiene un `var runner docker.Runner = docker.Exec` y un
`runnerPodman` para el otro motor. Los tests los reemplazan por funcs falsas para probar el
despacho de subcomandos sin Docker. Los dos comandos que siguen logs en vivo
(`logs-follow`, `logs-stream`) no usan el runner: necesitan el proceso real y su stdout
conectado a la terminal, así que se prueban con un script `docker` falso en el `PATH`.

## Motores: Docker y Podman

El módulo habla con los dos motores con el mismo código. Lo que cambia es el binario que se
ejecuta, no el contrato de cada comando.

| Pieza | Qué hace |
|---|---|
| `Engine{Name, Bin}` | Identifica un motor; `Known()` devuelve Docker primero |
| `ExecBin(bin)` | Runner atado a un binario (mismo contrato que `Exec`) |
| `Available(engine)` | Mira el `PATH`; no lanza procesos |
| `EstadoDe` / `Detect` | Piden `version --format '{{json .}}'` y devuelven `EngineStatus` |
| `CollectEngine` | Snapshot de un motor, con `engine` en cada recurso |
| `MergeSnapshots` | Junta los snapshots de varios motores en uno |

El flag `--engine=auto|docker|podman|all` (default `auto`) se saca de cualquier posición en
`cli/root.go`. `auto` usa el primer motor disponible, Docker primero. `all` es **sólo para
lectura** y **sólo para `snapshot`**: una acción exige un motor concreto, porque un id de un
motor no sirve en el otro.

```console
$ b3l0w docker snapshot --engine=podman --json
$ b3l0w docker snapshot --engine=all --json    # cada recurso trae su "engine"
$ b3l0w docker start web --engine=podman
```

**Compose**: sale por el binario elegido (`docker compose` / `podman compose`). Podman
delega en un provider externo (`docker-compose` o `podman-compose`) y, para stacks reales,
necesita `DOCKER_HOST` apuntando a su socket (`$XDG_RUNTIME_DIR/podman/podman.sock`). No se
lee ni se configura desde el módulo: se documenta y se verifica con un stack real.

**Storage**: Docker y Podman no lo comparten. Migrar imágenes es `save`/`load` y los
volúmenes se copian; el módulo no lo hace.

**`AllowedActions` es una barrera real**: el CLI consulta la lista antes de
correr cualquier subcomando que mute estado (`comandosMutantes` en
`cli/root.go`). Si la acción no está en la lista, el comando falla con
código 2 **sin llamar a docker**.

### El CLI: `logs-stream`, `logs-stop` y las rutas de respaldo

- **`logs-stream` no usa un shell.** El comando se arma con
  `exec.Command("docker", "logs", "-f", "--tail", "200", id)` y la
  redirección al archivo la hace Go con un `*os.File`. El id nunca pasa por
  un shell, así que un id con `$(...)`, `;` o backticks no ejecuta nada.
- **El pidfile lleva pid + starttime** (el campo 22 de `/proc/<pid>/stat`).
  `logs-stop` verifica que el proceso vivo tenga ese starttime antes de
  mandarle la señal: un número de pid reciclado no es el seguimiento y no se
  mata. Sin proceso vivo, `logs-stop` dice "sin seguimiento" (nunca
  "detenido") y borra el pidfile obsoleto.
- **`logs-stream` avisa si docker muere enseguida**: un contenedor inexistente
  sale con código 1 y el error de docker, y no deja pidfile de un proceso
  muerto.
- **El nombre del archivo de log lleva un hash del id original**: el saneo
  solo no alcanza, porque "Web" y "web" son dos contenedores válidos y
  distintos en docker.
- **Las rutas de `volume-export`/`volume-import` se resuelven a absolutas**
  dentro del directorio actual. Una ruta relativa **no** puede convertirse
  en `/` (que era el bind mount de la raíz del host), y lo que queda fuera
  del directorio se rechaza.

## Salidas

### `Snapshot` (`b3l0w docker snapshot`)

```json
{
  "containers": [], "images": [], "volumes": [], "networks": [], "projects": [],
  "running": 0, "stopped": 0, "unhealthy": 0, "at": 1700000000,
  "engine": "docker",
  "engines": [{"name": "docker", "version": "29.10.1", "available": true},
              {"name": "podman", "version": "6.2.1", "available": true}]
}
```

`engine` es el motor del snapshot (`docker`, `podman` o `all`). `engines` es el estado de
cada motor conocido: `available` mira el `PATH` y `version` es la que respondió (vacía si no
respondió). Con `--engine=all` las listas se concatenan y cada recurso conserva su `engine`.

Las listas son **vacías, nunca `null`**: el plugin Luau hace
`#payload.containers` y un `null` explota ahí. Por eso `Collect` sólo
reemplaza una lista por la que vino de `docker` si no es `nil`.

`Images`, `Volumes` y `Networks` se piden en paralelo (goroutines con
canales): en serie son cuatro procesos que el panel esperaba uno atrás del
otro. Los resultados llegan por canal, no por struct compartido: escribir el
struct desde tres goroutines es una carrera aunque los campos sean distintos
(lo detecta `go test -race`).

### `Container`

`ID` corto (12 chars), `Name` (sin la coma de los alias de red), `Image`,
`State` (`running`/`exited`/`paused`/`created`), `Status`, `Health`
(`healthy`/`unhealthy`/`starting`), `Uptime`, `Project` y `Service` (de las
labels de compose), `Ports`, `HasShell` y `Engine` (`docker`/`podman`).

- La salud sale del `Status` cuando `docker ps` no trae `HealthStatus`:
  `Up 3 hours (healthy)` → `healthy`.
- Si el `State` viene vacío, se deduce del `Status`: `Up ...` → `running`,
  si no → `exited`.
- `HasShell` es sólo `true` para los que están corriendo.
- Orden: por proyecto y después por nombre.

### `Port`

`HostIP`, `HostPort`, `Container`, `Proto` y `URL`.

`ParsePorts` deduplica por `hostPort:containerPort/proto` (**ignora la IP**):
`0.0.0.0:8080` y `[::]:8080` son el mismo puerto publicado y mostraban dos
chips. Gana el primero que apareció. Un puerto sólo interno (`80/tcp`) no
tiene `URL` porque no se abre desde el navegador.

Las IPv6 vienen como `[::]:8080->80/tcp`: la IP conserva los dos puntos pero
pierde los corchetes.

Un **rango** (`127.0.0.1:6333-6334->6333-6334/tcp`) se expande a un `Port` por par. Si los
dos tramos miden lo mismo, el mapeo es 1:1 y cada puerto lleva su `URL`; si miden distinto,
se usa el arranque de cada tramo y no se inventa el resto. Antes el rango salía como lista
vacía porque `atoi("6333-6334")` falla.

### `Inspect`

`docker inspect --format '{{json .}}'` aplanado: `State`, `RestartCount`,
`RestartPolicy`, `Platform`, `Command` (Path + Args), `Env`, `Labels`,
`Mounts`, `Networks`, `Health` y `HealthLog` (las últimas 5 entradas).

El `Command` sale de `Path` + `Args` (lo que realmente corre), no de
`Config.Cmd` (lo que se pidió). Los mounts con `RW:false` salen como
`ReadOnly: true`.

### `Stat` y `DiskRow`

`Stat` trae `CPUPct` y `MemPct` en porcentaje (float), `MemUsage`, `MemCache`,
`NetIO`, `BlockIO`, `PIDs` y `Enriched`. Un valor ilegible (`--`, que sale en
contenedores recién arrancados) queda en 0, no rompe la fila.

**El enriquecimiento desde el cgroup** (`stats_cgroup.go`) reemplaza los
números de `docker stats` por los del cgroup del proceso:

- **Memoria**: `memory.current` (incluye el page cache) y `memory.stat`
  (la caché) — el panel ve 900 MiB donde docker dice 2.4 MiB. El
  denominador es el **límite del contenedor** (`memory.max`), no el
  `MemTotal` del host: un contenedor con `--memory=256m` sale
  `"408.0KiB / 256MiB"`, y su `MemPct` es contra 256 MiB. Que `MemPct`
  sea el % del límite del contenedor y no de la RAM del host es un cambio
  de significado **deliberado y aceptado** (RB-07): se reporta por
  contrato con el consumidor. En cgroup v1, sin límite,
  `memory.limit_in_bytes` vale `9223372036854771712` y el guard
  `c.memLimit <= total` lo descarta, así que el denominador cae al
  `MemTotal` del host (RB-04).
- **CPU**: `cpu.stat` (`usage_usec`) es un acumulado, así que el % sale del
  delta contra la muestra anterior. Como el panel corre `b3l0w docker stats`
  en un proceso nuevo cada pocos segundos, las muestras se persisten en
  `os.UserCacheDir()/b3l0w/docker-cpu.json` (`{id: {uso, cuando}}`, `cuando`
  en microsegundos epoch) y se descartan a los 10 minutos.
- **`Enriched`**: `true` sólo cuando el `MemUsage` y el `MemPct` de la
  fila salieron del cgroup (RB-06); el `cpuPct` puede seguir siendo el de
  `docker stats` si el cgroup no expone el contador (cgroup v1 sin
  `cpuacct`). Si no se pudo leer (podman sin permisos, contenedor muerto),
  la fila conserva los números de `docker stats`: es peor número, pero
  nunca uno inventado.

Si `docker inspect` falla (un contenedor muere entre `stats` e `inspect`),
el inspect igual imprime las filas buenas: el enriquecimiento sigue con las
que están, no se pierde el de todas.

`docker system df --format '{{json .}}'` trae `TotalCount` y `Active` como
**string**, no como número: con `int` el unmarshal falla y la fila se
descarta en silencio. `Reclaimable` pierde el porcentaje entre paréntesis.
El total (última línea del `docker system df` en texto) se pide aparte.

### `Project` y `Action`

Los stacks se arman desde las labels de compose de los contenedores, no desde
`docker compose ls`: ese comando no dice el estado agregado y obligaría a un
proceso extra por refresco. `State` es `running` (todos corriendo), `partial`
(algunos) o `stopped` (ninguno).

`Action` es el resultado de toda acción: `OK`, `Command` (el comando con su
texto, para que el panel pueda mostrarlo) y `Output`. Un `OK: false` trae el
error en `Output`.

## Errores

La salida de `docker` y su stderr van a buffers separados: `os/exec` los
copia en goroutines distintas, así que el buffer de salida va protegido con
un mutex (`bufferSeguro`). Sin eso, `go test -race` reporta la carrera.

- `Exec` recorta el error de docker a la **primera línea** y a 200 caracteres:
  el stack entero no le sirve al panel. El mensaje sale de **stderr**, no de
  stdout: stdout es la salida normal del comando y su primera línea es
  a menudo una línea de progreso, no el error. Si docker no escribe nada, el
  error es el propio de Go (`exec: "docker": executable file not found in
  $PATH`, `context canceled`), nunca una cadena vacía.
- Los errores de validación (puerto inválido, variable sin `=`, etiqueta de
  build que empieza con `-`) se devuelven **antes** de llamar a docker: el
  comando no se ejecuta y el `Action` viene con `OK: false`.
- `RemoveNetwork` rechaza `bridge`, `host` y `none` con su propio mensaje
  (docker también los rechaza, pero el motivo es más claro).
- `Prune` y `PruneDetailed` rechazan destinos fuera de la lista.
- Las redes nativas, los nombres de compose y los IDs pueden contener
  caracteres raros: `ParsePorts`, `shortID` y `labelValue` los manejan sin
  romperse.

## Decisiones

- **`Runner` inyectable**: hace que el paquete se pueda testear sin daemon.
  Es el patrón que usan los otros plugins del repo. El módulo hermano
  `internal/services` **no** lo tiene (su `DockerAdapter` llama al sistema
  directamente): no se copió de ahí.
- **El `nil` es `Exec`**: un `nil` de runner es un error de programación.
- **Los ids se validan antes de llegar a docker**: un identificador que
  empieza con `-` lo interpretaría docker como un flag suyo (`--privileged`,
  `--user root`) y no como el nombre de un contenedor. Se rechaza en la
  capa del CLI y en la del paquete, y el motivo va en `Output`.
- **Slices vacíos, nunca `nil`**: el plugin Luau indexa las listas sin
  preguntar.
- **Timeout por comando**: `GetInfo` usa 10s, `Events` 20s, las lecturas del
  CLI 60s (`ctxDe`) y las que mueven datos (`build`, `pull`, `push`, `exec`,
  `compose up`/`pull`) 30 min (`ctxLargo`). `docker events` sin `--until` no
  termina nunca: se acota la ventana con `--until 0s`.
- **`ComposeAction` corta la salida a 400 caracteres**: el panel muestra un
  resumen, no el log entero.
- **`compose up`/`pull` llevan el archivo del proyecto**: `ComposeFiles`
  resuelve `docker compose ls --all --format json` → `ConfigFiles` y pasa
  `-f <archivo>` por cada uno. Sin archivo, el error es propio
  (`no encontré el compose file de <proyecto>`) y no el de docker
  (`no configuration file provided`).
- **La salida de `docker compose` va sin decodificar**: el plugin la muestra
  como texto.

## Tests

```bash
go test ./internal/plugins/docker/...
go test -race ./internal/plugins/docker/...
```

Cobertura: **96.7%** del paquete `docker` y **79.1%** del subpaquete `cli`.

| Archivo | Qué cubre |
|---|---|
| `fakes_test.go` | El runner falso (no es un test, es la herramienta) |
| `containers_test.go` | `docker ps`/`images`/`volume ls`/`network ls`, `Collect`, salud, uptime, labels, IDs |
| `ports_test.go` | Mapeo de puertos: IPv6, UDP, dedupe, orden, internos, rotos |
| `inspect_test.go` | `docker inspect`: estado, mounts, redes, health log, JSON roto |
| `stats_test.go` | `docker stats`: porcentajes, PIDs, valores ilegibles, enriquecimiento desde el cgroup |
| `stats_cgroup_test.go` | El cgroup: `memory.current`/`memory.max`, el CPU% entre dos lecturas, la persistencia de las muestras |
| `system_test.go` | `docker system df`, prune y sus destinos |
| `compose_test.go` | `GroupProjects`, `ComposeAction`, `Events` |
| `actions_test.go` | Todas las acciones, sus validaciones y `Build` |
| `desktop_test.go` | exec, cp, commit, tag, `PrettyBytes`, `GetInfo` |
| `fixes_test.go` | Los arreglos de D1, D6–D10, D12, D13–D16, D17 y D21 |
| `cli/root_test.go` | Helpers del CLI: flags, rutas, pid, logs |
| `cli/commands_test.go` | El despacho completo y la salida JSON de cada comando |
| `cli/fixes_test.go` | Los arreglos de D2–D5, D11, D12, D17–D20 |

**Nunca se ejecuta docker real en los tests.** Todo pasa por el runner
falso. Los dos comandos que necesitan un proceso de verdad (`logs-follow`,
`logs-stream`) usan un script `docker` falso en el `PATH`.

### Bugs y cosas a verificar

- **Corregido**: `Collect` pisaba `containers` con un `nil` cuando no había
  contenedores, y el snapshot mandaba `"containers": null` al plugin. Ahora
  la lista queda vacía.
- **Corregido**: la revisión de integridad de `main` (8c2fdd9) encontró 21
  bugs en este módulo. Están todos arreglados y documentados en `bugs.md`,
  con el test de cada uno.
- **Corregido**: las rutas del respaldo (`volume-export`/`volume-import`)
  se resuelven a absolutas dentro del directorio actual. Antes una ruta
  relativa (`backup.tar.gz`) montaba **la raíz del host** (`-v /:/respaldo`)
  y escribía el tarball en `/`.
- **(verificar)** El formato exacto de `docker ps --format '{{json .}}'`
  depende de la versión del daemon: los tests usan el de Docker 27.x.
- **(verificar)** `HealthStatus` no existe en el `docker ps` estándar; el
  campo está en el struct por si el daemon lo manda, pero el parser de acá
  no lo usa (la salud sale del `Status`).
- **(verificar)** `NetworkSettings.Networks` es un map: el orden de
  `Inspect.Networks` no es estable. El plugin no debería depender de él.
- **(verificar)** El `Error` del snapshot lleva el **primer** error que
  aparece. Las cuatro consultas corren en paralelo, así que cuál es "el
  primero" no es determinista.