#!/usr/bin/env bash
# Corre los specs de b3l0w/settings sin sesion grafica.
#
# El host de Noctalia carga los plugins de una forma que el CLI de Luau no
# imita:
#   1. resuelve `require("./lib/x.luau")` CON extension; Luau CLI la rechaza.
#   2. un modulo requireado no ve las globales del host (`ui`, `noctalia`).
#
# El runner arma UN chunk por spec: host_stub + cada modulo inlineado en una
# funcion (sin sus require y expuestos como global con el nombre que el codigo
# usa) + el spec. El fuente del plugin no se toca; lo generado vive en .test/ y
# se borra al salir.
#
#   bash settings/tests/run.sh

set -euo pipefail

raiz="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
tmp="$raiz/.test"
trap 'rm -rf "$tmp"' EXIT
rm -rf "$tmp"
mkdir -p "$tmp"

# ── gate de espaciado ─────────────────────────────────────────────────────
# Una pagina no fija `gap`/`padding` numerico: usa tokens.space/tokens.gap o
# una primitiva de lib/ui.luau. Falla con `archivo:linea` y el valor.
skill="$HOME/.hermes/profiles/coding/skills/noctalia-plugin-development"
python3 "$skill/scripts/check_spacing.py" "$raiz"

python3 - "$raiz" "$tmp" <<'PYGEN'
import json, pathlib, re, sys

raiz = pathlib.Path(sys.argv[1])
tmp = pathlib.Path(sys.argv[2])

# ── allowlist real del service (el spec la contrasta con la home) ──────────
service = (raiz / "service.luau").read_text(encoding="utf-8")
bloque = re.search(r"local TARGETS = \{(.*?)\n\}\n", service, re.S)
if bloque is None:
    sys.exit("service.luau: no encuentro local TARGETS = { ... }")
targets = re.findall(r"^\t([a-z_]+) = \{", bloque.group(1), re.M)
if not targets:
    sys.exit("service.luau: TARGETS vacio")
(tmp / "targets.luau").write_text(
    "return {\n" + "".join('\t"%s",\n' % t for t in targets) + "}\n", encoding="utf-8"
)

# ── manifest: el spec tambien chequea el contrato del panel ─────────────────
toml = (raiz / "plugin.toml").read_text(encoding="utf-8")
plugin_api = re.search(r"^plugin_api\s*=\s*(\d+)", toml, re.M)
if plugin_api is None or plugin_api.group(1) != "56":
    sys.exit("plugin.toml: plugin_api tiene que ser 56")
for campo, valor in (("width", "1100"), ("height", "700")):
    if not re.search(r"^%s\s*=\s*%s\s*$" % (campo, valor), toml, re.M):
        sys.exit(f"plugin.toml: el panel tiene que declarar {campo} = {valor}")

# ── i18n: paridad y claves dinamicas de la home y de Umbriel ───────────────
def hojas(node, prefijo=""):
    out = {}
    for key, value in node.items():
        if isinstance(value, dict):
            out.update(hojas(value, f"{prefijo}{key}."))
        else:
            out[f"{prefijo}{key}"] = value
    return out

en = hojas(json.loads((raiz / "translations/en.json").read_text(encoding="utf-8")))
es = hojas(json.loads((raiz / "translations/es.json").read_text(encoding="utf-8")))
faltan = sorted(set(en) ^ set(es))
if faltan:
    sys.exit("i18n sin paridad en/es: " + ", ".join(faltan))

home = (raiz / "lib/home.luau").read_text(encoding="utf-8")
claves_home = re.findall(r'(?:title|subtitle) = "([a-z0-9_.]+)"', home)
if len(claves_home) != 26:
    sys.exit(f"home.luau: esperaba 26 claves de tarjeta, hay {len(claves_home)}")
for clave in claves_home:
    if clave not in en or clave not in es:
        sys.exit("i18n: falta la clave dinamica " + clave)

# Los dominios de Umbriel salen del snapshot, pero su label es i18n: se exige
# un minimo de labels para que borrar el bloque no pase en silencio.
labels = [k for k in en if k.startswith("umbriel.domain.")]
if len(labels) < 12:
    sys.exit(f"i18n: faltan labels de dominio (hay {len(labels)})")
for clave in ("umbriel.filter.all", "umbriel.filter.modified", "umbriel.filter.orphan",
              "umbriel.badge.orphan", "umbriel.badge.template", "umbriel.loading.title",
              "umbriel.empty.title", "umbriel.error.title", "umbriel.error.retry",
              "umbriel.structure.title", "umbriel.structure.save", "umbriel.structure.add",
              "umbriel.structure.delete", "umbriel.structure.deleteConfirm",
              "umbriel.structure.dirty", "umbriel.structure.count", "umbriel.structure.open",
              "umbriel.structure.countOne", "umbriel.structure.trial.label",
              "umbriel.structure.trial.keep", "umbriel.structure.trial.revert",
              "umbriel.structure.discard.title", "umbriel.structure.discard.desc",
              "umbriel.structure.discard.cancel", "umbriel.structure.discard.confirm"):
    if clave not in en or clave not in es:
        sys.exit("i18n: falta la clave de la pagina " + clave)

# Las siete raices del editor tienen label propio en los dos idiomas.
for suffix in ("window_rule", "layer_rule", "scratchpad", "workspace", "output",
               "effects_pool", "effects_preset"):
    clave = "umbriel.structure.label." + suffix
    if clave not in en or clave not in es:
        sys.exit("i18n: falta el label de raiz " + clave)

# Editor de atajos (B4): pestanas, campos, flags y errores en los dos idiomas.
claves_atajos = [
    "umbriel.keybinds.title", "umbriel.keybinds.save", "umbriel.keybinds.add",
    "umbriel.keybinds.delete", "umbriel.keybinds.deleteConfirm", "umbriel.keybinds.dirty",
    "umbriel.keybinds.list", "umbriel.keybinds.empty", "umbriel.keybinds.count",
    "umbriel.keybinds.countOne", "umbriel.keybinds.open", "umbriel.keybinds.openHint",
    "umbriel.keybinds.back", "umbriel.keybinds.retry", "umbriel.keybinds.submapDefault",
    "umbriel.keybinds.hint", "umbriel.keybinds.globalHint", "umbriel.keybinds.loading",
    "umbriel.keybinds.loadingDesc", "umbriel.keybinds.tab.keybinds", "umbriel.keybinds.tab.global",
    "umbriel.keybinds.field.chord", "umbriel.keybinds.field.action", "umbriel.keybinds.field.submap",
    "umbriel.keybinds.field.app", "umbriel.keybinds.field.id", "umbriel.keybinds.error.title",
    "umbriel.keybinds.error.chord", "umbriel.keybinds.error.action", "umbriel.keybinds.error.app",
    "umbriel.keybinds.error.id", "umbriel.keybinds.error.conflict",
    "umbriel.keybinds.error.globalConflict", "umbriel.keybinds.error.badMap",
    "umbriel.keybinds.error.backend",
    # Captura fisica del chord (B4b): boton, cancelacion y estado.
    "umbriel.keybinds.capture", "umbriel.keybinds.captureCancel", "umbriel.keybinds.capturing",
]
# Un label por flag declarado en el modulo puro: si se agrega un flag sin i18n,
# el panel dibuja la clave cruda.
flags = re.findall(r'\{ key = "([a-z_]+)", kind = ', (raiz / "lib/umbriel/keybinds.luau").read_text(encoding="utf-8"))
if len(flags) < 5:
    sys.exit(f"keybinds.luau: esperaba al menos 5 flags, hay {len(flags)}")
