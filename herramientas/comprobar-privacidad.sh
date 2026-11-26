#!/bin/sh
# Busca datos personales y secretos en el repositorio antes de guardarlos o publicarlos.
#
# Uso: comprobar-privacidad.sh --preparado | --todo | --mensaje <fichero> [dir-repo]
#   --preparado      lo que hay en el índice (lo que entraría en el próximo commit), las rutas
#                    del índice y la identidad del autor. Lo usa el gancho pre-commit.
#   --todo           el árbol de trabajo, todo el historial (contenido, rutas, autores, fechas,
#                    mensajes y referencias). Lo usan el gancho pre-push y las auditorías.
#   --mensaje F      el mensaje de commit del fichero F. Lo usa el gancho commit-msg.
#
# Dos partes:
#  a) Lista personal de palabras prohibidas, FUERA del repo. Por defecto
#     ~/.config/pocketalfred/prohibidas.txt (se cambia con POCKETALFRED_PROHIBIDAS).
#     Una palabra o frase por línea; se ignoran las vacías y las de #. Se compara sin
#     distinguir mayúsculas ni tildes (la lista y el texto se normalizan igual: «Á» = «a»).
#  b) Reglas genéricas: claves y tokens, correos, rutas /home y /run/user/<n>, MAC, IPv4,
#     IPv6 no locales, teléfonos, IMEI, números de serie, UUID y la zona horaria de los
#     commits. Además, ningún fichero binario ni imagen (también en el historial).
#     Las excepciones justificadas van en herramientas/privacidad-permitido.txt (valores
#     exactos, o "binario:<ruta>" para un binario; no valen para la lista personal).
#
# Sale con 0 si está limpio, 1 si encuentra algo y 2 si no puede comprobar.
# Cada hallazgo sale como lugar:regla:valor, con el valor enmascarado.
# gitleaks se ejecuta además si funciona. Con --todo es obligatorio: si falta o falla, sale
# con 2 (POCKETALFRED_SIN_GITLEAKS=1 lo salta a propósito, y lo dice;
# GITLEAKS=/ruta/al/binario elige uno concreto).
# Funciona con sh POSIX, grep, sed y awk de busybox (Alpine) o de GNU (Arch).

uso() { sed -n '2,28p' "$0" | sed 's/^# \{0,1\}//'; }

modo=; repo=.; msg=
while [ $# -gt 0 ]; do
    case $1 in
        --preparado) modo=preparado ;;
        --todo) modo=todo ;;
        --mensaje) modo=mensaje; [ $# -ge 2 ] || { uso >&2; exit 2; }; shift; msg=$1 ;;
        -h|--help) uso; exit 0 ;;
        -*) uso >&2; exit 2 ;;
        *) repo=$1 ;;
    esac
    shift
