#!/usr/bin/env python3
"""Resume las señales de las tarjetas en preferencias (solo biblioteca estándar, sin modelo).

    resumir.py [--datos DIR] [--ahora ISO] [--no-rotar] [--no-escribir] [--imprimir]

Lee $XDG_DATA_HOME/pocketalfred/senales.jsonl (y senales.jsonl.1, la rotada) y escribe en la
misma carpeta, de forma atómica y con permisos 600:

    preferencias.json   el resumen completo, por tipo de tarjeta
    preferencias.md     unas pocas líneas para el modelo (lo que devuelve la herramienta MCP
                        `preferencias` de servidor_preferencias.py)

Es aritmética, no un modelo de lenguaje: el mismo fichero de señales y la misma hora dan
siempre el mismo resumen. Formato de las señales (lo escribe nucleo/puente.py, clase Archivo):

    {"t": ISO con zona, "tipo": "vuelo", "accion": "descartar", "por": "deslizar",
     "edad_min": 3, "deshacer": true, "respuesta": "aceptada", "id": "1a2b3c4d"}

"id" es un identificador anónimo de la tarjeta (8 hexadecimales del sha256 del nombre de su
fichero) que une sus señales. Las escriben el puente (acciones, "vista" cuando estuvo en
pantalla y "caducada", con "tocada" si hubo alguna acción antes) y el servidor MCP ("creada",
con "caduca_min" y, si se sabe, "iniciativa").

Qué se calcula, por tipo y para dos ventanas (7 y 30 días):
- descartadas (netas: un Deshacer resta la descartada), y cuántas de ellas "rápido" (la tarjeta
  tenía como mucho RAPIDO_MIN minutos al descartarse);
- conservadas (netas: el Deshacer de un conservar la resta), soltadas, recuperadas del archivo;
- respondidas (invitaciones con respuesta distinta de "pendiente");
- caducadas (la tarjeta llegó a su caducidad sin fijarse y SIN tocarla; las tocadas, como una
  invitación respondida, van aparte en caducadas_tocadas y no son un desenlace), y de ellas
  cuántas sin verla nunca (caducadas_sin_ver: su id no tiene ninguna señal "vista");
- creadas (señal "creada"), de ellas por iniciativa propia, y vistas (una por tarjeta);
- desenlaces = descartadas + conservadas + caducadas sin tocar.
Cada señal pesa 0.5 ** (días / VIDA_MEDIA_DIAS): lo antiguo cuenta menos. Las conclusiones
salen de la ventana de 30 días con peso; no se afirma nada con menos de MIN_MUESTRAS de peso
ni con menos de MIN_SENALES señales.

Rotación: si senales.jsonl pasa de ROTAR_BYTES, se renombra a senales.jsonl.1 (rename atómico;
el puente abre el fichero en cada escritura con O_APPEND|O_CREAT, así que la siguiente línea
crea uno nuevo y no se pierde ninguna). La .1 anterior se pierde, y se borra también si todas
sus líneas tienen más de MAX_DIAS. Lo de más de MAX_DIAS no se cuenta.

Líneas corruptas o con valores fuera de lista se cuentan y se ignoran.

Lo que la persona dijo en la bienvenida del shell (persona.json en la misma carpeta, lo escribe
nucleo/onboarding.py: cómo llamarla y cuánta iniciativa quiere) va al principio de
preferencias.md. No es una señal ni se cuenta: se copia, validado, tal cual.
"""
import argparse
import datetime as dt
import json
import os
import re
import sys

VERSION = 1
VENTANAS = (7, 30)
VIDA_MEDIA_DIAS = 14.0
MIN_MUESTRAS = 5.0         # peso mínimo de desenlaces para concluir algo de un tipo
MIN_SENALES = 5            # y número mínimo de señales sin peso
RAPIDO_MIN = 5             # una tarjeta descartada con esta edad o menos es "rápido"
MAX_DIAS = 90
ROTAR_BYTES = 256 * 1024
MAX_LINEA = 2048
MAX_LINEAS = 50000

UMBRAL_DESCARTA = 0.6
UMBRAL_RAPIDO = 0.5        # fracción de descartes rápidos para "descarta rápido"
UMBRAL_CONSERVA = 0.5
UMBRAL_CADUCA = 0.7