for flag in flags:
    claves_atajos.append("umbriel.keybinds.flag." + flag)
for clave in claves_atajos:
    if clave not in en or clave not in es:
        sys.exit("i18n: falta la clave de atajos " + clave)

# Picker de acciones (B4c): boton, buscador, estados y fallback de texto.
claves_acciones = [
    "umbriel.actions.open", "umbriel.actions.title", "umbriel.actions.search",
    "umbriel.actions.count", "umbriel.actions.empty", "umbriel.actions.loading",
    "umbriel.actions.hint", "umbriel.actions.up", "umbriel.actions.down",
    "umbriel.actions.manual", "umbriel.actions.manualHint", "umbriel.actions.back",
    "umbriel.actions.retry", "umbriel.actions.error.title",
    "umbriel.actions.error.backend", "umbriel.actions.error.parse",
]
for clave in claves_acciones:
    if clave not in en or clave not in es:
        sys.exit("i18n: falta la clave del picker " + clave)
# P8b: idioma para los labels descriptivos y textos de control.
for clave in ("umbriel.lang", "umbriel.control.choose", "umbriel.control.none"):
    if clave not in en or clave not in es:
        sys.exit("i18n: falta la clave de P8b " + clave)
if en.get("umbriel.control.none") != "(none)" or es.get("umbriel.control.none") != "(ninguno)":
    sys.exit("i18n: umbriel.control.none no esta en su idioma")
# La paridad no prueba el idioma: una copia cruzada pasaria el chequeo simetrico.
if en.get("umbriel.actions.manual") != "Type it myself" or es.get("umbriel.actions.manual") != "Escribir a mano":
    sys.exit("i18n: el bloque actions no esta en su idioma")

# Picker de `match` (B3d): boton, buscador, grupos por fuente y fallback.
claves_match = [
    "umbriel.match.open", "umbriel.match.title", "umbriel.match.search",
    "umbriel.match.count", "umbriel.match.countOne", "umbriel.match.empty",
    "umbriel.match.loading", "umbriel.match.hint", "umbriel.match.up",
    "umbriel.match.down", "umbriel.match.manual", "umbriel.match.back",
    "umbriel.match.retry", "umbriel.match.error.title", "umbriel.match.error.backend",
    "umbriel.match.group.config", "umbriel.match.group.live", "umbriel.match.group.catalog",
]
for clave in claves_match:
    if clave not in en or clave not in es:
        sys.exit("i18n: falta la clave del picker de match " + clave)
if en.get("umbriel.match.manual") != "Type it myself" or es.get("umbriel.match.manual") != "Escribir a mano":
    sys.exit("i18n: el bloque match no esta en su idioma")
if en.get("umbriel.match.group.config") != "In your config" or es.get("umbriel.match.group.config") != "En tu config":
    sys.exit("i18n: los grupos del picker de match no estan en su idioma")

# Presets (B5): lista, detalle, diff, aplicar/guardar/borrar y errores.
claves_presets = [
    "presets.title", "presets.open", "presets.openHint", "presets.back",
    "presets.refresh", "presets.retry", "presets.list", "presets.empty",
    "presets.count", "presets.countOne", "presets.keys", "presets.updated",
    "presets.immutable", "presets.kind.shipped", "presets.kind.user",
    "presets.apply", "presets.applyAsk", "presets.applyReplace", "presets.applyKeep",
    "presets.applyKeepHint", "presets.save", "presets.saveHint", "presets.delete",
    "presets.deleteAsk", "presets.deleteConfirm", "presets.cancel", "presets.applied",
    "presets.appliedOverrides", "presets.diffTitle", "presets.diffSummary",
    "presets.diffNone", "presets.diffEmpty", "presets.diffMore", "presets.diffPending", "presets.loading", "presets.loadingDesc",
    "presets.pick", "presets.error.title", "presets.error.nameEmpty",
    "presets.error.nameInvalid", "presets.error.nameLong", "presets.error.id",
    "presets.error.shipped", "presets.error.shippedDelete", "presets.error.list",
    "presets.error.show", "presets.error.export", "presets.error.apply",
    "presets.error.save", "presets.error.delete",
]
for clave in claves_presets:
    if clave not in en or clave not in es:
        sys.exit("i18n: falta la clave de presets " + clave)
# La paridad no prueba el idioma: el bloque de presets tiene que estar en su
# idioma en cada archivo (una copia cruzada pasa el chequeo simetrico).
if en.get("presets.save") != "Save current" or en.get("presets.applyKeep") != "Keep my overrides":
    sys.exit("i18n: en.json/presets no esta en ingles")
if es.get("presets.save") != "Guardar actual" or es.get("presets.applyKeep") != "Mantener mis overrides":
    sys.exit("i18n: es.json/presets no esta en espanol")

# Trial general (B6): el banner global y sus dos acciones.
claves_trial = [
    "trial.label", "trial.keep", "trial.revert",
    "trial.kind.structure", "trial.kind.keybinds",
]
for clave in claves_trial:
    if clave not in en or clave not in es:
        sys.exit("i18n: falta la clave del trial " + clave)

# Backups (B6): pagina con lista, detalle, restore y errores.
claves_backups = [
    "backups.title", "backups.open", "backups.openHint", "backups.back",
    "backups.refresh", "backups.retry", "backups.list", "backups.empty",
    "backups.count", "backups.countOne", "backups.files", "backups.filesOne",
    "backups.targets", "backups.targetsOne", "backups.filesTitle",
    "backups.noFiles", "backups.restore", "backups.restoreAsk",
    "backups.restoreConfirm", "backups.cancel", "backups.restored",
    "backups.preBackup", "backups.undoHint", "backups.loading",
    "backups.loadingDesc", "backups.pick", "backups.error.title",
    "backups.error.list", "backups.error.id",
]
for clave in claves_backups:
    if clave not in en or clave not in es:
        sys.exit("i18n: falta la clave de backups " + clave)