done
[ -n "$modo" ] || { uso >&2; exit 2; }
case $msg in ''|/*) ;; *) msg=$(pwd)/$msg ;; esac
cd "$repo" 2>/dev/null && raiz=$(git rev-parse --show-toplevel 2>/dev/null) && cd "$raiz" ||
    { echo "comprobar-privacidad: $repo no es un repositorio git" >&2; exit 2; }

tmp=$(mktemp -d "${TMPDIR:-/tmp}/privacidad.XXXXXX") || exit 2
trap 'rm -rf "$tmp"' EXIT
trap 'exit 2' INT TERM
G="git -c core.quotePath=false"; T=$(printf '\t')
CRUDO=$tmp/crudo; L=$tmp/lugares; C=$tmp/contenido; H=$tmp/hallazgos
: > "$CRUDO"; : > "$H"
hay_head() { git rev-parse -q --verify HEAD >/dev/null 2>&1; }

# ---- 1. Qué se revisa: líneas "lugar<TAB>texto" en $CRUDO ----

# git grep -n da ruta:línea:texto; lo pasamos a ruta:línea<TAB>texto.
de_grep() { awk '{ i = index($0, ":"); r = substr($0, i + 1); j = index(r, ":");
                   print substr($0, 1, i - 1) ":" substr(r, 1, j - 1) "\t" substr(r, j + 1) }'; }

case $modo in
preparado)
    $G grep --cached -I -n -e '' -- . 2>/dev/null | de_grep >> "$CRUDO"
    $G ls-files --cached | sed "s/^/ruta$T/" >> "$CRUDO"
    printf 'autor\t%s\n' "$(git var GIT_AUTHOR_IDENT)" "$(git var GIT_COMMITTER_IDENT)" >> "$CRUDO"
    ;;
todo)
    $G grep -I -n -e '' -- . 2>/dev/null | de_grep >> "$CRUDO"
    $G ls-files --cached | sed "s/^/ruta$T/" >> "$CRUDO"
    git for-each-ref --format='%(refname)' | sed "s/^/referencia$T/" >> "$CRUDO"
    if hay_head; then
        $G log --all --format= --name-only | sort -u | grep . | sed "s/^/ruta-historial$T/" >> "$CRUDO"
        # Autores, correos y mensajes completos.
        git log --all --format='@@pa-commit %H%n%an <%ae>%n%cn <%ce>%n%B' |
            awk '/^@@pa-commit / { h = substr($2, 1, 10); next } { print "commit " h "\t" $0 }' >> "$CRUDO"
        # Líneas añadidas en todo el historial, con su fichero y línea.
        $G log --all -m -p --no-color --no-ext-diff --format='@@pa-commit %H' |
            awk '/^@@pa-commit / { h = substr($2, 1, 10); dentro = 0; next }
                 /^diff --git / { dentro = 0; p = ""; next }
                 !dentro && /^\+\+\+ / { p = substr($0, 5); sub(/^b\//, "", p); next }
                 /^@@ / { split($0, t, " "); s = t[3]; sub(/^\+/, "", s); split(s, u, ",");
                          n = u[1] + 0; dentro = 1; next }
                 dentro && /^\+/ { print "historial " h " " p ":" n "\t" substr($0, 2); n++; next }
                 dentro && /^ / { n++ }' >> "$CRUDO"
    fi
    ;;
mensaje)
    [ -r "$msg" ] || { echo "comprobar-privacidad: no puedo leer $msg" >&2; exit 2; }
    awk '!/^#/ { print "mensaje:" NR "\t" $0 }' "$msg" >> "$CRUDO"
    ;;
esac

# Ficheros binarios e imágenes: "lugar<TAB>ruta" en $tmp/binarios. git grep -I los salta al
# leer el contenido, así que se buscan aparte (numstat da "-" en un binario).
: > "$tmp/binarios"
vacio=$(git hash-object -t tree /dev/null)
es_imagen() { awk 'BEGIN { IGNORECASE = 1 } { f = tolower($0) }
    f ~ /\.(png|jpe?g|gif|webp|bmp|ico|svgz?|tiff?|heic|heif|avif|psd|xcf|raw|dng)$/' ; }
case $modo in
preparado)
    $G diff --cached --numstat "$vacio" | awk -F '\t' '$1 == "-" { print "binario\t" $3 }' >> "$tmp/binarios"
    $G ls-files --cached | es_imagen | sed "s/^/imagen$T/" >> "$tmp/binarios"
    ;;
todo)
    # Árbol de trabajo: lo seguido que git grep -I no da por texto (y no está vacío).
    $G grep -I -l -e '' -- . 2>/dev/null > "$tmp/texto"
    $G ls-files --cached | awk -v T="$tmp/texto" 'BEGIN { while ((getline x < T) > 0) t[x] = 1 } !($0 in t)' |
        while IFS= read -r f; do [ -s "$f" ] && printf 'binario\t%s\n' "$f"; done >> "$tmp/binarios"
    $G ls-files --cached | es_imagen | sed "s/^/imagen$T/" >> "$tmp/binarios"
    if hay_head; then
        $G log --all --format= --numstat | awk -F '\t' '$1 == "-" { print "binario-historial\t" $3 }' >> "$tmp/binarios"
        $G log --all --format= --name-only | es_imagen | sed "s/^/imagen-historial$T/" >> "$tmp/binarios"
    fi
    ;;
esac

: > "$L"; : > "$C"
awk -v L="$L" -v C="$C" '{ i = index($0, "\t"); print substr($0, 1, i - 1) > L; print substr($0, i + 1) > C }' "$CRUDO"

# ---- 2a. Lista personal de palabras prohibidas ----
lista=${POCKETALFRED_PROHIBIDAS:-${XDG_CONFIG_HOME:-$HOME/.config}/pocketalfred/prohibidas.txt}
# Normalización para comparar: minúsculas y sin tildes ni diéresis (byte a byte, sirve con el
# sed de busybox). La lista y el texto pasan por lo mismo; las líneas no cambian de número.
normaliza() {
    sed -e 's/[ÁÀÂÄáàâäªÃã]/a/g' -e 's/[ÉÈÊËéèêë]/e/g' -e 's/[ÍÌÎÏíìîï]/i/g' \
        -e 's/[ÓÒÔÖóòôöºÕõ]/o/g' -e 's/[ÚÙÛÜúùûü]/u/g' -e 's/[Ññ]/n/g' -e 's/[Çç]/c/g' 2>/dev/null |
    tr 'ABCDEFGHIJKLMNOPQRSTUVWXYZ' 'abcdefghijklmnopqrstuvwxyz'
}
if [ -r "$lista" ]; then
    grep -v '^[[:space:]]*#' "$lista" | sed 's/[[:space:]]*$//' | grep -v '^[[:space:]]*$' | normaliza > "$tmp/pat"
    if [ -s "$tmp/pat" ]; then
        normaliza < "$C" > "$tmp/normal"
        grep -n -o -F -f "$tmp/pat" "$tmp/normal" | sed 's/^/palabra-prohibida:/' >> "$H"
    fi
elif [ "$modo" = todo ]; then
    echo "comprobar-privacidad: no encuentro la lista personal $lista." >&2
    echo "Sin ella no se puede auditar antes de publicar. Créala (modo 600) o indica otra con POCKETALFRED_PROHIBIDAS." >&2
    exit 2
else
    echo "comprobar-privacidad: aviso: sin lista personal ($lista); solo se aplican las reglas genéricas." >&2
fi

# ---- 2b. Reglas genéricas (ERE sin \b para que valgan en busybox) ----
regla() { grep -n -o -E -e "$2" "$C" | sed "s/^/$1:/" >> "$H"; }
A='[A-Za-z0-9_-]'   # caracteres de un token
X='[0-9A-Fa-f]'
regla clave-anthropic   "(^|[^A-Za-z0-9_-])sk-ant-$A{20,}"
regla clave-sk          "(^|[^A-Za-z0-9_-])sk-$A{20,}"
regla clave-xai         "(^|[^A-Za-z0-9_-])xai-$A{20,}"
regla clave-google      "AIza$A{35}"
regla token-github      "(ghp|gho|ghu|ghs|ghr)_[A-Za-z0-9]{30,}"
regla token-github      "github_pat_[A-Za-z0-9_]{30,}"
regla token-slack       "xox[abposr]-[A-Za-z0-9-]{10,}"
regla jwt               "eyJ$A{10,}\\.$A{10,}\\.$A{10,}"
regla clave-privada     "-----BEGIN ([A-Z0-9]+ )*PRIVATE KEY( BLOCK)?-----"
regla campo-secreto     "\"(access_token|refresh_token|id_token|auth_token|api_key|apiKey|api-key|client_secret|secret_key|private_key|password|passwd|secret|token)\"[[:space:]]*:[[:space:]]*\"[A-Za-z0-9_./+=:-]{8,}\""
regla correo            "[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\\.[A-Za-z]{2,}"
regla ruta-home         "/home/[A-Za-z0-9._-]+"
regla mac               "$X{2}(:$X{2}){5}"
regla mac               "$X{2}(-$X{2}){5}"
regla ipv4              "(^|[^0-9.])[0-9]{1,3}\\.[0-9]{1,3}\\.[0-9]{1,3}\\.[0-9]{1,3}"
regla imei              "(^|[^0-9])[0-9]{15}([^0-9]|\$)"
regla uuid              "$X{8}-$X{4}-$X{4}-$X{4}-$X{12}"
regla run-user          "/run/user/[0-9]+"
# Teléfonos: españoles de 9 cifras (6, 7, 8 o 9 delante), con o sin prefijo y con espacios,
# puntos o guiones; e internacionales con "+" y de 8 a 15 cifras (se cuentan abajo).
S='[ .-]?'
regla telefono          "(^|[^0-9A-Za-z+.])((\\+|00)34$S)?[6789]([0-9]{8}|[0-9]{2}[ .-][0-9]{3}[ .-][0-9]{3}|[0-9]{2}[ .-][0-9]{2}[ .-][0-9]{2}[ .-][0-9]{2})([^0-9]|\$)"
regla telefono-int      "(^|[^A-Za-z0-9])\\+[1-9][0-9]{0,2}([ .-]?[0-9]{2,4}){2,5}"
# IPv6: candidatos con dos o más ":" (abajo se descartan horas, MAC y las locales).
regla ipv6              "$X{0,4}(:$X{0,4}){2,7}"
# Números de serie: tras la palabra (serial, serialno, n.º de serie, S/N), un código de 6 o más.
regla_i() { grep -n -o -i -E -e "$2" "$C" | sed "s/^/$1:/" >> "$H"; }
regla_i serie           "(serial[ _-]?(no|number|num)?|serialno|n[uú]mero de serie|n\\.?[ºo] de serie|s/n)[\"' ]*[:=]?[\"' ]*[A-Za-z0-9]{6,}"

# Zona horaria: los commits se hacen en UTC para no revelar dónde vive nadie.
case $modo in
preparado)
    git var GIT_AUTHOR_IDENT | awk '$NF != "+0000" { print "autor:zona-horaria: la fecha no está en UTC (usa TZ=UTC git commit ...)" }' >> "$tmp/fechas" ;;
todo)
    hay_head && git log --all --format='%h %ad %cd' --date=raw |
        awk '$3 != "+0000" || $5 != "+0000" { print "commit " $1 ":zona-horaria: la fecha no está en UTC" }' >> "$tmp/fechas" ;;
esac

# ---- 3. Filtrar excepciones, enmascarar e imprimir ----
permitido=
if [ "$modo" = preparado ]; then
    git show :herramientas/privacidad-permitido.txt > "$tmp/permitido" 2>/dev/null && permitido=$tmp/permitido
elif [ -r herramientas/privacidad-permitido.txt ]; then
    permitido=herramientas/privacidad-permitido.txt
fi
[ -n "$permitido" ] || { : > "$tmp/permitido"; permitido=$tmp/permitido; }

# El único noreply de GitHub que se admite es el de la identidad configurada en este repo.
yo=$(git config user.email 2>/dev/null | tr 'A-Z' 'a-z')
case $yo in *@users.noreply.github.com) ;; *) yo= ;; esac
awk -v LUG="$L" -v PER="$permitido" -v YO="$yo" '
function enmascara(v,   n) { n = length(v); if (n <= 4) return "***"; return substr(v, 1, 2) "***(" n ")" }
function termina(s, suf) { return length(s) >= length(suf) && substr(s, length(s) - length(suf) + 1) == suf }
function empieza(s, pre) { return substr(s, 1, length(pre)) == pre }
function interno(r, v,   lv, d, o, k, i) {
    lv = tolower(v)
    if (r == "correo") {
        d = substr(lv, index(lv, "@") + 1)
        return (YO != "" && lv == YO) || lv == "noreply@anthropic.com" ||
               d ~ /(^|\.)example\.[a-z]+$/ || termina(d, ".example") || termina(d, ".invalid") ||
               termina(d, ".test") || termina(d, ".localhost")
    }
    if (r == "ruta-home") return v == "/home/user"
    if (r == "ipv4") {
        k = split(v, o, ".")
        for (i = 1; i <= k; i++) if (o[i] + 0 > 255) return 1   # no es una IP (versiones, etc.)
        return empieza(v, "127.") || v == "0.0.0.0" || v == "172.16.42.1" ||
               empieza(v, "192.0.2.") || empieza(v, "198.51.100.") || empieza(v, "203.0.113.") ||
               empieza(v, "255.255.255.")
    }
    if (r == "mac") return lv == "00:00:00:00:00:00" || lv == "ff:ff:ff:ff:ff:ff" || lv == "00-00-00-00-00-00"
    if (r == "uuid") return lv == "00000000-0000-0000-0000-000000000000" || termina(lv, "-0000-1000-8000-00805f9b34fb")
    if (r == "telefono-int") { d = v; gsub(/[^0-9]/, "", d); return length(d) < 8 || length(d) > 15 }
    if (r == "ipv6") return !ipv6_global(lv)
    if (r == "serie") {
        k = v; sub(/.*[^A-Za-z0-9]/, "", k); d = k; gsub(/[^0-9]/, "", d)
        # Sin cifras (una palabra) o de relleno (X..., 0..., 1234...).
        return d == "" || k ~ /^[Xx0]+$/ || k ~ /^(0123456789|123456789)/
    }
    return 0
}
# ¿Es una IPv6 de verdad y no local? Fuera: horas (10:30:00), MAC (6 grupos), ::1, ::,
# enlace local fe80::/10, ULA fc00::/7, documentación 2001:db8::/32 y multidifusión ff00::/8.
function ipv6_global(v,   n, g, i, vacios, llenos, c) {
    if (v ~ /:::/) return 0
    n = split(v, g, ":"); vacios = 0; llenos = 0
    for (i = 1; i <= n; i++) { if (g[i] == "") vacios++; else { if (length(g[i]) > 4) return 0; llenos++ } }
    if (index(v, "::")) { if (llenos < 3 || llenos > 7) return 0 }
    else if (n != 8) return 0
    c = g[1]; if (c == "") return 0
    if (c ~ /^fe[89ab]/ || c ~ /^f[cd]/ || c ~ /^ff/) return 0
    if (c == "2001" && g[2] == "db8") return 0
    return 1
}
BEGIN {
    while ((getline x < LUG) > 0) lugar[++nl] = x
    while ((getline x < PER) > 0) { sub(/[ \t\r]+$/, "", x); if (x != "" && x !~ /^#/) ok[x] = 1 }
}
{
    i = index($0, ":"); r = substr($0, 1, i - 1); resto = substr($0, i + 1)
    j = index(resto, ":"); n = substr(resto, 1, j - 1) + 0; v = substr(resto, j + 1)
    if (r == "imei") gsub(/[^0-9]/, "", v)
    else if (r == "telefono") { sub(/^[^0-9+]/, "", v); sub(/[^0-9]$/, "", v) }
    else if (r == "telefono-int") sub(/^[^+]/, "", v)
    else if (r == "ipv4") sub(/^[^0-9]+/, "", v)
    else if (r ~ /^clave-(anthropic|sk|xai)$/) sub(/^[^A-Za-z0-9]/, "", v)
    if (r != "palabra-prohibida" && ((v in ok) || interno(r, v))) next
    if ((n SUBSEP v) in visto) next
    visto[n, v] = 1
    print lugar[n] ":" r ":" enmascara(v)
}' "$H" > "$tmp/salida"
[ -s "$tmp/fechas" ] && cat "$tmp/fechas" >> "$tmp/salida"
# Binarios e imágenes: solo los que tienen excepción "binario:<ruta>".
awk -F '\t' -v PER="$permitido" '
BEGIN { while ((getline x < PER) > 0) { sub(/[ \t\r]+$/, "", x); if (x ~ /^binario:/) ok[substr(x, 9)] = 1 } }
!($2 in ok) && !visto[$1, $2]++ { print $1 ":" $2 ": no entra ningún fichero binario ni imagen (excepción: binario:<ruta>)" }
' "$tmp/binarios" >> "$tmp/salida"

# ---- 4. gitleaks, si está disponible ----
gl=
if [ -z "${POCKETALFRED_SIN_GITLEAKS:-}" ] && [ "$modo" != mensaje ]; then
    if [ -n "${GITLEAKS:-}" ]; then gl=$GITLEAKS
    elif command -v gitleaks >/dev/null 2>&1 && gitleaks version >/dev/null 2>&1; then gl=gitleaks
    elif command -v mise >/dev/null 2>&1; then
        d=$(mise where gitleaks 2>/dev/null) && [ -x "$d/gitleaks" ] && gl=$d/gitleaks
    fi
fi
glmal=0
if [ "$modo" = todo ] && [ -z "$gl" ]; then
    if [ -n "${POCKETALFRED_SIN_GITLEAKS:-}" ]; then
        echo "comprobar-privacidad: AVISO: gitleaks saltado a propósito (POCKETALFRED_SIN_GITLEAKS)." >&2
    else
        {
            echo "comprobar-privacidad: NO ENCUENTRO gitleaks y --todo lo exige."
            echo "Instálalo (apk add gitleaks, mise use gitleaks...) o indica uno con GITLEAKS=/ruta."
            echo "Saltarlo a propósito: POCKETALFRED_SIN_GITLEAKS=1 (no lo hagas antes de publicar)."
        } >&2
        exit 2
    fi
fi
if [ -n "$gl" ]; then
    if [ "$modo" = preparado ]; then
        "$gl" git --staged --pre-commit --no-banner --redact --ignore-gitleaks-allow --log-level warn . > "$tmp/gl" 2>&1
    else
        "$gl" git --log-opts=--all --no-banner --redact --ignore-gitleaks-allow --log-level warn . > "$tmp/gl" 2>&1
    fi
    case $? in
        0) ;;
        1) glmal=1; echo "gitleaks ha encontrado algo:"; cat "$tmp/gl" ;;
        *) if [ "$modo" = todo ]; then
               echo "comprobar-privacidad: gitleaks ha fallado y --todo lo exige:" >&2; cat "$tmp/gl" >&2; exit 2
           fi
           echo "comprobar-privacidad: aviso: gitleaks ha fallado; sigo sin él:" >&2; cat "$tmp/gl" >&2 ;;
    esac
fi

if [ -s "$tmp/salida" ] || [ "$glmal" = 1 ]; then
    cat "$tmp/salida"
    {
        echo "comprobar-privacidad ($modo): HAY POSIBLES DATOS PERSONALES O SECRETOS."
        echo "Quítalos. Si un valor es legítimo (un ejemplo, un UUID estándar), añádelo con su motivo"
        echo "a herramientas/privacidad-permitido.txt. Ver docs/PRIVACIDAD.md."
    } >&2
    exit 1
fi
echo "comprobar-privacidad ($modo): limpio${gl:+ (también gitleaks)}." >&2
exit 0
