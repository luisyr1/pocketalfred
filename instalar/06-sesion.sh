#!/bin/sh
# Instala la sesión propia de pocketAlfred (sesion/) como una opción más de la pantalla de
# acceso, SIN cambiar la sesión por defecto. Se ejecuta EN el teléfono, como el usuario normal;
# usa sudo solo para copiar ficheros NUEVOS bajo /usr/local. Ver docs/SESION.md.
#
# Para el usuario (sin sudo):
#   ~/.local/lib/pocketalfred/sesion/ayudante.py, pocketalfred-shell    (los arrancan las unidades)
#   ~/.local/lib/pocketalfred/sesion/sesionconf.py                      (sesion.conf y la forma del PIN)
#   ~/.local/lib/pocketalfred/sesion/verificar.py                       (PAM, para el bloqueo)
#   ~/.local/lib/pocketalfred/sesion/conf.sh, teclado.sh                (sesion.conf, teclado)
#   ~/.local/lib/pocketalfred/sesion/feedback-mudo.py                   (teclado sin sonido; solo el
#                                                                        teclado va mudo: las apps suenan
#                                                                        por el servidor del usuario)
#   ~/.config/autostart/org.gnome.Evolution-alarm-notify.desktop       (si existe en el sistema:
#     la misma entrada con pocketAlfred en NotShowIn; ver «Teclado sin sonido» en
#     docs/SESION.md)
#   ~/.config/xdg-desktop-portal/pocketalfred-portals.conf             (portales de la sesión)
#   ~/.config/pocketalfred/sesion.conf     (solo si no existe: copia de sesion.conf.ejemplo,
#                                           con el bloqueo DESACTIVADO)
# Al arrancar la sesión, teclado.sh crea ~/.config/dconf/pocketalfred y
# ~/.config/pocketalfred/dconf/ (el teclado en español solo para stevia en esta sesión).
# Para el sistema (sudo, solo ficheros nuevos en /usr/local):
#   /usr/local/bin/pocketalfred-session                                 (lo ejecuta greetd)
#   /usr/local/share/wayland-sessions/pocketalfred.desktop             (opción de la pantalla de acceso)
#   /usr/local/share/gnome-session/sessions/pocketalfred.session
#   /usr/local/lib/systemd/user/org.pocketalfred.Shell.{service,target}, org.pocketalfred.Ayudante.service,
#     org.pocketalfred.Teclado.service (stevia), org.pocketalfred.Polkit.service (mate-polkit)
#   /usr/local/lib/systemd/user/<instancia>.target.d/session.conf  (drop-in de la unidad de gnome-session
#     de esta sesión; en el repositorio, systemd/gnome-session-pocketalfred.target.d/)
#
# Qué NO hace: no elige la sesión, no toca greetd, phrog, /etc/pam.d, el dconf del sistema
# ni el del usuario, el phoc ni el Phosh del sistema, no reinicia nada, no instala paquetes y
# no activa el bloqueo. Todo lo que usa la sesión (phoc, gnome-session,
# gnome-settings-daemon, phosh-osk-stevia, py3-dbus, py3-gobject3, Qt) ya está instalado con
# Phosh y el prototipo; si falta algo, lo dice y para. layer-shell-qt (bloqueo y diálogo de
# red) y mate-polkit (diálogo de administrador) son de 01-paquetes.sh: sin ellos la sesión
# funciona igual, sin esas partes (lo avisa).
#
# Si un fichero de destino ya existe y no lo instaló este script, no lo sobrescribe y para.
# La lista de lo instalado queda en $XDG_DATA_HOME/pocketalfred/instalado/sesion.lista.
#
# Deshacer (vuelve todo a como estaba; Phosh no se ha tocado):
#   sh 06-sesion.sh --quitar
# Quita también el perfil de dconf del teclado y sesion.conf si sigue igual que el ejemplo
# (si lo has cambiado, lo deja y lo dice).
# Si phrog recuerda pocketAlfred como última sesión, elige Phosh una vez en la pantalla de acceso.
#
# Copiar desde el ordenador (SSH_OPTS con las opciones de ssh, p. ej. -i <clave>;
# POCKETALFRED_TELEFONO, el destino SSH: ver instalar/desde-ordenador.sh):
#   tar cf - sesion | ssh $SSH_OPTS "$POCKETALFRED_TELEFONO" 'mkdir -p ~/pocketalfred-proto && tar xf - -C ~/pocketalfred-proto'
#   scp $SSH_OPTS instalar/06-sesion.sh "$POCKETALFRED_TELEFONO":pocketalfred-instalar/
#   ssh $SSH_OPTS "$POCKETALFRED_TELEFONO" 'sh ~/pocketalfred-instalar/06-sesion.sh'
#
# Variables: ORIGEN (por defecto ~/pocketalfred-proto/sesion).
#
# AVISO DE AUDIO (Pixel 9 Pro XL y teléfonos parecidos): los altavoces de este port no tienen
# firmware de protección. El port actual pone un techo de volumen en hardware: suena flojo a
# propósito y NO hay que compensarlo (ni subiendo el límite ni amplificando por software). En
# otro port u otro teléfono sin ese límite, reproducir sonido a volumen normal puede dañar los
# altavoces. pocketAlfred no reproduce audio y en su sesión el teclado va mudo, pero no controla
# lo que hagan otras apps.
set -eu