# La paridad no prueba el idioma: el bloque de backups tiene que estar en su
# idioma en cada archivo.
if en.get("backups.restoreAsk") != "A backup of the current state is saved before restoring.":
    sys.exit("i18n: en.json/backups no esta en ingles")
if es.get("backups.restoreAsk") != "Se guarda un backup del estado actual antes de restaurar.":
    sys.exit("i18n: es.json/backups no esta en espanol")


keys_src = (raiz / "lib/keys.luau").read_text(encoding="utf-8")
service_src = (raiz / "service.luau").read_text(encoding="utf-8")
# Tienda y actualizaciones (016): pestanas, detalle, confirmacion, terminal,
# ventana de actualizaciones y errores en los dos idiomas.
claves_store = [
    "store.title", "store.open", "store.openHint", "store.back", "store.refresh",
    "store.retry", "store.loading", "store.loadingDesc", "store.error.title",
    "store.error.list", "store.error.backend", "store.error.name",
    "store.tab.apps", "store.tab.plugins", "store.tab.services", "store.tab.system",
    "store.search", "store.count", "store.countOne", "store.empty", "store.noResults",
    "store.pick", "store.install", "store.uninstall", "store.installAsk",
    "store.uninstallAsk", "store.confirm", "store.cancel", "store.terminal",
    "store.terminalHint", "store.terminalOpened", "store.running", "store.installedOk",
    "store.uninstalledOk", "store.state.installed", "store.state.available",
    "store.state.enabled", "store.state.disabled", "store.state.profile",
    "store.error.kind", "store.detail",
    "store.version", "store.needsSudo", "store.noDescription", "store.description",
    "store.list", "store.chip.update", "store.chip.catalogBehind",
    "store.versionCatalog", "store.versionInstalled",
]
for clave in claves_store:
    if clave not in en or clave not in es:
        sys.exit("i18n: falta la clave de la tienda " + clave)
if en.get("store.install") != "Install" or es.get("store.install") != "Instalar":
    sys.exit("i18n: el bloque store no esta en su idioma")
claves_updates = [
    "updates.title", "updates.open", "updates.openHint", "updates.close",
    "updates.refresh", "updates.retry", "updates.cancel", "updates.loading",
    "updates.loadingDesc", "updates.tab.check", "updates.tab.status",
    "updates.tab.doctor", "updates.tab.channel", "updates.availableCount",
    "updates.check.none", "updates.status.empty", "updates.doctor.empty",
    "updates.doctor.summary", "updates.channel.current", "updates.channel.unknown",
    "updates.channelStable", "updates.channelEdge", "updates.channelAsk",
    "updates.channelConfirm", "updates.upgrade", "updates.upgradeHint",
    "updates.hint", "updates.running", "updates.error.title", "updates.error.action",
    "updates.error.channel", "updates.error.upgrade", "updates.item.count",
    "updates.kind.system", "updates.kind.desktop", "updates.common.yes",
    "updates.common.no", "updates.status.repo", "updates.status.aur",
    "updates.status.updater", "updates.status.available", "updates.status.plugins",
    "updates.status.pluginsValue", "updates.upgradeNone",
]
for clave in claves_updates:
    if clave not in en or clave not in es:
        sys.exit("i18n: falta la clave de actualizaciones " + clave)
if en.get("updates.upgrade") != "Upgrade" or es.get("updates.upgrade") != "Actualizar":
    sys.exit("i18n: el bloque updates no esta en su idioma")

# Las paginas de tienda y actualizaciones no hablan con el host ni ejecutan.
for nombre in ("store_page.luau", "updates_page.luau"):
    page_src = (raiz / "lib" / nombre).read_text(encoding="utf-8")
    for aguja in ("noctalia.run", "noctalia.state", "runAsync", "sh -c", "bash -c", '"pacman"', '"docker"', '"sudo"'):
        if aguja in page_src:
            sys.exit(f"{nombre} no puede usar " + aguja)

# El contrato de acciones 016 esta espejado en keys y service, con argv separado
# y sin shell. El upgrade no se ejecuta: el service abre kitty.
for accion in ("store", "store-install", "store-uninstall", "update-check",
               "update-status", "update-doctor", "update-channel"):
    if f'"{accion}"' not in keys_src:
        sys.exit("keys.luau: falta la accion " + accion)
    if f'["{accion}"]' not in service_src and f"\t{accion} = function" not in service_src:
        sys.exit("service.luau: falta la accion " + accion)

# Audio (P3): pestanas, dispositivos, codecs, EasyEffects y errores, en los
# dos idiomas.
claves_audio = [
    "audio.title", "audio.back", "audio.refresh", "audio.retry",
    "audio.loading", "audio.loadingDesc",
    "audio.tab.devices", "audio.tab.codecs", "audio.tab.easyeffects",
    "audio.devices.sinks", "audio.devices.sources", "audio.devices.cards",
    "audio.devices.default", "audio.devices.muted", "audio.devices.volume",
    "audio.devices.down", "audio.devices.up", "audio.devices.unmute",
    "audio.devices.mute", "audio.devices.setDefault", "audio.devices.empty",
    "audio.codecs.title", "audio.codecs.note", "audio.codecs.empty",
    "audio.codecs.bt", "audio.codecs.btNone", "audio.codecs.wp",
    "audio.codecs.wpValue", "audio.codecs.wpNone", "audio.codecs.wpPath",
    "audio.codecs.wpReadOnly",
    "audio.ee.title", "audio.ee.state.on", "audio.ee.state.off",
    "audio.ee.hint", "audio.ee.loaded", "audio.ee.bypassLabel",
    "audio.ee.bypassToggle", "audio.ee.bypass.on", "audio.ee.bypass.off",
    "audio.ee.bypass.unknown", "audio.ee.output", "audio.ee.input",
    "audio.ee.load", "audio.ee.applied",
    "audio.applied",
    "audio.error.title", "audio.error.device", "audio.error.volume",
    "audio.error.op", "audio.error.apply", "audio.error.preset",
    "audio.error.bypass", "audio.error.inactive",
]
for clave in claves_audio:
    if clave not in en or clave not in es:
        sys.exit("i18n: falta la clave de audio " + clave)
# La paridad no prueba el idioma: el bloque de audio esta en su idioma.
if en.get("audio.codecs.wpReadOnly") != "Read only. Changing it needs editing that file and restarting WirePlumber: this panel never writes it.":
    sys.exit("i18n: en.json/audio no esta en ingles")
