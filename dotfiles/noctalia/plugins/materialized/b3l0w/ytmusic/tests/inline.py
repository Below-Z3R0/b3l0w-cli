#!/usr/bin/env python3
"""Arma chunks de Luau con el host stub y los módulos inlineados.

`luau` corre sandboxed (sin io/os) y el require del host no existe acá: el
runner reemplaza cada module por una función que devuelve su tabla `M`.

Dos chunks:

- `pure`   -> host_stub + libs puras + tests/spec_pure.luau
- `service`-> host_stub + libs puras + lib/service/* + service.luau +
             tests/spec_service.luau

En el chunk de service los `require` se borran: el preludio ya tiene `keys`,
`state`, `feeds` y `playback` como locales del chunk, y el `cli` falso lo
define el spec (los módulos lo leen como global).
"""
import re
from pathlib import Path

RAIZ = Path(__file__).resolve().parent.parent
SALIDA_PURE = RAIZ / ".pure-spec.luau"
SALIDA_SERVICE = RAIZ / ".service-spec.luau"
SALIDA_SHELL = RAIZ / ".shell-spec.luau"
SALIDA_ENTRIES = RAIZ / ".entries-spec.luau"

REQUIRES = re.compile(r'^local [A-Za-z_][A-Za-z0-9_]* = require\("[^"]*"\)\n', re.MULTILINE)
REQUIRE_LINE = re.compile(r'^local [A-Za-z_][A-Za-z0-9_]* = require\("([^"]+)"\)$', re.MULTILINE)


def valida_requires():
    """Cada `require` tiene que resolver a un archivo real.

    El inliner borra los `require` para poder correr el chunk: sin esta
    comprobación, una ruta mal escrita (`../state.luau` en vez de
    `./state.luau`) pasaría el spec y sólo fallaría en el host.
    """
    for archivo in sorted(RAIZ.rglob("*.luau")):
        for ruta in REQUIRE_LINE.findall(archivo.read_text(encoding="utf-8")):
            destino = (archivo.parent / ruta).resolve()
            if not destino.is_file():
                raise SystemExit(f"require roto: {archivo.relative_to(RAIZ)} -> {ruta}")



def modulo(ruta, nombre, quitar=()):
    cuerpo = (RAIZ / ruta).read_text(encoding="utf-8")
    for patron in quitar:
        cuerpo = re.sub(patron, "", cuerpo, flags=re.MULTILINE)
    return f"local {nombre} = (function()\n{cuerpo}\nend)()\n"


def modulo_servicio(ruta, nombre):
    """Módulo de lib/service: sus requires los resuelve el preludio."""
    cuerpo = (RAIZ / ruta).read_text(encoding="utf-8")
    cuerpo = REQUIRES.sub("", cuerpo)
    return f"local {nombre} = (function()\n{cuerpo}\nend)()\n"


def entrada(ruta):
    """El entry del plugin: no devuelve tabla, define hooks globales."""
    cuerpo = (RAIZ / ruta).read_text(encoding="utf-8")
    return REQUIRES.sub("", cuerpo)


def captura_watcher(clave, nombre):
    """Deja el último watcher registrado para `clave` en una global.

    Mini, widget y engine observan la misma clave del player: sin esto el
    spec no puede pedirle a una superficie puntual que se repinte.
    """
    return (
        f"{nombre} = WATCHER_LISTS[{clave}][#WATCHER_LISTS[{clave}]]\n"
    )


def libs_puras():
    partes = [modulo("lib/keys.luau", "keys")]
    partes.append(modulo("lib/tokens.luau", "tokens"))
    partes.append(modulo("lib/format.luau", "format"))
    partes.append(
        modulo(
            "lib/panel_size.luau",
            "size",
            (r'^local tokens = require\("\./tokens\.luau"\)$',),
        )
    )
    partes.append(modulo("lib/workarea.luau", "workarea"))
    partes.append(modulo("lib/nonce.luau", "nonce"))
    return partes