TIPO = re.compile(r"^[a-z][a-z_]{0,23}$")
ACCIONES = ("descartar", "conservar", "soltar", "responder", "recuperar", "caducada",
            "creada", "mostrada", "vista", "vaciar_caducadas")
ID = re.compile(r"^[0-9a-f]{8}$")
NO_LOS_CREA_ALFRED = ("aviso",)   # notificaciones de apps: las pone la sesión, no el modelo

PERSONA = "persona.json"
MAX_NOMBRE = 40
INICIATIVA = {
    "pregunta": "pregunta casi todo. Antes de crear una tarjeta por iniciativa propia, construir o "
                "instalar algo, pregunta. Lo que pida explícitamente, hazlo",
    "equilibrada": "la acordada. Lo que queda en el teléfono y se deshace, hazlo sin preguntar; "
                   "construir o instalar, con punto de restauración y dilo",
    "autonoma": "más autónoma. Además de lo acordado, prepara por tu cuenta lo que veas útil "
                "(tarjetas, borradores, el día ordenado, una app con punto de restauración) y cuéntalo después",
}

RECOMIENDA = {
    "descarta_rapido": "crea menos de este tipo por iniciativa propia; solo si te lo piden o es claramente útil",
    "descarta": "crea menos de este tipo por iniciativa propia",
    "conserva": "suele fijarlas: pon caducidades más largas (dentro de lo que diga la skill tarjetas)",
    "caduca": "suelen caducar sin que las toque: no hace falta crear más; no alargues su caducidad",
    "responde": "responde a estas tarjetas: siguen siendo útiles",
}


def carpeta_datos(explicita=None):
    if explicita:
        return explicita
    base = os.environ.get("XDG_DATA_HOME") or os.path.expanduser("~/.local/share")
    if not os.path.isabs(base):
        base = os.path.expanduser("~/.local/share")
    return os.path.join(base, "pocketalfred")


def a_epoca(valor):
    if not isinstance(valor, str) or len(valor) > 40:
        return None
    try:
        d = dt.datetime.fromisoformat(valor.replace("Z", "+00:00"))
    except ValueError:
        return None
    return d.timestamp() if d.tzinfo else None


def lee_senales(rutas, ahora):
    """Devuelve (señales válidas, número de líneas descartadas)."""
    validas, malas, n = [], 0, 0
    for ruta in rutas:
        try:
            f = open(ruta, "rb")
        except FileNotFoundError:
            continue
        with f:
            for bruta in f:
                n += 1
                if n > MAX_LINEAS:
                    break
                if len(bruta) > MAX_LINEA:
                    malas += 1
                    continue
                try:
                    s = json.loads(bruta.decode("utf-8"))
                except (UnicodeDecodeError, json.JSONDecodeError):
                    malas += 1
                    continue
                if not isinstance(s, dict):
                    malas += 1
                    continue
                t = a_epoca(s.get("t"))
                tipo, accion = s.get("tipo"), s.get("accion")
                if t is None or accion not in ACCIONES or not isinstance(tipo, str):
                    malas += 1
                    continue
                if accion == "vaciar_caducadas" or tipo == "":
                    continue          # acciones sobre el archivo entero, sin tipo
                if not TIPO.match(tipo) or t > ahora + 86400:
                    malas += 1
                    continue
                if t < ahora - MAX_DIAS * 86400:
                    continue
                edad = s.get("edad_min")
                ident = s.get("id")
                validas.append({
                    "t": t, "tipo": tipo, "accion": accion,
                    "edad": edad if isinstance(edad, int) and not isinstance(edad, bool) and edad >= 0 else None,
                    "deshacer": s.get("deshacer") is True,
                    "respuesta": s.get("respuesta") if isinstance(s.get("respuesta"), str) else None,
                    "id": ident if isinstance(ident, str) and ID.match(ident) else None,
                    "tocada": s.get("tocada") is True,
                    "iniciativa": s.get("iniciativa") if isinstance(s.get("iniciativa"), bool) else None,
                })
    validas.sort(key=lambda x: x["t"])
    return validas, malas