if es.get("audio.codecs.wpReadOnly") != "Solo lectura. Cambiarla pide editar ese archivo y reiniciar WirePlumber: este panel nunca lo escribe.":
    sys.exit("i18n: es.json/audio no esta en espanol")

# Red (P2): el firewall muestra si queda habilitado al arrancar, segun
# `/etc/ufw/ufw.conf` (`ENABLED=yes|no`).
for clave in ("network.firewall.boot.yes", "network.firewall.boot.no"):
    if clave not in en or clave not in es:
        sys.exit("i18n: falta la clave de red " + clave)

# La pagina de audio no habla con el host ni ejecuta: el service es el unico
# que llama a wpctl, pactl, pw-dump y easyeffects.
for nombre in ("audio_page.luau",):
    page_src = (raiz / "lib" / nombre).read_text(encoding="utf-8")
    for aguja in ("noctalia.run", "noctalia.state", "runAsync", "sh -c", "bash -c"):
        if aguja in page_src:
            sys.exit(f"{nombre} no puede usar " + aguja)

# Tailscale y Sunshine (P7): claves i18n en los dos idiomas.
claves_p7 = [
    "tailscale.title", "tailscale.back", "tailscale.refresh", "tailscale.retry",
    "tailscale.loading", "tailscale.loadingDesc", "tailscale.authPending",
    "tailscale.rootNote", "tailscale.opened",
    "tailscale.state.title", "tailscale.state.backend", "tailscale.state.running",
    "tailscale.state.stopped", "tailscale.state.needsLogin",
    "tailscale.state.needsMachineAuth", "tailscale.state.starting",
    "tailscale.state.noState", "tailscale.state.other", "tailscale.state.version",
    "tailscale.state.hostname", "tailscale.state.ip", "tailscale.state.tailnet",
    "tailscale.action.connect", "tailscale.action.disconnect",
    "tailscale.action.terminal", "tailscale.action.terminalHint",
    "tailscale.action.login", "tailscale.action.loginHint",
    "tailscale.nodes.title", "tailscale.nodes.empty", "tailscale.nodes.online",
    "tailscale.nodes.offline", "tailscale.nodes.lastSeen", "tailscale.nodes.count",
    "tailscale.error.title", "tailscale.error.missing", "tailscale.error.read",
    "tailscale.error.action", "tailscale.error.root", "tailscale.error.terminal",
    "sunshine.title", "sunshine.back", "sunshine.refresh", "sunshine.retry",
    "sunshine.loading", "sunshine.loadingDesc",
    "sunshine.service.title", "sunshine.service.active", "sunshine.service.inactive",
    "sunshine.service.unknown", "sunshine.service.version", "sunshine.service.start",
    "sunshine.service.stop", "sunshine.service.startHint", "sunshine.service.stopHint",
    "sunshine.service.note",
    "sunshine.config.title", "sunshine.config.readOnly", "sunshine.config.capture",
    "sunshine.config.encoder", "sunshine.config.outputName", "sunshine.config.sunshineName",
    "sunshine.config.empty",
    "sunshine.apps.title", "sunshine.apps.empty", "sunshine.apps.noCommand",
    "sunshine.manager.open", "sunshine.manager.openHint", "sunshine.manager.url",
    "sunshine.action.terminal", "sunshine.action.terminalHint",
    "sunshine.result.opened", "sunshine.result.started", "sunshine.result.stopped",
    "sunshine.result.terminal",
    "sunshine.error.title", "sunshine.error.action", "sunshine.error.terminal",
]
for clave in claves_p7:
    if clave not in en or clave not in es:
        sys.exit("i18n: falta la clave de P7 " + clave)
# La paridad no prueba el idioma: los bloques P7 estan en su idioma.
if en.get("tailscale.action.connect") != "Connect" or es.get("tailscale.action.connect") != "Conectar":
    sys.exit("i18n: el bloque tailscale no esta en su idioma")
if en.get("sunshine.service.active") != "Active" or es.get("sunshine.service.active") != "Activo":
    sys.exit("i18n: el bloque sunshine no esta en su idioma")

# Las paginas P7 no hablan con el host ni ejecutan; el service es el unico
# que llama a tailscale/sunshine/systemctl/kitty/xdg-open.
for nombre in ("tailscale_page.luau", "sunshine_page.luau"):
    page_src = (raiz / "lib" / nombre).read_text(encoding="utf-8")
    for aguja in ("noctalia.run", "noctalia.state", "runAsync", "sh -c", "bash -c", '"sudo"'):
        if aguja in page_src:
            sys.exit(f"{nombre} no puede usar " + aguja)
if re.search(r"#[0-9a-fA-F]{6}", (raiz / "lib/tailscale_page.luau").read_text(encoding="utf-8")):
    sys.exit("tailscale_page.luau no puede tener colores literales")
if re.search(r"#[0-9a-fA-F]{6}", (raiz / "lib/sunshine_page.luau").read_text(encoding="utf-8")):
    sys.exit("sunshine_page.luau no puede tener colores literales")

# El service P7 nunca abre el archivo de credenciales de Sunshine ni usa
# un shell: solo sunshine.conf y apps.json.
p7_service_src = (raiz / "service.luau").read_text(encoding="utf-8")
if "credentials" in p7_service_src:
    sys.exit("service.luau: P7 no puede nombrar ni leer las credenciales de Sunshine")
if '"sh"' in p7_service_src or '"bash"' in p7_service_src:
    sys.exit("service.luau: P7 no puede usar un shell")
for accion in ("tailscale", "tailscale-up", "tailscale-down",
               "tailscale-prefs", "tailscale-set", "tailscale-netcheck",
               "tailscale-ping", "tailscale-operator-terminal",
               "sunshine", "sunshine-conf-set", "sunshine-open"):
    if f'"{accion}"' not in keys_src:
        sys.exit("keys.luau: falta la accion " + accion)
    if f'["{accion}"]' not in p7_service_src and f"\t{accion} = function" not in p7_service_src:
        sys.exit("service.luau: falta la accion " + accion)

# P8d-1: claves i18n nuevas en los dos idiomas y sin claves prohibidas de
# Sunshine en el schema editable.
claves_p8d = [
    "tailscale.copied", "tailscale.prefs.title", "tailscale.prefs.acceptDns",
    "tailscale.prefs.operatorNone", "tailscale.operator.title",
    "tailscale.operator.terminal", "tailscale.netcheck.udp",
    "tailscale.netcheck.derp", "tailscale.ping.ping", "tailscale.nodes.copyIp",
    "tailscale.error.pref", "tailscale.error.netcheck", "tailscale.error.ping",
    "sunshine.service.restart", "sunshine.confirm.stop", "sunshine.confirm.restart",
    "sunshine.config.editable", "sunshine.config.backup",
    "sunshine.config.port", "sunshine.config.hintOrigin",
    "sunshine.access.selfSigned", "sunshine.access.pairing",
    "sunshine.result.confSet", "sunshine.error.restart", "sunshine.error.write",
]
for clave in claves_p8d:
    if clave not in en or clave not in es:
        sys.exit("i18n: falta la clave de P8d-1 " + clave)