def shell(stub):
    """Chunk del engine y sus dependencias para el spec de geometría."""
    partes = [stub]
    partes.extend(libs_puras())
    for ruta, nombre in (
        ("lib/anim.luau", "anim"),
        ("lib/layout.luau", "layout"),
        ("lib/prefs.luau", "prefs"),
        ("lib/theme.luau", "theme"),
        ("lib/ui.luau", "kit"),
        ("lib/sidebar.luau", "sidebar"),
        ("lib/playerbar.luau", "playerbar"),
    ):
        partes.append(modulo_servicio(ruta, nombre))
    for vista in ("feed", "search", "queue", "settings", "library", "discover"):
        partes.append(modulo_servicio(f"lib/screen/views/{vista}.luau", vista))
    partes.append(modulo_servicio("lib/screen/chrome.luau", "chrome"))
    partes.append(modulo_servicio("lib/screen/content.luau", "content"))
    partes.append(modulo_servicio("lib/screen/engine.luau", "engine"))
    partes.append((RAIZ / "tests" / "spec_shell.luau").read_text(encoding="utf-8"))
    SALIDA_SHELL.write_text("\n".join(partes), encoding="utf-8")


def entradas(stub):
    """Chunk adversarial: engine + service + las dos superficies.

    El engine y el service comparten el estado (VALUES) y el stub; las
    entradas mini/widget definen hooks globales (`render`, `onOpen`,
    `onClick`) y registran su watcher del player. Por eso el chunk captura
    el watcher de cada superficie por separado: los tres observan la misma
    clave y el spec tiene que poder repintar uno sin tocar los otros.
    """
    partes = [stub]
    partes.extend(libs_puras())
    for ruta, nombre in (
        ("lib/anim.luau", "anim"),
        ("lib/layout.luau", "layout"),
        ("lib/prefs.luau", "prefs"),
        ("lib/theme.luau", "theme"),
        ("lib/ui.luau", "kit"),
        ("lib/sidebar.luau", "sidebar"),
        ("lib/playerbar.luau", "playerbar"),
    ):
        partes.append(modulo_servicio(ruta, nombre))
    for vista in ("feed", "search", "queue", "settings", "library", "discover"):
        partes.append(modulo_servicio(f"lib/screen/views/{vista}.luau", vista))
    partes.append(modulo_servicio("lib/screen/chrome.luau", "chrome"))
    partes.append(modulo_servicio("lib/screen/content.luau", "content"))
    partes.append(modulo_servicio("lib/screen/engine.luau", "engine"))
    for ruta, nombre in (
        ("lib/service/state.luau", "state"),
        ("lib/service/feeds.luau", "feeds"),
        ("lib/service/playback.luau", "playback"),
        ("lib/service/actions.luau", "actions"),
    ):
        partes.append(modulo_servicio(ruta, nombre))
    partes.append(entrada("mini.luau"))
    partes.append(captura_watcher("keys.state.player", "MINI_WATCHER"))
    partes.append(entrada("widget.luau"))
    partes.append(captura_watcher("keys.state.player", "WIDGET_WATCHER"))
    partes.append((RAIZ / "tests" / "spec_adversarial.luau").read_text(encoding="utf-8"))
    SALIDA_ENTRIES.write_text("\n".join(partes), encoding="utf-8")


def main():
    valida_requires()
    stub = (RAIZ / "tests" / "host_stub.luau").read_text(encoding="utf-8")

    puras = [stub]
    puras.extend(libs_puras())
    puras.append((RAIZ / "tests" / "spec_pure.luau").read_text(encoding="utf-8"))
    SALIDA_PURE.write_text("\n".join(puras), encoding="utf-8")

    servicio = [stub]
    servicio.extend(libs_puras())
    servicio.append(modulo_servicio("lib/service/state.luau", "state"))
    servicio.append(modulo_servicio("lib/service/feeds.luau", "feeds"))
    servicio.append(modulo_servicio("lib/service/playback.luau", "playback"))
    servicio.append(modulo_servicio("lib/service/actions.luau", "actions"))
    servicio.append(entrada("service.luau"))
    servicio.append((RAIZ / "tests" / "spec_service.luau").read_text(encoding="utf-8"))
    SALIDA_SERVICE.write_text("\n".join(servicio), encoding="utf-8")

    shell(stub)
    entradas(stub)


if __name__ == "__main__":
    main()
