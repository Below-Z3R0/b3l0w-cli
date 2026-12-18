# Mantenimiento y releases

Este documento es para quien publica b3l0w: compilar, empaquetar, firmar y publicar.
El usuario final no lo necesita; para eso está el [README](../README.md).

## La regla

Todo release se firma **antes** de publicarse. Sin `SHA256SUMS.asc` no hay release:
`b3l0w install` y `b3l0w update --self` verifican la firma y se niegan a instalar
(fail-closed).

La clave privada nunca sale de `~/.gnupg-b3l0w`: no va a CI, ni al repo, ni a un log.

## Compilar

```bash
go build -ldflags "-X github.com/Below-Z3R0/b3l0w-cli/internal/version.Version=vX.Y.Z" \
  -o b3l0w ./cmd/b3l0w
# Extensiones del CLI para desarrollo, en el directorio del usuario (el
# paquete b3l0w-cli las instala en /usr/lib/b3l0w/plugins):
go build -o ~/.local/lib/b3l0w/plugins/b3l0w-we      ./cmd/b3l0w-we
go build -o ~/.local/lib/b3l0w/plugins/b3l0w-docker  ./cmd/b3l0w-docker
go build -o ~/.local/lib/b3l0w/plugins/b3l0w-anilist ./cmd/b3l0w-anilist
go build -o ~/.local/lib/b3l0w/plugins/b3l0w-ytmusic ./cmd/b3l0w-ytmusic
go build -o ~/.local/lib/b3l0w/plugins/b3l0w-settings ./cmd/b3l0w-settings
go test ./...
bash scripts/smoke-test.sh ./b3l0w
```

Los plugins se construyen **por separado**: `go build -o ARCHIVO ./cmd/x ./cmd/y`
falla porque no puede escribir dos paquetes en un mismo archivo.

La versión no se escribe en el código: `internal/version.Version` vale `dev` y el
`-X` del build la inyecta. El binario publicado dice `b3l0w vX.Y.Z`.

## Qué verifica el instalador

1. `gpg --verify SHA256SUMS.asc SHA256SUMS` con la clave embebida y un keyring temporal.
2. `sha256(asset)` contra la línea de `SHA256SUMS`.
3. Que el asset responda `version`.
4. Recién ahí se mueve a `~/.local/bin`.

`b3l0w install --insecure` salta la verificación para un release viejo.
`update --self` no tiene esa bandera: un binario sin firma no reemplaza al que corre.

`update --self` busca el release más nuevo con tag `v*`, no `/releases/latest`: el repo
también publica los paquetes del escritorio (`desktop-*`) y ese release queda como
"latest" sin tener el binario.

## Publicar un release

Los scripts de mantenedor viven en el repo **`Manteiner`** (`release/`), no acá:
necesitan la clave privada y este repo se publica como paquete.

```bash
export GNUPGHOME="$HOME/.gnupg-b3l0w"
bash release/release.sh Below-Z3R0/<repo> <tag> <asset>...
```

El script calcula `SHA256SUMS`, lo firma, verifica la firma y **recién entonces** crea
el release y sube los tres archivos juntos. Si la firma falla, no se publica nada: el
release nunca existe sin firma.

Para firmar un release ya publicado:

```bash
bash release/sign-release.sh Below-Z3R0/<repo> <tag>
```

Si el pinentry no aparece en una sesión con escritorio:

```bash
gpg-connect-agent updatestartuptty /bye
```

El agente hereda el `DISPLAY`/Wayland actual y el pinentry se dibuja.

## Gate de release

```bash
b3l0w doctor
b3l0w update --check
```

Los dos tienen que decir "firmado", no "SIN FIRMA". Es el chequeo que evita anunciar
un release que después no se instala.

## Empaquetado

Este repo solo empaqueta **su propio binario**. Los paquetes de la distro (Noctalia,
Umbriel, Calamares, keyring, vkBasalt, Millennium, Heronite, boot-preview,
kitty-shapes) viven en el repo **`Manteiner`**, con su workflow de build.

```
packaging/
  assets/            iconos y .desktop del CLI
  b3l0w-cli/         compila este repo
```

```bash
# construir el paquete del CLI
cd packaging/b3l0w-cli
rsync -a --exclude .git --exclude packaging ../../ src/
makepkg -f
```

Para publicar en `b3l0w-packages`:

```bash
bash <ruta-al-repo-Manteiner>/release/repo-publish.sh --push <archivos>.pkg.tar.zst
```

El script reemplaza los symlinks `b3l0w.db` / `b3l0w.files` por copias reales:
`raw.githubusercontent` no sigue symlinks y pacman recibiría el texto del enlace.

## Firmas

```
Fingerprint:   9AE2 C00A D3A9 A647 06A4  335C C6E1 D74A 0783 3042
Vence:         2031-11-05
Clave pública: keys/b3l0w.asc
```

La clave privada vive en `~/.gnupg-b3l0w`, en el equipo del mantenedor; el backup va
cifrado a un medio offline. El `.gitignore` de `keys/` bloquea `*.gpg`, `*-secret*` y
`*-revoke*` para que un `git add -A` no los suba.

Generar la clave (una sola vez):

```bash
bash release/gen-signing-key.sh
```

Crea un `GNUPGHOME` dedicado, una clave RSA 4096 solo de firma con vencimiento a 5
años, el certificado de revocación y un backup cifrado.

## Otros releases

| Artefacto | Dónde se publica | Se firma con |
|---|---|---|
| Paquete pacman | `b3l0w-packages` (`repo-add --sign`) | clave de release |
| Plugin de Noctalia | repo `b3l0w-plugins` (commit en `main`) | no aplica: es un repo git |
| Servicio Docker | GHCR, vía `app.yml` | digest + attestation de GitHub |
| ISO | release de `b3l0w-iso`, en trozos | `release.sh` |

Los plugins no llevan `SHA256SUMS.asc`: Noctalia clona el repo y verifica por git.