if en.get("sunshine.config.editable") == es.get("sunshine.config.editable"):
    sys.exit("i18n: sunshine.config.editable no esta traducida")
if "https://localhost:47990" not in en.get("sunshine.manager.url", "") or "https://localhost:47990" not in es.get("sunshine.manager.url", ""):
    sys.exit("i18n: la URL del manager de Sunshine tiene que ser https://localhost:47990")
sun_model_src = (raiz / "lib/sunshine_model.luau").read_text(encoding="utf-8")
for prohibida in ("credentials_file", "pkey", "cert", "file_state", "log_path"):
    if prohibida not in sun_model_src:
        sys.exit("sunshine_model.luau: falta la lista de claves prohibidas (" + prohibida + ")")

# P8g: claves i18n nuevas de los fixes MEDIO (red, audio, backups, noctalia,
# keybinds, umbriel) en los dos idiomas.
claves_p8g = [
    "network.error.passwordEmpty", "network.bt.connected",
    "audio.ee.disabledHint", "audio.codec.state.running",
    "audio.codec.state.idle", "audio.codec.state.suspended",
    "audio.codec.state.unknown", "audio.codec.state.other",
    "backups.filesMore", "noctalia.error.barOrder",
    "umbriel.keybinds.releaseNone", "umbriel.noResults",
]
for clave in claves_p8g:
    if clave not in en or clave not in es:
        sys.exit("i18n: falta la clave de P8g " + clave)
if "Enter" not in es.get("network.wifi.passwordHint", "") or "Conectar" not in es.get("network.wifi.passwordHint", ""):
    sys.exit("i18n: network.wifi.passwordHint (es) debe mencionar Enter y Conectar")
if "Enter" not in en.get("network.wifi.passwordHint", ""):
    sys.exit("i18n: network.wifi.passwordHint (en) debe mencionar Enter")

# P8d-2: apps CRUD/logs y Serve/Funnel (solo lectura): claves i18n en paridad
# y contrato de acciones espejado en keys/service.
claves_p8d2 = [
    "tailscale.serve.title", "tailscale.serve.readOnly", "tailscale.serve.empty",
    "tailscale.serve.funnel", "tailscale.serve.refresh", "tailscale.error.serve",
    "sunshine.apps.add", "sunshine.apps.edit", "sunshine.apps.delete",
    "sunshine.apps.deleteAsk", "sunshine.apps.save", "sunshine.apps.cancel",
    "sunshine.apps.field.name", "sunshine.apps.field.workingDir",
    "sunshine.apps.field.detached", "sunshine.apps.field.prepCmd",
    "sunshine.apps.error.required", "sunshine.apps.error.duplicate",
    "sunshine.logs.title", "sunshine.logs.refresh", "sunshine.logs.empty",
    "sunshine.logs.count", "sunshine.error.apps", "sunshine.error.appInvalid",
    "sunshine.error.appDuplicate", "sunshine.error.appIndex", "sunshine.error.logs",
]
for clave in claves_p8d2:
    if clave not in en or clave not in es:
        sys.exit("i18n: falta la clave de P8d-2 " + clave)
if en.get("sunshine.apps.add") == es.get("sunshine.apps.add") or en.get("tailscale.serve.empty") == es.get("tailscale.serve.empty"):
    sys.exit("i18n: los bloques P8d-2 no estan traducidos")
for accion in ("tailscale-serve-status", "sunshine-app-add", "sunshine-app-save",
               "sunshine-app-delete", "sunshine-logs"):
    if f'"{accion}"' not in keys_src:
        sys.exit("keys.luau: falta la accion " + accion)
    if f'["{accion}"]' not in p7_service_src:
        sys.exit("service.luau: falta la accion " + accion)

# P8d-3/4: Serve/Funnel por puertos, flags avanzadas y Sunshine audio_sink.
claves_p8d34 = [
    "tailscale.serve.editable", "tailscale.serve.kindServe", "tailscale.serve.kindFunnel",
    "tailscale.serve.portPlaceholder", "tailscale.serve.localPlaceholder",
    "tailscale.serve.add", "tailscale.serve.addHint", "tailscale.serve.riskNote",
    "tailscale.serve.confirmServe", "tailscale.serve.confirmFunnel",
    "tailscale.serve.off", "tailscale.serve.offHint", "tailscale.serve.offConfirm",
    "tailscale.error.operator", "tailscale.error.serveArgs",
    "tailscale.error.confirm", "tailscale.error.serveAction",
    "tailscale.adv.title", "tailscale.adv.advertiseRoutes", "tailscale.adv.netfilterMode",
    "tailscale.adv.snatSubnetRoutes", "tailscale.adv.statefulFiltering",
    "tailscale.adv.routesPlaceholder", "tailscale.adv.routesHint", "tailscale.adv.apply",
    "tailscale.adv.risk", "tailscale.adv.confirm", "tailscale.adv.operatorNeeded",
    "sunshine.config.audioSink", "sunshine.config.hintAudioSink",
]
for clave in claves_p8d34:
    if clave not in en or clave not in es:
        sys.exit("i18n: falta la clave de P8d-3/4 " + clave)
if en.get("tailscale.serve.add") == es.get("tailscale.serve.add") or en.get("tailscale.adv.confirm") == es.get("tailscale.adv.confirm"):
    sys.exit("i18n: los bloques P8d-3/4 no estan traducidos")
for accion in ("tailscale-serve-set", "tailscale-serve-off", "tailscale-set-adv"):
    if f'"{accion}"' not in keys_src:
        sys.exit("keys.luau: falta la accion " + accion)
    if f'["{accion}"]' not in p7_service_src:
        sys.exit("service.luau: falta la accion " + accion)

# ── el preset shipped `b3l0w` ─────────────────────────────────────────────
# El backend lee los shipped de `<state_dir>/presets`; el plugin los trae en
# `presets/noctalia/`. Se valida el archivo: TOML valido, con la config de
# referencia y SIN lo que sanitizeDoc del backend excluye.
import tomllib

preset_path = raiz / "presets/noctalia/b3l0w.toml"
if not preset_path.exists():
    sys.exit("falta el preset shipped presets/noctalia/b3l0w.toml")
