#!/bin/sh
# Pruebas de los ganchos de .githooks en un repo temporal con una copia de los del proyecto.
# Los secretos son FALSOS y se construyen por concatenación.
. "$(dirname "$0")/lib.sh"
tmpdir T
POCKETALFRED_PROHIBIDAS="$T/lista"; export POCKETALFRED_PROHIBIDAS
printf 'reddecasa\n' > "$POCKETALFRED_PROHIBIDAS"
GHP="gh""p_Ab3dEf6hIj9kLm2nOp5qRs8tUv1wXy4z"

R="$T/repo"; repo_prueba "$R"
cp -R "$RAIZ_REPO/.githooks" "$RAIZ_REPO/herramientas" "$RAIZ_REPO/.gitignore" "$R/"
git -C "$R" config core.hooksPath .githooks
cabeza() { git -C "$R" rev-parse -q --verify HEAD 2>/dev/null; }

# Los propios ganchos y el script no se disparan a sí mismos.
git -C "$R" add .githooks herramientas .gitignore
sale 0 "commit inicial con los ganchos y el script" -- git -C "$R" commit -qm "Ganchos"
h1=$(cabeza)

printf 'GITHUB=%s\n' "$GHP" > "$R/config.txt"; git -C "$R" add config.txt
sale 1 "pre-commit bloquea un token falso" -- git -C "$R" commit -qm "Configuración"
contiene "config.txt:1:token-github" "$SALIDA" "dice dónde está el token"
no_contiene "$GHP" "$SALIDA" "no reimprime el token"
igual "$h1" "$(cabeza)" "no se ha creado el commit"
git -C "$R" rm -q --cached config.txt; rm "$R/config.txt"

echo "CLAVE=x" > "$R/.env"; git -C "$R" add -f .env
sale 1 "pre-commit bloquea .env aunque se añada con -f" -- git -C "$R" commit -qm "Entorno"
contiene "dato personal o una credencial" "$SALIDA" "explica por qué"
git -C "$R" rm -q --cached .env

mkdir -p "$R/nucleo/memories"; echo "nota" > "$R/nucleo/memories/a.md"; git -C "$R" add -f nucleo/memories/a.md
sale 1 "pre-commit bloquea una carpeta de memoria" -- git -C "$R" commit -qm "Memoria"
git -C "$R" rm -q --cached nucleo/memories/a.md

head -c 1100000 /dev/zero | tr '\0' 'a' > "$R/grande.txt"; git -C "$R" add grande.txt
sale 1 "pre-commit bloquea ficheros de más de 1 MB" -- git -C "$R" commit -qm "Grande"
contiene "más de 1 MB" "$SALIDA" "dice que es grande"
git -C "$R" rm -q --cached grande.txt; rm "$R/grande.txt"

echo "hola" > "$R/a.txt"; git -C "$R" add a.txt
sale 1 "commit-msg bloquea una palabra prohibida en el mensaje" -- git -C "$R" commit -qm "Probado en RedDeCasa"
contiene "mensaje:1:palabra-prohibida" "$SALIDA" "señala el mensaje"
sale 1 "pre-commit bloquea una fecha fuera de UTC" -- env TZ=Pacific/Auckland git -C "$R" commit -qm "Hola"
contiene "zona-horaria" "$SALIDA" "explica la zona horaria"
igual "$h1" "$(cabeza)" "sigue sin commits nuevos"
sale 0 "un commit limpio pasa" -- git -C "$R" commit -qm "Hola" -m "Co-Authored-By: Claude <noreply@anthropic.com>"

# pre-push con dos remotos (repos locales temporales): el privado de desarrollo (URL que termina
# en -dev) no pide la auditoría; el público sí. Los dos pasan la comprobación completa.
git init -q --bare "$T/pocketalfred-dev.git"; git -C "$R" remote add privado "$T/pocketalfred-dev.git"
git init -q --bare "$T/pocketalfred.git"; git -C "$R" remote add publico "$T/pocketalfred.git"
sale 0 "pre-push deja empujar al privado sin POCKETALFRED_AUDITADO" -- git -C "$R" push -q privado main
igual "$(cabeza)" "$(git -C "$T/pocketalfred-dev.git" rev-parse -q --verify main)" "el privado tiene el commit"
sale 1 "pre-push se niega a empujar al público sin POCKETALFRED_AUDITADO=1" -- git -C "$R" push -q publico main
contiene "auditoría humana" "$SALIDA" "explica el freno"
no_existe "$T/pocketalfred.git/refs/heads/main" "el público no ha recibido nada"
sale 0 "pre-push deja empujar al público tras la auditoría" -- env POCKETALFRED_AUDITADO=1 git -C "$R" push -q publico main
igual "$(cabeza)" "$(git -C "$T/pocketalfred.git" rev-parse -q --verify main)" "el público tiene el commit"
# Ante la duda, público: un remoto con otro nombre y URL sin -dev, o llamado publico con URL -dev.
git init -q --bare "$T/otro.git"; git -C "$R" remote add privado2 "$T/otro.git"
sale 1 "un remoto cuya URL no termina en -dev cuenta como público" -- git -C "$R" push -q privado2 main
git init -q --bare "$T/copia-dev.git"; git -C "$R" remote add publico2 "$T/copia-dev.git"
git -C "$R" remote rename publico2 publico-x 2>/dev/null
git -C "$R" remote rename publico publico-viejo; git -C "$R" remote rename publico-x publico
sale 1 "el remoto llamado publico pide la auditoría aunque su URL termine en -dev" -- git -C "$R" push -q publico main
# Un secreto que se coló sin ganchos (como con --no-verify) y se borró después frena los dos pushes.
printf 'k=%s\n' "$GHP" > "$R/b.txt"; git -C "$R" add b.txt; git -C "$R" -c core.hooksPath=/dev/null commit -qm "Colado"
git -C "$R" rm -q b.txt; git -C "$R" commit -qm "Quitado" 2>/dev/null
sale 1 "pre-push al privado encuentra el secreto en el historial" -- git -C "$R" push -q privado main
contiene "token-github" "$SALIDA" "dice qué encontró"
no_contiene "$GHP" "$SALIDA" "no reimprime el token"
sale 1 "pre-push al público encuentra el secreto aun auditado" -- env POCKETALFRED_AUDITADO=1 git -C "$R" push -q publico-viejo main
contiene "token-github" "$SALIDA" "dice qué encontró (público)"
fin