ORIGEN="${ORIGEN:-$HOME/pocketalfred-proto/sesion}"
LIB="$HOME/.local/lib/pocketalfred/sesion"
PORTALES="${XDG_CONFIG_HOME:-$HOME/.config}/xdg-desktop-portal"
INST="${XDG_DATA_HOME:-$HOME/.local/share}/pocketalfred/instalado"
LISTA="$INST/sesion.lista"
UNIDADES=/usr/local/lib/systemd/user
# Unidad de gnome-session para esta sesión (plantilla gnome-session@.target).
INSTANCIA="gnome-session@pocketalfred"
CONF="${XDG_CONFIG_HOME:-$HOME/.config}/pocketalfred/sesion.conf"
DCONF_PA="${XDG_CONFIG_HOME:-$HOME/.config}/dconf/pocketalfred"
PERFIL_PA="${XDG_CONFIG_HOME:-$HOME/.config}/pocketalfred/dconf"

[ "$(id -u)" -ne 0 ] || { echo "Ejecútalo como el usuario normal, no como root." >&2; exit 1; }

# Pares "origen destino" de los ficheros del sistema (relativos a $ORIGEN/sistema).
SISTEMA="pocketalfred-session /usr/local/bin/pocketalfred-session
pocketalfred.desktop /usr/local/share/wayland-sessions/pocketalfred.desktop
pocketalfred.session /usr/local/share/gnome-session/sessions/pocketalfred.session
systemd/org.pocketalfred.Shell.service $UNIDADES/org.pocketalfred.Shell.service
systemd/org.pocketalfred.Shell.target $UNIDADES/org.pocketalfred.Shell.target
systemd/org.pocketalfred.Ayudante.service $UNIDADES/org.pocketalfred.Ayudante.service
systemd/org.pocketalfred.Teclado.service $UNIDADES/org.pocketalfred.Teclado.service
systemd/org.pocketalfred.Polkit.service $UNIDADES/org.pocketalfred.Polkit.service
systemd/gnome-session-pocketalfred.target.d/session.conf $UNIDADES/$INSTANCIA.target.d/session.conf"