preset_doc = tomllib.loads(preset_path.read_text(encoding="utf-8"))
for tabla in ("wallpaper", "plugin_settings"):
    if tabla in preset_doc:
        sys.exit("el preset b3l0w no puede traer [" + tabla + "]")
if "account" in preset_doc.get("calendar", {}):
    sys.exit("el preset b3l0w no puede traer [calendar.account.*]")
SECRET_RE = re.compile(r"(?i)(^|[_.-])(secret|token|password|api_key|access_key|private_key|client_secret)($|[_.-])")
HOME_RE = re.compile(r"/home/[A-Za-z0-9._-]+")
preset_leaves = list(hojas(preset_doc))
if len(preset_leaves) < 300:
    sys.exit(f"el preset b3l0w tiene {len(preset_leaves)} hojas: falta la config de referencia")
for clave in preset_leaves:
    if SECRET_RE.search(clave):
        sys.exit("el preset b3l0w filtra una clave sensible: " + clave)
for clave in ("bar.bar.thickness", "bar.order", "theme.mode"):
    if clave not in preset_leaves:
        sys.exit("el preset b3l0w no trae " + clave + ": no salio de la config de referencia")
preset_text = preset_path.read_text(encoding="utf-8")
for linea in preset_text.splitlines():
    if linea.lstrip().startswith("#"):
        continue
    if HOME_RE.search(linea):
        sys.exit("el preset b3l0w trae una ruta /home/: no esta saneado")

# ── la pagina de presets no habla con el host ni escribe ──────────────────
page_src = (raiz / "lib/presets_page.luau").read_text(encoding="utf-8")
for aguja in ("noctalia.run", "noctalia.state", "runAsync", "sh -c", "bash -c"):
    if aguja in page_src:
        sys.exit("presets_page.luau no puede usar " + aguja)
if re.search(r"#[0-9a-fA-F]{6}", page_src):
    sys.exit("presets_page.luau no puede tener colores literales")

# El contrato de acciones del service y keys tiene que estar espejado: la
# pagina publica estas cinco y las cinco existen en los dos lados.
service_src = (raiz / "service.luau").read_text(encoding="utf-8")
keys_src = (raiz / "lib/keys.luau").read_text(encoding="utf-8")
for accion in ("presets", "preset-show", "preset-apply", "preset-save", "preset-delete",
               "backups", "backup-refresh", "backup-restore", "actions"):
    if f'"{accion}"' not in keys_src:
        sys.exit("keys.luau: falta la accion " + accion)
    if f'["{accion}"]' not in service_src and f"\t{accion} = function" not in service_src:
        sys.exit("service.luau: falta la accion " + accion)
# argv separado, sin shell, en las cinco llamadas al backend de presets.
for linea in service_src.splitlines():
    if '"preset"' in linea and "settings" in linea and "{ BIN" in linea:
        if '"sh"' in linea or '"bash"' in linea or '"-c"' in linea:
            sys.exit("service.luau: preset no puede pasar por un shell: " + linea.strip())

# La pagina de backups (B6) no habla con el host ni escribe.
backups_page_src = (raiz / "lib/backups_page.luau").read_text(encoding="utf-8")
for aguja in ("noctalia.run", "noctalia.state", "runAsync", "sh -c", "bash -c"):
    if aguja in backups_page_src:
        sys.exit("backups_page.luau no puede usar " + aguja)
if re.search(r"#[0-9a-fA-F]{6}", backups_page_src):
    sys.exit("backups_page.luau no puede tener colores literales")

# ── sin claves de Umbriel hardcodeadas en los modulos de la pagina ────────
# Sólo literales citados: un comentario puede nombrar un dominio. `structures`
# queda afuera porque declara el ALCANCE de raices (no campos): los campos, los
# tipos y los rangos siguen saliendo del schema.
prohibidas = ['"appearance.', '"window_rule', '"layer_rule', '"input.device', '"scratchpad']
for archivo in sorted((raiz / "lib/umbriel").glob("*.luau")):
    if archivo.name == "structures.luau":
        continue
    texto = archivo.read_text(encoding="utf-8")
    for aguja in prohibidas:
        if aguja in texto:
            sys.exit(f"{archivo.name}: clave de Umbriel hardcodeada ({aguja})")

# ── gate de glyphs (P8f): todo `glyph = "..."` existe en la fuente del host ──
# Medido en /usr/share/noctalia/assets/fonts/tabler.json (5958 glyphs). Si la
# fuente no existe (otro host), el gate se saltea con aviso, no falla.
tabler_path = pathlib.Path("/usr/share/noctalia/assets/fonts/tabler.json")
if tabler_path.exists():
    glyphs = set(json.loads(tabler_path.read_text(encoding="utf-8")).keys())
    patrones = (
        re.compile(r'(?<![A-Za-z0-9_])glyph\s*=\s*"([^"]+)"'),
        re.compile(r'ui\.glyph\(\{\s*name\s*=\s*"([^"]+)"'),
    )
    faltantes = []
    for archivo in sorted(raiz.rglob("*.luau")):
        if "types" in archivo.parts:
            continue
        for numero, linea in enumerate(archivo.read_text(encoding="utf-8").splitlines(), 1):
            for patron in patrones:
                for glyph in patron.findall(linea):
                    if glyph not in glyphs:
                        faltantes.append(f"{archivo.relative_to(raiz)}:{numero}: {glyph}")
    if faltantes:
        sys.exit("glyph inexistente en tabler.json: " + ", ".join(faltantes[:8]))
else:
    print("AVISO: sin /usr/share/noctalia/assets/fonts/tabler.json; gate de glyphs salteado")

# ── los chunks: host stub + modulos inlineados + spec ─────────────────────
stub = (raiz / "tests/host_stub.luau").read_text(encoding="utf-8")
REQUIRE = re.compile(r'^local \w+ = require\("\./[a-z_/]+\.luau"\)\n', re.M)

def inline_lib(archivo, global_):
    src = (raiz / "lib" / f"{archivo}.luau").read_text(encoding="utf-8")
    if src.startswith("--!strict\n"):
        src = src[len("--!strict\n"):]
    src = REQUIRE.sub("", src)
    return f"-- mod {archivo}\n{global_} = (function()\n{src}\nend)()\n"

def inline_entry(nombre):
    src = (raiz / nombre).read_text(encoding="utf-8")
    if src.startswith("--!strict\n"):
        src = src[len("--!strict\n"):]
    return f"-- entry {nombre}\n{REQUIRE.sub('', src)}\n"

BASE = [("keys", "keys"), ("tokens", "tokens"), ("theme", "theme"), ("layout", "layout"),
        ("ui", "kit"), ("prefs", "prefs"), ("home", "home")]
