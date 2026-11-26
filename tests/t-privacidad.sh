#!/bin/sh
# Pruebas de herramientas/comprobar-privacidad.sh.
# Todos los secretos son FALSOS y se construyen por concatenación, para que este fichero no
# contenga ningún patrón literal y no dispare la propia comprobación.
. "$(dirname "$0")/lib.sh"
C="$RAIZ_REPO/herramientas/comprobar-privacidad.sh"
tmpdir T
LISTA="$T/lista"; POCKETALFRED_PROHIBIDAS=$LISTA; export POCKETALFRED_PROHIBIDAS
printf '# comentario\nreddecasa\n\n' > "$LISTA"

R='Ab3dEf6hIj9kLm2nOp5qRs8tUv1wXy4z'          # relleno de 32 caracteres
ANT="s""k-ant-api03-$R"
SK="s""k-proj-$R"
XAI="x""ai-$R"
GOO="AI""za$R"Q12
GHP="gh""p_$R"
GHPAT="github""_pat_$R"
SLACK="xo""xb-1234567890-$R"
JWT="ey""J$R.ey""J$R.$R"
PRIV="-----BEGIN ""RSA PRIVATE KEY-----"
CAMPO='{"access''_token": "'"$R"'"}'
CORREO="persona""@""correo-real.es"
HOME_R="/ho""me/alguien/proyecto"
MAC="02:5e:60"":d1:22:9f"
IP="10.20.30"".40"
IMEI="99000112""3456789"
UUID="9f1c2e7a-4b3d""-4c8e-9a1f-2b7d6e5c4a3f"
YO="7+yo""@users.noreply.github.com"            # el noreply del autor configurado en la prueba
igual 39 "${#GOO}" "la clave de Google falsa tiene la longitud real"

# 1. Cada regla salta, dice dónde y enmascara el valor.
repo_prueba "$T/sucio"
n=0
for par in clave-anthropic:"$ANT" clave-sk:"$SK" clave-xai:"$XAI" clave-google:"$GOO" \
           token-github:"$GHP" token-github:"$GHPAT" token-slack:"$SLACK" jwt:"$JWT" \
           clave-privada:"$PRIV" campo-secreto:"$CAMPO" correo:"$CORREO" ruta-home:"$HOME_R" \
           mac:"$MAC" ipv4:"$IP" imei:"$IMEI" uuid:"$UUID" palabra-prohibida:"Conecta a RedDeCasa"; do
    n=$((n + 1)); printf 'x = %s\n' "${par#*:}" > "$T/sucio/f$n.txt"