if [ "${1:-}" = "--quitar" ]; then
    [ -f "$LISTA" ] || { echo "No hay $LISTA: no hay nada instalado por este script."; exit 0; }
    while read -r f; do
        case "$f" in
            /usr/local/*) [ -e "$f" ] && sudo rm -f "$f" && echo "quitado $f" ;;
            "$HOME"/*) [ -e "$f" ] && rm -f "$f" && echo "quitado $f" ;;
        esac
    done < "$LISTA"
    # sesion.conf: solo si sigue como se instaló (si no, son preferencias del usuario).
    if [ -f "$CONF" ] && [ -f "$INST/sesion.conf.instalado" ]; then
        if cmp -s "$CONF" "$INST/sesion.conf.instalado"; then
            rm -f "$CONF" && echo "quitado $CONF"
        else
            echo "$CONF tiene cambios tuyos: se queda (bórralo a mano si quieres)."
        fi
    fi
    rm -f "$INST/sesion.conf.instalado"
    rmdir "$(dirname "$CONF")" 2>/dev/null || true
    # Lo que crea teclado.sh al arrancar la sesión (no está en la lista).
    [ -e "$DCONF_PA" ] && rm -f "$DCONF_PA" && echo "quitado $DCONF_PA"
    [ -d "$PERFIL_PA" ] && rm -rf "$PERFIL_PA" && echo "quitado $PERFIL_PA/"
    sudo rmdir "$UNIDADES/$INSTANCIA.target.d" 2>/dev/null || true
    for d in "$UNIDADES" /usr/local/lib/systemd /usr/local/share/gnome-session/sessions \
             /usr/local/share/gnome-session /usr/local/share/wayland-sessions; do
        sudo rmdir "$d" 2>/dev/null || true   # solo si quedan vacías
    done
    rmdir "$LIB" 2>/dev/null || true
    rmdir "${XDG_CONFIG_HOME:-$HOME/.config}/autostart" 2>/dev/null || true
    rm -f "$LISTA"
    systemctl --user daemon-reload 2>/dev/null || true
    echo "Sesión pocketAlfred quitada. La pantalla de acceso ya no la ofrece."
    exit 0
fi

[ -f "$ORIGEN/ayudante.py" ] && [ -d "$ORIGEN/sistema" ] \
    || { echo "No encuentro $ORIGEN (mira la cabecera de este script)." >&2; exit 1; }

# 1. Lo que la sesión necesita y ya debería estar (no se instala nada).
falta=""
for b in phoc gnome-session phosh-osk-stevia python3 /usr/lib/qt6/bin/qmlscene; do
    command -v "$b" >/dev/null 2>&1 || [ -x "$b" ] || falta="$falta $b"
done
for u in org.gnome.SettingsDaemon.Rfkill org.gnome.SettingsDaemon.Datetime \
         org.gnome.SettingsDaemon.Housekeeping org.gnome.SettingsDaemon.Wwan; do
    [ -f "/usr/lib/systemd/user/$u.target" ] || falta="$falta $u.target"
done
command -v dconf >/dev/null 2>&1 || echo "Aviso: sin dconf, el teclado en pantalla irá con la distribución del usuario." >&2
python3 -I -c 'import dbus, dbus.mainloop.glib, gi; gi.require_version("Gio", "2.0"); from gi.repository import Gio, GLib' \
    2>/dev/null || falta="$falta py3-dbus/py3-gobject3"
[ -x "$HOME/pocketalfred-proto/lanzar.sh" ] || falta="$falta ~/pocketalfred-proto/lanzar.sh(03-shell.sh)"
[ -f "$HOME/.local/lib/pocketalfred/nucleo/puente.py" ] || falta="$falta puente.py(04-nucleo.sh)"
if [ -n "$falta" ]; then
    echo "Falta:$falta" >&2
    echo "No se instala nada. Instálalo antes (01-paquetes.sh, 03-shell.sh, 04-nucleo.sh)." >&2
    exit 1
fi

umask 077
mkdir -p "$INST" "$LIB" "$PORTALES"
chmod 700 "$INST"
touch "$LISTA"
apunta() { grep -qxF "$1" "$LISTA" || echo "$1" >> "$LISTA"; }

# Opcionales: sin ellos, la sesión va igual pero sin esa parte.
[ -f /usr/lib/qt6/plugins/wayland-shell-integration/liblayer-shell.so ] \
    || echo "Aviso: sin layer-shell-qt no hay pantalla de bloqueo ni diálogo de red (01-paquetes.sh)." >&2
[ -x /usr/libexec/polkit-mate-authentication-agent-1 ] \
    || echo "Aviso: sin mate-polkit no hay diálogo de contraseña de administrador (01-paquetes.sh)." >&2
[ -f "$HOME/pocketalfred-proto/capa.qml" ] \
    || echo "Aviso: falta ~/pocketalfred-proto/capa.qml (desde-ordenador.sh shell): sin bloqueo." >&2

# 2. Parte del usuario.
for f in ayudante.py sesionconf.py pocketalfred-shell verificar.py conf.sh teclado.sh feedback-mudo.py; do
    install -m 700 "$ORIGEN/$f" "$LIB/$f"
    apunta "$LIB/$f"
done
# sesion.conf: solo si no existe (nunca se pisan las preferencias del usuario).
if [ ! -e "$CONF" ]; then
    mkdir -p "$(dirname "$CONF")"
    install -m 600 "$ORIGEN/sesion.conf.ejemplo" "$CONF"
    install -m 600 "$ORIGEN/sesion.conf.ejemplo" "$INST/sesion.conf.instalado"
    echo "  creado $CONF (bloqueo = no)"
else
    echo "  $CONF ya existe: no se toca"
fi
p="$PORTALES/pocketalfred-portals.conf"
if [ -e "$p" ] && ! grep -qxF "$p" "$LISTA" && ! cmp -s "$ORIGEN/sistema/pocketalfred-portals.conf" "$p"; then
    echo "$p ya existe y no es de este script: no se toca." >&2
else
    install -m 600 "$ORIGEN/sistema/pocketalfred-portals.conf" "$p"
    apunta "$p"
fi
python3 -I "$LIB/ayudante.py" --help >/dev/null
command -v dbus-daemon >/dev/null 2>&1 \
    || echo "Aviso: sin dbus-daemon, el teclado en pantalla no arranca en esta sesión (sonaría)." >&2

# Autoarranque con sonido que solo correría en esta sesión: los avisos de Evolution
# (libcanberra) son NotShowIn=GNOME, así que Phosh (Phosh:GNOME) no los arranca y
# pocketAlfred sí. La copia del usuario, idéntica salvo pocketAlfred en NotShowIn, tapa la
# del sistema: en Phosh no cambia nada y aquí no arranca. Se rehace en cada ejecución (por si
# el paquete cambia la del sistema); si el usuario ya tenía la suya, no se toca.
AUTO="${XDG_CONFIG_HOME:-$HOME/.config}/autostart"
for id in org.gnome.Evolution-alarm-notify; do
    src="/etc/xdg/autostart/$id.desktop"; dst="$AUTO/$id.desktop"
    [ -f "$src" ] || continue
    if [ -e "$dst" ] && ! grep -qxF "$dst" "$LISTA"; then
        echo "$dst ya existe y no es de este script: no se toca." >&2; continue
    fi
    mkdir -p "$AUTO"
    if grep -q '^NotShowIn=' "$src"; then
        sed -e 's/^\(NotShowIn=.*[^;=]\)$/\1;/' -e 's/^NotShowIn=\(.*\)$/NotShowIn=\1pocketAlfred;/' "$src" > "$dst.nuevo"
    else
        { cat "$src"; echo 'NotShowIn=pocketAlfred;'; } > "$dst.nuevo"
    fi
    chmod 600 "$dst.nuevo"; mv -f "$dst.nuevo" "$dst"
    apunta "$dst"
    echo "  $dst: no arranca en pocketAlfred (en Phosh, igual que antes)"
done

# 3. Parte del sistema: antes de copiar nada, que ningún destino sea ajeno.
echo "$SISTEMA" | while read -r o d; do
    if [ -e "$d" ] && ! grep -qxF "$d" "$LISTA" && ! cmp -s "$ORIGEN/sistema/$o" "$d"; then
        echo "$d ya existe y no lo instaló este script: no se sobrescribe. No se ha copiado nada al sistema." >&2
        exit 1
    fi
done
echo "$SISTEMA" | while read -r o d; do
    m=644; [ "$d" = /usr/local/bin/pocketalfred-session ] && m=755
    if cmp -s "$ORIGEN/sistema/$o" "$d"; then
        echo "  sin cambios: $d"
    else
        # Con umask 022: sudo suma la del usuario (077 en este script) a la suya, y las
        # carpetas nuevas quedarían en 700, ilegibles para el gestor de systemd del usuario.
        (umask 022; sudo install -D -o root -g root -m "$m" "$ORIGEN/sistema/$o" "$d")
        echo "  instalado: $d"
    fi
done
echo "$SISTEMA" | while read -r _ d; do apunta "$d"; done

# 4. Comprobaciones.
systemctl --user daemon-reload 2>/dev/null || true
ok=1
if command -v systemd-analyze >/dev/null 2>&1; then
    v=$(systemd-analyze --user verify "$UNIDADES/org.pocketalfred.Shell.target" \
        "$UNIDADES/org.pocketalfred.Shell.service" "$UNIDADES/org.pocketalfred.Ayudante.service" \
        "$UNIDADES/org.pocketalfred.Teclado.service" "$UNIDADES/org.pocketalfred.Polkit.service" 2>&1 || true)
    if [ -n "$v" ]; then echo "systemd-analyze verify:"; echo "$v" | sed 's/^/  /'; ok=0
    else echo "systemd-analyze verify: sin avisos"; fi
fi
for u in org.pocketalfred.Shell.target org.pocketalfred.Shell.service org.pocketalfred.Ayudante.service \
         org.pocketalfred.Teclado.service org.pocketalfred.Polkit.service "$INSTANCIA.target"; do
    e=$(systemctl --user show -p LoadState --value "$u" 2>/dev/null || echo "?")
    echo "  $u: $e"
    [ "$e" = loaded ] || ok=0
done
dep=$(systemctl --user show -p Requires --value "$INSTANCIA.target" 2>/dev/null || true)
w=$(systemctl --user show -p Wants --value "$INSTANCIA.target" 2>/dev/null || true)
case "$w" in *org.pocketalfred.Teclado.service*) ;; *) echo "  el drop-in no pide org.pocketalfred.Teclado.service" >&2; ok=0 ;; esac
case "$dep" in *org.pocketalfred.Shell.target*) echo "  el drop-in de gnome-session@pocketalfred se aplica" ;;
    *) echo "  el drop-in de gnome-session@pocketalfred NO se aplica" >&2; ok=0 ;; esac
grep -q '^DesktopNames=pocketAlfred;$' /usr/local/share/wayland-sessions/pocketalfred.desktop || ok=0

echo
cat <<'AVISO'
AVISO DE AUDIO: en el Pixel 9 Pro XL los altavoces no tienen firmware de protección. Este port
limita el volumen en hardware: suena flojo a propósito y no hay que compensarlo. En otro port sin
ese límite, sonido a volumen normal puede dañar los altavoces. En la sesión pocketAlfred solo el
teclado va mudo; las apps suenan por el servidor del usuario y pocketAlfred no las controla.
AVISO
echo
if [ "$ok" = 1 ]; then
    echo "Listo. La pantalla de acceso ofrecerá \"pocketAlfred\" junto a Phosh la próxima vez que se"
    echo "muestre; Phosh sigue siendo la sesión por defecto. Deshacer: sh $0 --quitar"
else
    echo "Instalado, pero alguna comprobación ha dado aviso (arriba). Deshacer: sh $0 --quitar" >&2
    exit 1
fi