UMBRIEL = [("umbriel/pager", "pager"), ("umbriel/labels", "umbLabels"), ("umbriel/schema", "umbSchema"), ("umbriel/structures", "umbStructures"),
           ("umbriel/controls", "umbControls"), ("umbriel/page", "umbPage"),
           ("umbriel/structure_page", "structPage"), ("umbriel/keybinds", "umbKeybinds"),
           ("umbriel/chord", "chordMod"), ("umbriel/actions", "umbActions"),
           ("umbriel/keybinds_page", "kbPage"), ("umbriel/presets", "umbPresets"),
           ("presets_page", "prPage"), ("umbriel/backups", "umbBackups"),
           ("backups_page", "bkPage"), ("umbriel/matches", "umbMatches"), ("umbriel/apps", "appsModel"),
           ("store", "storeMod"), ("updates", "updatesMod"),
           ("store_page", "storePage"), ("updates_page", "updPage"),
           ("noctalia/model", "noctaliaModel"), ("noctalia_page", "noctaliaPage"),
           ("network_model", "netModel"), ("network_page", "netPage"),
           ("audio_model", "audioModel"), ("audio_page", "audioPage"),
           ("tailscale_model", "tailscaleModel"), ("tailscale_page", "tailscalePage"),
           ("sunshine_model", "sunshineModel"), ("sunshine_page", "sunshinePage")]

FIXTURE = (raiz / "tests/umbriel_fixture.luau").read_text(encoding="utf-8")
if 'umbFixture =' not in FIXTURE:
    sys.exit("umbriel_fixture.luau no define umbFixture")

def chunk(destino, modulos, spec, extra=""):
    partes = [stub]
    for archivo, global_ in modulos:
        partes.append(inline_lib(archivo, global_))
    # `schema`, `controls` y `page` hacen `require("./labels.luau")`; el arnes
    # le quita el require y expone el modulo como global `labels`.
    if any(archivo == "umbriel/labels" for archivo, _ in modulos):
        extra = "labels = umbLabels\n" + extra
    if extra:
        partes.append(extra)
    partes.append((raiz / "tests" / spec).read_text(encoding="utf-8"))
    (tmp / destino).write_text("\n".join(partes), encoding="utf-8")

chunk("spec_home.luau", BASE + UMBRIEL + [("screen", "screen")], "home_cards_spec.luau",
      extra='TARGETS = require("./targets")\nstructures = umbStructures\nactionList = umbActions\nmatches = umbMatches\n')
chunk("spec_umbriel.luau", BASE + UMBRIEL + [("screen", "screen")], "umbriel_page_spec.luau",
      extra='structures = umbStructures\nactionList = umbActions\nmatches = umbMatches\n')
chunk("spec_structures.luau", [("umbriel/structures", "umbStructures")], "structures_spec.luau")
# bordes del tester (entradas raras): mismo modulo puro
chunk("spec_b3_edge.luau", [("umbriel/structures", "umbStructures")], "b3_edge_spec.luau")
chunk("spec_structure_page.luau", BASE + UMBRIEL + [("screen", "screen")], "structure_page_spec.luau",
      extra='structures = umbStructures\nactionList = umbActions\nmatches = umbMatches\n')
chunk("spec_service.luau",
      [("keys", "keys"), ("store", "store"), ("updates", "updates"),
       ("umbriel/labels", "umbLabels"), ("umbriel/schema", "umbSchema"),
       ("umbriel/structures", "umbStructures"),
       ("umbriel/presets", "presets"), ("umbriel/backups", "backups"),
       ("umbriel/actions", "umbActions"), ("umbriel/matches", "umbMatches"), ("umbriel/apps", "appsModel"),
       ("noctalia/model", "noctaliaModel"), ("network_model", "netModel"),
       ("audio_model", "audioModel")],
      "service_spec.luau",
      extra=inline_entry("service.luau"))
chunk("spec_keybinds.luau", [("umbriel/keybinds", "umbKeybinds")], "keybinds_spec.luau")
chunk("spec_actions.luau", [("umbriel/actions", "umbActions")], "actions_spec.luau",
      extra='actionList = umbActions\n')
chunk("spec_matches.luau", [("umbriel/matches", "umbMatches")], "matches_spec.luau",
      extra='umbMatches = umbMatches\n')
chunk("spec_apps.luau", [("umbriel/apps", "umbApps")], "apps_spec.luau",
      extra='appsModel = umbApps\n')
chunk("spec_presets.luau", [("umbriel/presets", "umbPresets")], "presets_spec.luau",
      extra='presets = umbPresets\n')
chunk("spec_presets_page.luau",
      [("tokens", "tokens"), ("theme", "theme"), ("layout", "layout"), ("ui", "kit"),
       ("umbriel/pager", "pager"), ("umbriel/presets", "umbPresets"), ("presets_page", "prPage")],
      "presets_page_spec.luau",
      extra='presets = umbPresets\npresetsPage = prPage\n')
chunk("spec_keybinds_page.luau",
      BASE + UMBRIEL + [("screen", "screen")],
      "keybinds_page_spec.luau",
      extra='structures = umbStructures\nactionList = umbActions\nkeybinds = umbKeybinds\nkeybindsPage = kbPage\npresets = umbPresets\npresetsPage = prPage\nbackups = umbBackups\nbackupsPage = bkPage\nmatches = umbMatches\n')
chunk("spec_backups.luau", [("umbriel/backups", "umbBackups")], "backups_spec.luau",
      extra='backups = umbBackups\n')
chunk("spec_backups_page.luau",
      [("tokens", "tokens"), ("theme", "theme"), ("layout", "layout"), ("ui", "kit"),
       ("umbriel/pager", "pager"), ("umbriel/backups", "umbBackups"), ("backups_page", "bkPage")],
      "backups_page_spec.luau",
      extra='backups = umbBackups\nbackupsPage = bkPage\n')
chunk("spec_trial_banner.luau", BASE + UMBRIEL + [("screen", "screen")],
      "trial_banner_spec.luau",
      extra='structures = umbStructures\nactionList = umbActions\nkeybinds = umbKeybinds\nkeybindsPage = kbPage\npresets = umbPresets\npresetsPage = prPage\nbackups = umbBackups\nbackupsPage = bkPage\nmatches = umbMatches\n')
# P8b: labels descriptivos, schema enriquecido, controles por tipo y pagina.
chunk("spec_labels.luau", [("umbriel/labels", "umbLabels")], "labels_spec.luau")
chunk("spec_pager.luau", [("tokens", "tokens"), ("theme", "theme"), ("umbriel/pager", "pager")], "pager_spec.luau", extra=FIXTURE)
chunk("spec_schema.luau", [("umbriel/labels", "umbLabels"), ("umbriel/schema", "umbSchema")],
      "schema_spec.luau", extra=FIXTURE)