def lee_persona(datos):
    """persona.json validado: {"nombre"?, "iniciativa"?} o {} si no hay o no vale."""
    try:
        with open(os.path.join(datos, PERSONA), encoding="utf-8") as f:
            d = json.load(f)
    except (OSError, ValueError):
        return {}
    if not isinstance(d, dict):
        return {}
    r = {}
    n = d.get("nombre")
    if isinstance(n, str):
        n = " ".join("".join(" " if (ord(c) < 32 or c in "«»\"`<>{}[]\\") else c for c in n).split())
        if n:
            r["nombre"] = n[:MAX_NOMBRE]
    if d.get("iniciativa") in INICIATIVA:
        r["iniciativa"] = d["iniciativa"]
    return r


def cuenta(senales, ahora, dias, con_peso):
    """Contadores por tipo en una ventana. Con peso, cada señal vale 0.5 ** (días / vida media)."""
    por_tipo = {}
    limite = ahora - dias * 86400
    # Tarjetas vistas alguna vez (en todo lo leído, no solo en la ventana: la vista suele
    # ser anterior a la caducidad) y vistas ya contadas en esta ventana (una por tarjeta).
    vistas = {s["id"] for s in senales if s["accion"] == "vista" and s["id"]}
    contadas = set()
    for s in senales:
        if s["t"] < limite:
            continue
        w = 0.5 ** (max(0.0, ahora - s["t"]) / 86400 / VIDA_MEDIA_DIAS) if con_peso else 1.0
        c = por_tipo.setdefault(s["tipo"], {
            "senales": 0, "descartadas": 0.0, "rapidas": 0.0, "conservadas": 0.0, "soltadas": 0.0,
            "recuperadas": 0.0, "respondidas": 0.0, "caducadas": 0.0, "caducadas_tocadas": 0.0,
            "caducadas_sin_ver": 0.0, "creadas": 0.0, "creadas_iniciativa": 0.0, "vistas": 0.0,
            "edades": []})
        c["senales"] += 1
        a, rapida = s["accion"], s["edad"] is not None and s["edad"] <= RAPIDO_MIN
        if a == "descartar":
            c["descartadas"] += w
            if rapida:
                c["rapidas"] += w
            if s["edad"] is not None:
                c["edades"].append(s["edad"])
        elif a == "recuperar":
            if s["deshacer"]:            # Deshacer de un descarte: no cuenta como descartada
                c["descartadas"] -= w
                if rapida:
                    c["rapidas"] -= w
            else:
                c["recuperadas"] += w
        elif a == "conservar":
            if s["deshacer"]:            # Deshacer de un soltar
                c["soltadas"] -= w
            else:
                c["conservadas"] += w
        elif a == "soltar":
            if s["deshacer"]:            # Deshacer de un conservar
                c["conservadas"] -= w
            else:
                c["soltadas"] += w
        elif a == "responder":
            c["respondidas"] += w if s["respuesta"] not in (None, "pendiente") else 0.0
        elif a == "caducada":
            if s["tocada"]:              # p. ej. una invitación respondida: ya tuvo su desenlace
                c["caducadas_tocadas"] += w
            else:
                c["caducadas"] += w
                if s["id"] and s["id"] not in vistas:
                    c["caducadas_sin_ver"] += w
        elif a in ("creada", "mostrada"):
            c["creadas"] += w
            if a == "creada" and s["iniciativa"] is True:
                c["creadas_iniciativa"] += w
        elif a == "vista":
            if s["id"] is None or s["id"] not in contadas:
                c["vistas"] += w
                if s["id"]:
                    contadas.add(s["id"])
    for c in por_tipo.values():
        for k in ("descartadas", "rapidas", "conservadas", "soltadas", "recuperadas", "respondidas",
                  "caducadas", "caducadas_tocadas", "caducadas_sin_ver", "creadas", "creadas_iniciativa",
                  "vistas"):
            c[k] = round(max(0.0, c[k]), 2)
        c["rapidas"] = min(c["rapidas"], c["descartadas"])
        c["desenlaces"] = round(c["descartadas"] + c["conservadas"] + c["caducadas"], 2)
        e = sorted(c.pop("edades"))
        c["mediana_edad_descarte_min"] = e[len(e) // 2] if e else None
    return por_tipo


def concluye(c):
    """Una conclusión por tipo (o None) a partir de los contadores con peso de 30 días."""
    base = c["desenlaces"]
    if c["senales"] < MIN_SENALES or base < MIN_MUESTRAS:
        return None
    if c["descartadas"] / base >= UMBRAL_DESCARTA:
        if c["descartadas"] and c["rapidas"] / c["descartadas"] >= UMBRAL_RAPIDO:
            return "descarta_rapido"
        return "descarta"
    if c["conservadas"] / base >= UMBRAL_CONSERVA:
        return "conserva"
    if c["caducadas"] / base >= UMBRAL_CADUCA:
        return "caduca"
    if c["respondidas"] >= MIN_MUESTRAS / 2:
        return "responde"
    return None


def resume(datos, ahora=None, rotar=True):
    """Calcula el resumen. Si rotar, rota senales.jsonl cuando toca. No escribe el resumen."""
    ahora = dt.datetime.now().timestamp() if ahora is None else ahora
    principal = os.path.join(datos, "senales.jsonl")
    vieja = principal + ".1"
    rotado = False
    if rotar:
        rotado = rota(principal, vieja, ahora)
    senales, malas = lee_senales([vieja, principal], ahora)
    ventanas = {f"{d}d": cuenta(senales, ahora, d, con_peso=False) for d in VENTANAS}
    peso = cuenta(senales, ahora, max(VENTANAS), con_peso=True)
    tipos = {}
    for tipo in sorted(set(peso) | set(ventanas["7d"])):
        c = peso.get(tipo)
        conclusion = None if (c is None or tipo in NO_LOS_CREA_ALFRED) else concluye(c)
        tipos[tipo] = {
            "conclusion": conclusion,
            "recomendacion": RECOMIENDA.get(conclusion),
            "30d_con_peso": c,
            "30d": ventanas["30d"].get(tipo),
            "7d": ventanas["7d"].get(tipo),
        }
    return {
        "version": VERSION,
        "generado": dt.datetime.fromtimestamp(ahora).astimezone().replace(microsecond=0).isoformat(),
        "senales": len(senales),
        "lineas_ignoradas": malas,
        "rotado": rotado,
        "parametros": {"vida_media_dias": VIDA_MEDIA_DIAS, "min_muestras": MIN_MUESTRAS,
                       "min_senales": MIN_SENALES, "rapido_min": RAPIDO_MIN, "max_dias": MAX_DIAS},
        "tipos": tipos,
        "persona": lee_persona(datos),
    }


def ultima_fecha(ruta):
    ultimo = None
    with open(ruta, "rb") as f:
        for bruta in f:
            try:
                t = a_epoca(json.loads(bruta.decode("utf-8")).get("t"))
            except (UnicodeDecodeError, json.JSONDecodeError, AttributeError):
                continue
            if t is not None and (ultimo is None or t > ultimo):
                ultimo = t
    return ultimo


def rota(principal, vieja, ahora):
    try:
        if os.path.exists(vieja):
            ultimo = ultima_fecha(vieja)
            if ultimo is None or ultimo < ahora - MAX_DIAS * 86400:
                os.unlink(vieja)
        if os.path.getsize(principal) > ROTAR_BYTES:
            os.replace(principal, vieja)
            return True
    except FileNotFoundError:
        pass
    return False


def fmt(x):
    return str(int(x)) if float(x).is_integer() else f"{x:.1f}".replace(".", ",")


def a_texto(r):
    """Unas pocas líneas para el modelo. Sin fechas de cada señal ni nada que identifique tarjetas."""
    previas = []
    persona = r.get("persona") or {}
    if persona:
        previas.append("Lo que la persona eligió en la bienvenida (lo ha dicho ella: vale como lo que pida en la conversación):")
        if persona.get("nombre"):
            previas.append(f"- Quiere que la llames «{persona['nombre']}».")
        if persona.get("iniciativa"):
            previas.append(f"- Iniciativa: {INICIATIVA[persona['iniciativa']]}.")
            previas.append("- Con cualquier nivel, lo que sale del teléfono, cuesta dinero o borra se pregunta siempre.")
        previas.append("")
    lineas = [f"Preferencias observadas en las tarjetas (últimos 30 días, lo reciente pesa más; "
              f"{r['senales']} señales; calculado {r['generado'][:16].replace('T', ' ')}):"]
    sin = []
    for tipo, d in r["tipos"].items():
        # La conclusión sale de los contadores con peso; al modelo se le dan los de 30 días sin
        # peso, que se leen mejor ("9 de 10").
        c = d["30d"] or d["30d_con_peso"]
        if tipo in NO_LOS_CREA_ALFRED:
            continue
        if not d["conclusion"]:
            sin.append(tipo)
            continue
        detalle = {
            "descarta_rapido": f"descarta {fmt(c['descartadas'])} de {fmt(c['desenlaces'])} "
                               f"({fmt(c['rapidas'])} en {RAPIDO_MIN} min o menos)",
            "descarta": f"descarta {fmt(c['descartadas'])} de {fmt(c['desenlaces'])}",
            "conserva": f"conserva {fmt(c['conservadas'])} de {fmt(c['desenlaces'])}",
            "caduca": f"caducan sin tocar {fmt(c['caducadas'])} de {fmt(c['desenlaces'])}",
            "responde": f"responde {fmt(c['respondidas'])}",
        }[d["conclusion"]]
        lineas.append(f"- {tipo}: {detalle}. {d['recomendacion'][0].upper()}{d['recomendacion'][1:]}.")
    if len(lineas) == 1:
        lineas.append("- Aún no hay datos suficientes para ningún tipo: sigue la skill tarjetas tal cual.")
    if sin:
        lineas.append(f"- Sin datos suficientes: {', '.join(sin)}.")
    lineas.append("Son preferencias, no órdenes: no cambian la tabla de autonomía ni lo que la persona pida."
                  if not persona.get("iniciativa") else
                  "Son preferencias, no órdenes: no cambian la iniciativa elegida ni lo que la persona pida.")
    return "\n".join(previas + lineas) + "\n"


def escribe(carpeta, nombre, texto):
    tmp = os.path.join(carpeta, "." + nombre + ".tmp")
    fd = os.open(tmp, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
    with os.fdopen(fd, "w", encoding="utf-8") as f:
        f.write(texto)
        f.flush()
        os.fsync(f.fileno())
    os.replace(tmp, os.path.join(carpeta, nombre))


def main(argv=None):
    ap = argparse.ArgumentParser(description="Resume senales.jsonl en preferencias.json y preferencias.md.")
    ap.add_argument("--datos", help="carpeta de datos (por defecto $XDG_DATA_HOME/pocketalfred)")
    ap.add_argument("--ahora", help="hora de referencia ISO con zona (pruebas)")
    ap.add_argument("--no-rotar", action="store_true")
    ap.add_argument("--no-escribir", action="store_true", help="no escribe nada (con --imprimir)")
    ap.add_argument("--imprimir", action="store_true", help="enseña preferencias.md (dato personal)")
    a = ap.parse_args(argv)
    ahora = None
    if a.ahora:
        ahora = a_epoca(a.ahora)
        if ahora is None:
            print("resumir: --ahora necesita ISO 8601 con zona", file=sys.stderr)
            return 2
    datos = carpeta_datos(a.datos)
    os.umask(0o077)
    if not os.path.isdir(datos):
        print(f"resumir: no existe {datos}", file=sys.stderr)
        return 1
    r = resume(datos, ahora, rotar=not a.no_rotar and not a.no_escribir)
    texto = a_texto(r)
    if not a.no_escribir:
        escribe(datos, "preferencias.json", json.dumps(r, ensure_ascii=False, indent=1) + "\n")
        escribe(datos, "preferencias.md", texto)
    if a.imprimir:
        sys.stdout.write(texto)
    con = sum(1 for d in r["tipos"].values() if d["conclusion"])
    # Al registro, solo números: ni tipos ni conclusiones.
    print(f"resumir: {r['senales']} señales, {r['lineas_ignoradas']} líneas ignoradas, "
          f"{len(r['tipos'])} tipos, {con} con conclusión{', rotado' if r['rotado'] else ''}", file=sys.stderr)
    return 0


if __name__ == "__main__":
    sys.exit(main())