done
git -C "$T/sucio" add -A
sale 1 "--preparado ve los secretos del índice" -- sh "$C" --preparado "$T/sucio"
git -C "$T/sucio" commit -qm uno
sale 1 "--todo ve los secretos" -- sh "$C" --todo "$T/sucio"
n=0
for par in clave-anthropic:"$ANT" clave-sk:"$SK" clave-xai:"$XAI" clave-google:"$GOO" \
           token-github:"$GHP" token-github:"$GHPAT" token-slack:"$SLACK" jwt:"$JWT" \
           clave-privada:"$PRIV" campo-secreto:"$CAMPO" correo:"$CORREO" ruta-home:"$HOME_R" \
           mac:"$MAC" ipv4:"$IP" imei:"$IMEI" uuid:"$UUID" palabra-prohibida:"RedDeCasa"; do
    n=$((n + 1)); regla=${par%%:*}; valor=${par#*:}
    contiene "f$n.txt:1:$regla:" "$SALIDA" "salta la regla $regla (f$n.txt)"
    no_contiene "$valor" "$SALIDA" "no reimprime el valor entero de $regla"
done
contiene "historial " "$SALIDA" "también revisa el historial"

# 2. Un repo limpio pasa, con los valores que se permiten por defecto.
repo_prueba "$T/limpio"
cat > "$T/limpio/a.txt" <<FIN
Instala en /home/user/pocketalfred y conecta por USB a 172.16.42.1 (o 127.0.0.1, 0.0.0.0).
Escribe a persona@example.com, a $YO o a noreply@anthropic.com.
Documentación: 192.0.2.7, 198.51.100.8, 203.0.113.9; máscara 255.255.255.0.
Servicio Bluetooth 0000110a-0000-1000-8000-00805f9b34fb y UUID nulo 00000000-0000-0000-0000-000000000000.
No son claves: ask-for-confirmation-before-deleting-anything, task-scheduler-configuration-file.
Versiones: 1.2.3.400 y 12345678901234 (14 cifras).
Horas 10:30:00 y 07:05; IPv6 locales ::1, fe80::1c2:3ff:fe4d:5, fd00:1:2::3 y 2001:db8::5.
Zona +01:00, la ruta /run/user/\$(id -u) y la marca U+2066-2069. Configure(serial, w, h).
Número de serie: XXXXXXXX. Coordenadas: toca 672 1900 67.
FIN
# El noreply de GitHub solo vale si es el del autor configurado en el repo.
git -C "$T/limpio" config user.email "$YO"
git -C "$T/limpio" add -A
sale 0 "--preparado: repo limpio" -- sh "$C" --preparado "$T/limpio"
git -C "$T/limpio" commit -qm uno
sale 0 "--todo: repo limpio" -- sh "$C" --todo "$T/limpio"

# 2b. Reglas nuevas: teléfonos, IPv6 global, /run/user/<n>, números de serie, noreply ajeno,
# lista personal sin tildes ni mayúsculas, binarios e imágenes.
printf 'cañón azul\n' >> "$LISTA"
TEL1="612 34""5 678"; TEL2="+34 6123""45678"; TEL3="0034-612""-34-56-78"; TELI="+44 20 79""46 0958"
IP6=$(printf '%s:%s:%s:%s::%s' 2a00 1450 4007 80b 200e); RUN="/run/user/$((500 + 500))"; SERIE="serialno=R5CT""1234ABC"
NOREPLY="9+otra""@users.noreply.github.com"; PALABRA="Vivo junto al CANON Azul"
repo_prueba "$T/nuevas"; git -C "$T/nuevas" config user.email "$YO"
n=0
for par in telefono:"$TEL1" telefono:"$TEL2" telefono:"$TEL3" telefono-int:"$TELI" ipv6:"$IP6" \
           run-user:"$RUN" serie:"$SERIE" correo:"$NOREPLY" palabra-prohibida:"$PALABRA"; do
    n=$((n + 1)); printf 'x = %s\n' "${par#*:}" > "$T/nuevas/g$n.txt"
done
printf 'PNG\0\001\002binario' > "$T/nuevas/dato.bin"
printf '<svg xmlns="http://www.w3.org/2000/svg"/>\n' > "$T/nuevas/icono.svg"
git -C "$T/nuevas" add -A
sale 1 "--preparado ve las reglas nuevas" -- sh "$C" --preparado "$T/nuevas"
contiene "binario:dato.bin" "$SALIDA" "--preparado rechaza un binario"
contiene "imagen:icono.svg" "$SALIDA" "--preparado rechaza una imagen aunque sea texto"
git -C "$T/nuevas" commit -qm uno
sale 1 "--todo ve las reglas nuevas" -- sh "$C" --todo "$T/nuevas"
n=0
for par in telefono:"$TEL1" telefono:"$TEL2" telefono:"$TEL3" telefono-int:"$TELI" ipv6:"$IP6" \
           run-user:"$RUN" serie:"$SERIE" correo:"$NOREPLY" palabra-prohibida:"$PALABRA"; do
    n=$((n + 1)); regla=${par%%:*}
    contiene "g$n.txt:1:$regla:" "$SALIDA" "salta la regla $regla (g$n.txt)"
done
no_contiene "$TEL1" "$SALIDA" "no reimprime el teléfono"
contiene "binario:dato.bin" "$SALIDA" "--todo rechaza un binario del árbol"
contiene "binario-historial:dato.bin" "$SALIDA" "--todo rechaza un binario del historial"
contiene "imagen:icono.svg" "$SALIDA" "--todo rechaza una imagen"
# Con su excepción "binario:<ruta>", el binario y la imagen pasan.
repo_prueba "$T/bin"; mkdir -p "$T/bin/herramientas"
printf 'PNG\0\001\002binario' > "$T/bin/dato.bin"; printf '<svg/>\n' > "$T/bin/icono.svg"
printf '# Binario de prueba\nbinario:dato.bin\n# Icono de prueba\nbinario:icono.svg\n' > "$T/bin/herramientas/privacidad-permitido.txt"
git -C "$T/bin" add -A
sale 0 "--preparado: binario e imagen con excepción" -- sh "$C" --preparado "$T/bin"
git -C "$T/bin" commit -qm uno
sale 0 "--todo: binario e imagen con excepción" -- sh "$C" --todo "$T/bin"

# 3. Excepciones versionadas: valen para las reglas genéricas, no para la lista personal.
repo_prueba "$T/exc"; mkdir -p "$T/exc/herramientas"
printf 'id = %s\nvia %s\n' "$UUID" "RedDeCasa" > "$T/exc/a.txt"
printf '# UUID de ejemplo de la prueba\n%s\nRedDeCasa\n' "$UUID" > "$T/exc/herramientas/privacidad-permitido.txt"
git -C "$T/exc" add -A; git -C "$T/exc" commit -qm uno
sale 1 "la lista personal no admite excepciones" -- sh "$C" --todo "$T/exc"
no_contiene ":uuid:" "$SALIDA" "la excepción quita el UUID"
contiene "a.txt:2:palabra-prohibida:" "$SALIDA" "la palabra prohibida sigue saliendo"
repo_prueba "$T/exc2"; mkdir -p "$T/exc2/herramientas"
printf 'id = %s\n' "$UUID" > "$T/exc2/a.txt"
printf '# UUID de ejemplo de la prueba\n%s\n' "$UUID" > "$T/exc2/herramientas/privacidad-permitido.txt"
git -C "$T/exc2" add -A
sale 0 "--preparado: la excepción del índice vale" -- sh "$C" --preparado "$T/exc2"
git -C "$T/exc2" commit -qm uno
sale 0 "--todo: con la excepción, limpio" -- sh "$C" --todo "$T/exc2"

# 4. Historial, autores, mensajes y fechas.
repo_prueba "$T/hist"; printf 'k=%s\n' "$GHP" > "$T/hist/a.txt"; git -C "$T/hist" add -A; git -C "$T/hist" commit -qm uno
echo hola > "$T/hist/a.txt"; git -C "$T/hist" commit -qam dos
sale 1 "un token borrado sigue en el historial" -- sh "$C" --todo "$T/hist"
contiene "historial " "$SALIDA" "señala el commit"
contiene "a.txt:1:token-github" "$SALIDA" "señala fichero y línea en el historial"

repo_prueba "$T/autor"; git -C "$T/autor" config user.email "$CORREO"
echo hola > "$T/autor/a.txt"; git -C "$T/autor" add -A
sale 1 "--preparado mira el correo del autor" -- sh "$C" --preparado "$T/autor"
contiene "autor:correo:" "$SALIDA" "dice que es el autor"
git -C "$T/autor" commit -qm uno
sale 1 "--todo mira el correo del autor" -- sh "$C" --todo "$T/autor"
contiene ":correo:" "$SALIDA" "correo del autor en el historial"

repo_prueba "$T/msg"; echo a > "$T/msg/a"; git -C "$T/msg" add -A; git -C "$T/msg" commit -qm uno -m "probado en RedDeCasa"
sale 1 "palabra prohibida en el cuerpo de un mensaje" -- sh "$C" --todo "$T/msg"
contiene "commit " "$SALIDA" "señala el commit del mensaje"

repo_prueba "$T/tz"; echo a > "$T/tz/a"; git -C "$T/tz" add -A
sale 1 "--preparado: fecha fuera de UTC" -- env TZ=Pacific/Auckland sh "$C" --preparado "$T/tz"
contiene "zona-horaria" "$SALIDA" "avisa de la zona horaria"
TZ=Pacific/Auckland git -C "$T/tz" commit -qm uno
sale 1 "--todo: commit fuera de UTC" -- sh "$C" --todo "$T/tz"
contiene "zona-horaria" "$SALIDA" "avisa de la zona horaria en el historial"

# 5. --preparado solo mira el índice; --mensaje mira el mensaje.
repo_prueba "$T/idx"; echo hola > "$T/idx/a.txt"; git -C "$T/idx" add -A
printf '%s\n' "$IP" > "$T/idx/b.txt"
sale 0 "--preparado ignora lo que no está preparado" -- sh "$C" --preparado "$T/idx"
printf 'Arregla la red\n\nProbado en %s\n# %s (comentario, se ignora)\n' "$IP" "$CORREO" > "$T/m1"
sale 1 "--mensaje encuentra la IP" -- sh "$C" --mensaje "$T/m1" "$T/idx"
contiene "mensaje:3:ipv4:" "$SALIDA" "señala la línea del mensaje"
no_contiene ":correo:" "$SALIDA" "ignora los comentarios del mensaje"
printf 'Arregla la red\n\nCo-Authored-By: Claude <noreply@anthropic.com>\n' > "$T/m2"
sale 0 "--mensaje limpio" -- sh "$C" --mensaje "$T/m2" "$T/idx"

# 6. Sin lista personal: --todo no audita, --preparado avisa y sigue.
sale 2 "--todo exige la lista personal" -- env POCKETALFRED_PROHIBIDAS="$T/no-existe" sh "$C" --todo "$T/limpio"
sale 0 "--preparado sigue sin la lista" -- env POCKETALFRED_PROHIBIDAS="$T/no-existe" sh "$C" --preparado "$T/limpio"
contiene "aviso" "$SALIDA" "avisa de que falta la lista"
sale 2 "sin modo no hace nada" -- sh "$C"

# 7. gitleaks es obligatorio en --todo: si falla (o falta), no se da por auditado.
sale 2 "--todo sin gitleaks que funcione" -- env -u POCKETALFRED_SIN_GITLEAKS GITLEAKS="$T/no-existe" sh "$C" --todo "$T/limpio"
contiene "gitleaks" "$SALIDA" "dice que es por gitleaks"
sale 0 "--todo con gitleaks saltado a propósito" -- sh "$C" --todo "$T/limpio"
contiene "AVISO: gitleaks saltado" "$SALIDA" "lo avisa bien visible"
fin