chunk("spec_controls.luau",
      [("tokens", "tokens"), ("theme", "theme"), ("umbriel/labels", "umbLabels"),
       ("umbriel/chord", "chordMod"), ("umbriel/schema", "umbSchema"),
       ("umbriel/controls", "umbControls")],
      "controls_spec.luau", extra=FIXTURE)
chunk("spec_page.luau", BASE + UMBRIEL + [("screen", "screen")], "page_spec.luau",
      extra=FIXTURE + '\nstructures = umbStructures\nactionList = umbActions\nmatches = umbMatches\n')
# design system de espaciado: tokens.gap + primitivas de lib/ui.luau
chunk("spec_spacing.luau", [("tokens", "tokens"), ("theme", "theme"), ("ui", "kit")],
      "spacing_spec.luau")
chunk("spec_store.luau", [("store", "storeModel"), ("updates", "updatesModel")],
      "store_spec.luau")
chunk("spec_store_page.luau", BASE + UMBRIEL + [("screen", "screen")],
      "store_page_spec.luau",
      extra='storeModel = storeMod\nupdatesModel = updatesMod\n')
chunk("spec_noctalia.luau", [("noctalia/model", "noctaliaModel")],
      "noctalia_spec.luau")
chunk("spec_noctalia_page.luau",
      [("tokens", "tokens"), ("theme", "theme"), ("layout", "layout"), ("ui", "kit"),
       ("umbriel/pager", "pager"), ("noctalia/model", "noctaliaModel"), ("noctalia_page", "noctaliaPage")],
      "noctalia_page_spec.luau",
      extra='noctaliaModel = noctaliaModel\n')
chunk("spec_service_store.luau",
      [("keys", "keys"), ("store", "store"), ("updates", "updates"),
       ("noctalia/model", "noctaliaModel"), ("network_model", "netModel"),
       ("audio_model", "audioModel")],
      "service_store_spec.luau",
      extra=inline_entry("service.luau"))
# Red (P2): el modelo puro, la pagina y el service de red.
chunk("spec_network_model.luau", [("network_model", "netModel")],
      "network_model_spec.luau",
      extra='netModel = netModel\n')
chunk("spec_network_page.luau", BASE + UMBRIEL + [("screen", "screen")],
      "network_page_spec.luau",
      extra='netModel = netModel\nnetPage = netPage\n')
chunk("spec_service_network.luau",
      [("keys", "keys"), ("network_model", "netModel"), ("audio_model", "audioModel")],
      "service_network_spec.luau",
      extra=inline_entry("service.luau"))
# Audio (P3): el modelo puro, la pagina y el service de audio.
chunk("spec_audio_model.luau", [("audio_model", "audioModel")],
      "audio_model_spec.luau",
      extra='audioModel = audioModel\n')
chunk("spec_audio_page.luau", BASE + UMBRIEL + [("screen", "screen")],
      "audio_page_spec.luau",
      extra='audioModel = audioModel\naudioPage = audioPage\n')
chunk("spec_service_audio.luau",
      [("keys", "keys"), ("network_model", "netModel"), ("audio_model", "audioModel")],
      "service_audio_spec.luau",
      extra=inline_entry("service.luau"))
# Tailscale y Sunshine (P7): modelos puros, paginas y service.
chunk("spec_tailscale_model.luau", [("tailscale_model", "tailscaleModel")],
      "tailscale_model_spec.luau",
      extra='tailscaleModel = tailscaleModel\n')
chunk("spec_tailscale_page.luau", BASE + UMBRIEL + [("screen", "screen")],
      "tailscale_page_spec.luau",
      extra='tailscaleModel = tailscaleModel\ntailscalePage = tailscalePage\n')
chunk("spec_service_tailscale.luau",
      [("keys", "keys"), ("network_model", "netModel"), ("audio_model", "audioModel"),
       ("tailscale_model", "tailscaleModel"), ("sunshine_model", "sunshineModel")],
      "service_tailscale_spec.luau",
      extra=inline_entry("service.luau"))
chunk("spec_sunshine_model.luau", [("sunshine_model", "sunshineModel")],
      "sunshine_model_spec.luau",
      extra='sunshineModel = sunshineModel\n')
chunk("spec_sunshine_page.luau", BASE + UMBRIEL + [("screen", "screen")],
      "sunshine_page_spec.luau",
      extra='sunshineModel = sunshineModel\nsunshinePage = sunshinePage\n')
chunk("spec_service_sunshine.luau",
      [("keys", "keys"), ("network_model", "netModel"), ("audio_model", "audioModel"),
       ("tailscale_model", "tailscaleModel"), ("sunshine_model", "sunshineModel")],
      "service_sunshine_spec.luau",
      extra=inline_entry("service.luau"))
PYGEN

total_ok=0
total_fallas=0
for spec in spec_home spec_umbriel spec_structures spec_b3_edge spec_structure_page spec_service spec_keybinds spec_actions spec_matches spec_apps spec_keybinds_page spec_presets spec_presets_page spec_backups spec_backups_page spec_trial_banner spec_spacing spec_store spec_store_page spec_service_store spec_noctalia spec_noctalia_page spec_network_model spec_network_page spec_service_network spec_audio_model spec_audio_page spec_service_audio spec_tailscale_model spec_tailscale_page spec_service_tailscale spec_sunshine_model spec_sunshine_page spec_service_sunshine spec_labels spec_pager spec_schema spec_controls spec_page; do
	if ! luau-compile --binary "$tmp/$spec.luau" >/dev/null 2>"$tmp/compile.err"; then
		echo "el chunk $spec no compila:"
		cat "$tmp/compile.err"
		exit 1
	fi
	# `|| true`: un spec con fallas termina en `error()` y, con `set -e`, el
	# runner moria ANTES de imprimir su TOTAL (el veredicto se perdia).
	salida="$(luau "$tmp/$spec.luau" 2>&1 || true)"
	echo "$salida"
	linea="$(echo "$salida" | sed -n 's/^TOTAL: \([0-9]*\) ok, \([0-9]*\) fallas$/\1 \2/p' | tail -1)"
	if [ -z "$linea" ]; then
		echo "el chunk $spec no imprimio su TOTAL"
		exit 1
	fi
	total_ok=$((total_ok + $(echo "$linea" | cut -d' ' -f1)))
	total_fallas=$((total_fallas + $(echo "$linea" | cut -d' ' -f2)))
done

echo "SUITE: $total_ok ok, $total_fallas fallas"
if [ "$total_fallas" -ne 0 ]; then
	exit 1
fi
