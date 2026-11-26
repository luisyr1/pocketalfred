#!/bin/bash
# Instala Hermes Agent (Nous Research) para el usuario actual. Se ejecuta EN el
# teléfono, sin root. Reproduce lo que funcionó en postmarketOS edge (Alpine
# musl, aarch64) el 2026-11-25 con Hermes v0.23.4:
#
#   - Requisitos del sistema (instalar/01-paquetes.sh): bash, git, curl,
#     ca-certificates y libstdc++. tar puede ser el de busybox. No hace falta
#     compilador: todas las ruedas nativas existen para musllinux aarch64.
#   - Instalador oficial, descargado, guardado y comprobado por sha256 antes de
#     ejecutarlo. Se ejecutan sus etapas una a una (--stage), sin "setup" ni
#     "gateway": no pide sudo, no crea servicios de systemd ni inicia sesión en
#     ningún proveedor. Al no usar la "escalera" completa tampoco escribe el
#     recibo de instalación (telemetry/shared_metrics/pending_installs).
#   - Canal stable (la última versión con etiqueta), sin Chromium ni cua-driver
#     (no hay builds para musl). pm trae su propio uv 0.13.5, Python 3.14 y
#     Node 26 (unofficial-builds linux-arm64-musl), npm, pnpm y ripgrep.
#
# Resultado: código en ~/.hermes/hermes-agent, lanzador en ~/.local/bin/hermes
# (el instalador añade ~/.local/bin al PATH en ~/.bashrc y ~/.profile) y todos
# los datos en ~/.hermes, que se deja en 700. Ocupa unos 2 GB.
#
# Ejecútalo en primer plano (una sesión ssh normal o una terminal del
# teléfono). Un intento lanzado con nohup y desconectado murió a medias; si se
# corta, basta con volver a ejecutarlo: cada etapa es idempotente.
#
# Variables:
#   HERMES_INSTALL_SHA256  sha256 esperado del instalador. Por defecto, el del
#                          instalador revisado; vacío para aceptar cualquiera
#                          (y entonces léelo antes: se guarda en la caché).
set -euo pipefail

url="https://hermes-agent.nousresearch.com/install.sh"
revisado="c73dad4dcf7c9ecadb98578e28cc763d23d7be3fa1b513545319038795493214"
esperado="${HERMES_INSTALL_SHA256-$revisado}"
cache="$HOME/.cache/pocketalfred"
instalador="$cache/hermes-install.sh"

for c in bash git curl; do
    command -v "$c" >/dev/null || { echo "Falta $c: ejecuta antes instalar/01-paquetes.sh" >&2; exit 1; }
done
ls /usr/lib/libstdc++.so.6* /lib/libstdc++.so.6* >/dev/null 2>&1 \
    || { echo "Falta libstdc++ (apk add libstdc++)" >&2; exit 1; }

mkdir -p "$cache"
curl -fsSL -o "$instalador.nuevo" "$url"
suma=$(sha256sum "$instalador.nuevo" | cut -d' ' -f1)
echo "instalador: $suma"
if [ -n "$esperado" ] && [ "$suma" != "$esperado" ]; then
    echo "El instalador ha cambiado respecto al revisado ($esperado)." >&2
    echo "Léelo ($instalador.nuevo) y, si está bien, repite con HERMES_INSTALL_SHA256=$suma" >&2
    exit 1
fi
mv -f "$instalador.nuevo" "$instalador"

umask 077
mkdir -p "$HOME/.hermes"
chmod 700 "$HOME/.hermes"

inicio=$(date +%s)
for etapa in prerequisites repository venv python-deps config products complete; do
    t0=$(date +%s)
    echo "== $etapa"
    bash "$instalador" --stage "$etapa" --non-interactive \
        --skip-browser --skip-computer-use --verbose
    echo "== $etapa: $(( $(date +%s) - t0 )) s"
done
echo "duración total: $(( $(date +%s) - inicio )) s"

# Permisos: el instalador deja config.yaml en 644 y algunos directorios en 755;
# con ~/.hermes en 700 nadie más entra, pero se cierra también config.yaml.
chmod 700 "$HOME/.hermes"
chmod 600 "$HOME/.hermes/config.yaml" "$HOME/.hermes/.env"

export PATH="$HOME/.local/bin:$PATH"
hermes --version
# Aislamiento: no tomar prestadas sesiones de otras herramientas (por ejemplo
# un login de Codex ya presente) ni comprobar actualizaciones por su cuenta.
hermes config set auth.adopt_external_logins false
hermes config set updates.check false
# Telemetría: viene apagada (telemetry.shared_metrics.enabled/send: false).
grep -A3 '^telemetry:' "$HOME/.hermes/config.yaml" || true
du -sh "$HOME/.hermes"
# "doctor" avisa de que no hay proveedor con sesión iniciada; no es un fallo.
hermes doctor || true
echo
echo "Inicio de sesión (lo hace el dueño, en el teléfono):"
echo "  hermes auth add openai-codex     # código de dispositivo, suscripción de ChatGPT"
echo "  hermes model                     # elegir proveedor y modelo de Codex"
echo "  hermes auth status openai-codex"
echo '  hermes -z "Di hola"'
