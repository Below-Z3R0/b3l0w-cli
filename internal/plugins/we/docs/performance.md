# Performance de `linux-wallpaperengine` con el argv del plugin

Qué cuesta de verdad el motor con las opciones que arma `we apply`, medido en la máquina, y qué
parte del consumo es nuestra (flags) y qué parte es del engine (escena no soportada). Fecha:
2026-11-30.

## Entorno y método

| Dato | Valor |
|---|---|
| CPU / GPU | Intel i5-12450H (12 hilos), i915, `card1` |
| Kernel | 7.3.6-3-cachyos |
| Sesión | **segunda**: `WAYLAND_DISPLAY=wayland-1`, `XDG_RUNTIME_DIR=/run/user/1000`, socket `noctalia-wayland-1.sock` |
| Salida | `HEADLESS-1` (1280×720, `wlr-randr`) |
| Escena | `3819628960` (`[Hololive] Ina`, `scene.pkg` + `project.json`) |
| Binario | `/usr/sbin/linux-wallpaperengine` (wrapper bash: `exec /opt/linux-wallpaperengine/linux-wallpaperengine`) |
| `CLK_TCK` | 100 |

Ninguna medición tocó `wayland-0`. El motor se lanzó con
`linux-wallpaperengine --screen-root HEADLESS-1 --bg 3819628960 <flags>`; se mató **sólo** el pid
que lanzó cada corrida (confirmado con `ps -o cmd= -p <pid>` antes del KILL) y al terminar
`pgrep -af linux-wallpaperengine` quedó vacío.

Por variante se hicieron tres corridas (5 s, 8 s y 10 s de ventana en régimen). Los números de la
tabla son de la última corrida (10 s, 40 muestras de `gt_act_freq_mhz` cada 250 ms; la frecuencia
de la tabla es `gt_cur_freq_mhz` muestreada 16×0.5 s, que es la señal que el driver expone sin
privilegios). CPU = `(utime+stime)` de `/proc/<pid>/stat` entre dos muestras; RSS = `VmRSS`;
`HWM` = `VmHWM`; vivo = `kill -0` a los 20 s del arranque.

## Tabla medida

| Variante | Flags | CPU % de un core (3 corridas) | CPU % de 12 hilos | RSS (MiB) | HWM (MiB) | GT `cur_freq` MHz min/avg/max | Vivo a 20 s | Log |
|---|---|---|---|---|---|---|---|---|
| **A — actual del plugin** | `--fps 60 --no-fullscreen-pause --fullscreen-pause-only-active` | 3.5 / 3.9 / 5.6 | 0.29–0.47 | 197–210 | 248 | 217 / 1106 / 1200 | sí | 13 líneas |
| **B — fps 30** | `--fps 30` | 2.1 / 2.1 / 2.5 | 0.18–0.21 | 211–213 | 249 | 383 / 1043 / 1200 | sí | 13 líneas |
| **C — fps 30 + sin mouse** | `--fps 30 --disable-mouse` | 2.1 / 2.2 / 4.4 | 0.18–0.37 | 113–214 | 247 | 300 / 1022 / 1200 | sí | 15 líneas |

Hilos: 7 en las tres variantes. Todas las corridas terminaron con `Unknown object type, creating
placeholder, empty object: 829` en el log (una por corrida) y ninguna murió.

Observaciones:

- **La primera corrida de A (con la caché de shaders fría) escribió 754 líneas de log**, casi todas
  código de shaders (`#endif`, `#else`, `\r`). La segunda corrida del mismo argv escribió 13. Es un
  costo de compilación **una vez por caché**, no de los flags: no confundirlo con "el motor
  escupe logs por `--fps 60`". Sí importa para el tamaño de `<output>-<hash>.log`.
- `--disable-mouse` no cambió el CPU medido: la diferencia C−B (2.1 → 4.4 en la última corrida) está
  dentro del ruido entre corridas del mismo argv (A varió 3.5–5.6). No hay evidencia de que quite
  trabajo en esta escena.
- `gt_act_freq_mhz` **no sirve como métrica de carga acá**: sin `CAP_PERFMON` el contador devuelve 0
  cuando el motor no está pidiendo frames (min 0 en las tres variantes). `intel_gpu_top -l` falla
  con `Failed to initialize PMU! (Permission denied)`; RAPL (`/sys/class/powercap/.../energy_uj`)
  también es sólo root. Por eso la señal GPU de la tabla es la frecuencia **pedida**, que se mueve
  entre 0 y 1200 MHz en todas las variantes y no separa A de B.

## Conclusión

1. **El CPU no es nuestro.** Con el argv actual el motor usa **~2–5 % de un core** (0.2–0.5 % de los
   12 hilos) y ~200 MiB de RSS. `--fps 60` cuesta ~1.5 puntos de un core más que `--fps 30` en la
   misma escena; los flags de pausa no agregan trabajo medible y `--disable-mouse` tampoco.
2. **La escena 3819628960 carga bien**: sobrevive los 20 s en las tres variantes. El
   `Unknown object type, creating placeholder, empty object: 829` es el engine reemplazando un tipo
   de objeto que no conoce con un placeholder: es una **limitación del engine sobre la escena**, no
   un flag nuestro, y en esta escena no la mata.
3. **No hay consumo alto que explicar con estos flags.** Si un usuario reporta CPU/GPU alta, no sale
   de este argv en esta escena: hay que medir la escena concreta (partículas, audio,
   `--no-audio-processing`) o el compositor. El caso "el wallpaper murió a los segundos" tampoco es
   de consumo: es la detección de arranque, que ahora espera `ApplyWaitDefault` (1500 ms) y devuelve
   la última línea del log en vez de `ok`.
4. **Medir GPU de verdad requiere privilegios** (`CAP_PERFMON` para `intel_gpu_top` o root para
   RAPL). Queda como pendiente si hace falta atribuir consumo GPU por escena.

## Reproducir

```bash
# segunda sesión; nunca wayland-0
export WAYLAND_DISPLAY=wayland-1 XDG_RUNTIME_DIR=/run/user/1000
linux-wallpaperengine --screen-root HEADLESS-1 --bg 3819628960 \
  --fps 60 --no-fullscreen-pause --fullscreen-pause-only-active &
pid=$!
sleep 5                       # régimen: shaders compilados y contexto creado
awk '{print $14, $15}' /proc/$pid/stat   # muestra 1
sleep 10
awk '{print $14, $15}' /proc/$pid/stat   # muestra 2 -> ticks/100/10*100 = CPU% de un core
awk '/VmRSS|VmHWM/' /proc/$pid/status
cat /sys/class/drm/card1/gt_cur_freq_mhz
kill -KILL -- -$pid           # sólo el grupo lanzado acá
```
