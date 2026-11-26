# Voz local

Reconocimiento (voz a texto) y síntesis (texto a voz) en español, en la CPU del teléfono y sin
red. Medido el 2026-11-25 en `komodo` (Pixel 9 Pro XL, Tensor G4: 1 Cortex-X4 a 2,69 GHz, 3
Cortex-A720 a 2,37 GHz, 4 Cortex-A520 a 1,95 GHz; 16 GB; postmarketOS edge, musl, aarch64).

**Todo fue fichero a fichero.** El audio del teléfono existe a bajo nivel pero no está disponible
para aplicaciones, y los altavoces aún no tienen su firmware de protección: no se reprodujo ni se
grabó nada, en el teléfono ni en el ordenador. Las medidas corren con un vigilante que corta el
proceso si abre `/dev/snd` o cualquier socket (PipeWire y PulseAudio van por socket); no saltó
ninguna vez. `voz/sintetizar.py` solo escribe ficheros normales (rechaza `-`, `/dev`, FIFOs...).

## Recomendación

| Uso | Motor | Modelo | Números (4 hilos, cpu4-7) |
|---|---|---|---|
| Voz a texto | onnx-asr 0.12 + onnxruntime 1.30 | **Parakeet TDT 0.6B v3**, int8 | 0,32-0,39 s por frase de 3-5 s con el modelo cargado; RTF 0,09; WER 1,8 % en voz humana; carga 2,2 s; 0,9 GB de RSS |
| Fin de frase | onnxruntime | **Silero VAD 6.2** | 0,28 ms por trozo de 32 ms (un A720); fin detectado 0,7 s después de callar |
| Texto a voz | Piper 1.8 (apk) | **es_ES davefx medium** | 0,24 s para una frase corta; 1,3-1,5 s para un párrafo de 19 s de audio; RTF 0,07; carga 1,8 s; 0,37 GB |

Alternativas:

- **Menos memoria en voz a texto**: Whisper base q8_0 (pywhispercpp). 230 MB en vez de 900, pero
  5 veces más lento (1,7-1,9 s por frase) y con 4-5 veces más errores (WER 8,3 % humano, 21 %
  sintético). No hay una alternativa medida que dé **más calidad** que Parakeet; la siguiente
  candidata sería Canary 1B v2 (también en onnx-asr), sin probar.
- **Más rapidez**: Parakeet ya es lo más rápido de lo medido con calidad útil. Con 1 hilo (solo el
  X4) sigue en 0,52-0,56 s por frase: se puede dejar el resto de la CPU a la interfaz.
- **Otra voz**: es_ES sharvard medium (Piper, dos hablantes, hombre y mujer), mismo coste que
  davefx. Su dataset es CC BY 3.0 (exige atribución); el de davefx es CC0.

Nadie ha escuchado todavía ninguna de las voces: la naturalidad está sin juzgar. Lo único medido
es la inteligibilidad para una máquina, y es parecida: Parakeet transcribió las frases de davefx
con 4 errores y las de sharvard con 3 (de 102 palabras cada voz).

## Resultados

Medida `a` (todo) y `b` (repetición de lo principal). Hilos fijados con `taskset`: 1 hilo en la
cpu7 (X4), 4 en las cpu4-7 (3 A720 + X4) y 8 en todas. Otro agente usaba a la vez la GPU y algo de
CPU (sesión gráfica sin pantalla): la carga media antes de cada prueba estuvo entre 1 y 6, y va en
la tabla. La repetición `b` dio lo mismo con un margen del 10 %.

- **RTF**: segundos de proceso por segundo de audio, sin contar la primera frase tras cargar.
- **Frase 3-5 s**: mediana de lo que tarda una frase de 3 a 5,5 s con el modelo ya cargado.
- **1.ª frase**: la primera transcripción después de cargar (en frío).
- **WER**: tasa de error por palabra tras normalizar (minúsculas, sin tildes ni puntuación, cifras
  en palabras). Solo vale la columna de 4 hilos, que usa todo el conjunto: 12 frases humanas (168
  palabras) y 20 sintéticas (204 palabras). Con 1 y 8 hilos se usan 8 frases.

### Voz a texto

| Motor | Hilos | Carga (s) | RTF | Frase 3-5 s (s) | 1.ª frase (s) | RSS máx. (MB) | WER humano | WER sintético | loadavg |
|---|---|---|---|---|---|---|---|---|---|
| **parakeet** | 1 | 2,24 | 0,120 | 0,56 | 0,87 | 899 | | | 4,8 |
| **parakeet** | 4 | 2,22 | 0,086 | 0,32 | 0,57 | 907 | **1,8 % (3/168)** | **3,4 % (7/204)** | 5,8 |
| **parakeet** | 8 | 2,32 | 0,146 | 0,88 | 0,91 | 927 | | | 1,2 |
| parakeet (b) | 1 | 2,08 | 0,112 | 0,52 | 0,80 | 899 | | | 4,6 |
| parakeet (b) | 4 | 2,21 | 0,091 | 0,39 | 0,59 | 911 | 1,8 % (3/168) | 9,8 % (10/102) ¹ | 4,2 |
| canary-180m-flash | 1 | 0,71 | 0,119 | 0,50 | 0,51 | 512 | | | 4,5 |
| canary-180m-flash | 4 | 0,84 | 0,109 | 0,42 | 0,46 | 516 | 14,3 % (24/168) | 50,0 % (102/204) | 5,5 |
| canary-180m-flash | 8 | 0,94 | 0,185 | 0,98 | 0,78 | 536 | | | 1,8 |
| whisper-tiny q8_0 | 1 | 0,14 | 0,357 | 1,94 | 2,04 | 191 | | | 4,2 |
| whisper-tiny q8_0 | 4 | 0,14 | 0,183 | 0,77 | 0,77 | 191 | 11,9 % (20/168) | 26,5 % (54/204) | 5,2 |
| whisper-tiny q8_0 | 8 | 0,14 | 0,184 | 1,08 | 1,08 | 176 | | | 2,8 |
| whisper-base q8_0 | 1 | 0,15 | 0,781 | 4,38 | 4,65 | 232 | | | 3,9 |
| whisper-base q8_0 | 4 | 0,15 | 0,403 | 1,70 | 1,68 | 230 | 8,3 % (14/168) | 21,1 % (43/204) | 4,9 |
| whisper-base q8_0 | 8 | 0,15 | 0,362 | 1,91 | 1,93 | 236 | | | 3,2 |
| whisper-base (b) | 4 | 0,15 | 0,396 | 1,86 | 2,09 | 235 | 8,3 % (14/168) | 13,7 % (14/102) ¹ | 4,8 |
| whisper-small q8_0 | 1 | 0,19 | 2,870 | 15,93 | 15,98 | 506 | | | 2,7 |
| whisper-small q8_0 | 4 | 0,20 | 1,519 | 6,39 | 6,44 | 489 | 4,2 % (7/168) | 14,7 % (30/204) | 4,6 |
| whisper-small q8_0 | 8 | 0,20 | 1,366 | 7,69 | 7,17 | 481 | | | 3,9 |
| whisper-small q5_1 | 1 | 0,18 | 3,940 | 21,84 | 21,84 | 407 | | | 1,5 |
| whisper-small q5_1 | 4 | 0,20 | 2,169 | 9,22 | 8,56 | 436 | 3,6 % (6/168) | 14,7 % (30/204) | 4,0 |
| whisper-small q5_1 | 8 | 0,19 | 1,795 | 10,24 | 10,39 | 433 | | | 6,7 |

¹ En `b` solo se resintetizó la voz davefx, y Piper no da dos veces el mismo audio (tiene ruido
en la duración de los fonemas): de ahí la diferencia en las frases sintéticas.

### Texto a voz

Frase corta: mediana de las 10 frases de uso (`voz/pruebas/frases.tsv`, de 1 a 4 s de audio).
Párrafo: 71 palabras (unos 19 s de audio con Piper).

| Motor | Hilos | Carga (s) | Frase corta (s) | Párrafo (s) | Audio del párrafo (s) | RTF | RSS máx. (MB) | loadavg |
|---|---|---|---|---|---|---|---|---|
| **piper davefx** | 1 | 1,82 | 0,43 | 2,27 | 18,7 | 0,124 | 369 | 2,1 |
| **piper davefx** | 4 | 1,74 | **0,24** | **1,31** | 19,1 | **0,068** | 373 | 1,1 |
| **piper davefx** | 8 | 1,73 | 0,38 | 1,94 | 19,1 | 0,107 | 374 | 1,4 |
| piper davefx (b) | 1 | 1,88 | 0,43 | 2,47 | 19,0 | 0,129 | 377 | 4,4 |
| piper davefx (b) | 4 | 1,76 | 0,24 | 1,49 | 19,1 | 0,075 | 383 | 4,4 |
| piper sharvard | 1 | 1,77 | 0,41 | 2,29 | 19,6 | 0,121 | 389 | 1,9 |
| piper sharvard | 4 | 1,78 | 0,23 | 1,34 | 19,6 | 0,068 | 392 | 1,3 |
| piper sharvard | 8 | 1,82 | 0,34 | 2,11 | 19,7 | 0,107 | 391 | 1,9 |
| kokoro v1.0 int8, ef_dora | 1 | 0,64 | 3,21 | 18,50 | 23,6 | 0,789 | 293 | 1,8 |
| kokoro v1.0 int8, ef_dora | 4 | 0,69 | 2,66 | 16,16 | 23,6 | 0,675 | 295 | 1,5 |
| kokoro v1.0 int8, ef_dora | 8 | 0,70 | 3,58 | 21,78 | 23,6 | 0,898 | 298 | 2,8 |

### Lo que se ve en las transcripciones

- **Parakeet**: casi todo bien, con mayúsculas, puntuación y cifras a veces en palabras y a veces
  en dígitos. Fallos: «fuego» → «Fu» (h04), «sitios online» → «sition» (h10), «llego» →
  «Llevo», «Bluetooth» → «Betox»/«blue Todd», «¿Qué...?» a veces sin signos. Nombres propios bien:
  las ciudades, el aeropuerto, la aerolínea, el restaurante, el nombre de pila y «Alfred».
- **Canary 180M Flash**: rápido pero poco fiable. Devuelve frases vacías (3 de 32), corta frases a
  la mitad y una vez entró en bucle (las mismas dos palabras repetidas 24 veces). Descartado.
- **Whisper tiny/base**: confunde palabras con frecuencia con la voz sintética (frases enteras
  irreconocibles, el nombre del restaurante partido, «de Solina» por «gasolina»). **Whisper small**
  mejora la voz humana (4 %) pero sigue fallando nombres propios (ciudad y aeropuerto partidos o
  cambiados) y tarda 6-9 s por frase.
- Con 8 hilos todo va más lento que con 4: los A520 frenan a los demás. Con 4 hilos en cpu4-7 se
  obtiene lo mejor.
- La rueda de pywhispercpp está compilada para ARMv8 genérico (`NEON = 1 | ARM_FMA = 1`, sin
  dotprod, i8mm ni SVE). Un whisper.cpp nativo iría bastante más rápido, pero exige compilar.

## Pulsar para hablar, de extremo a extremo

1. **Captura**: cuando el micrófono esté disponible en PipeWire, el orbe abre un flujo de captura
   mono a 16 kHz (PipeWire remuestrea desde los 48 kHz del micrófono) solo mientras está pulsado o
   escuchando. Nada se guarda en disco salvo que haga falta (y entonces en `$XDG_RUNTIME_DIR`).
2. **Fin de frase**: `FinDeFrase` (Silero VAD) recibe trozos de 512 muestras (32 ms). Cuando ha
   oído voz y lleva 700 ms sin oírla, corta. Se puede bajar a 500 ms. Soltar el orbe también corta.
3. **Transcripción**: un proceso residente (`motores.py continuo stt parakeet --hilos 4`, en
   cpu4-7) con el modelo ya cargado: 0,3-0,4 s por frase. Sin residente, hay que sumar 2,2 s de
   carga (y 0,9 GB mientras viva). El texto va al puente de Hermes como una petición escrita.
4. **Respuesta en voz alta** (opcional): Piper sintetiza frase a frase según llega la respuesta;
   la primera frase está lista en unos 0,25 s. El WAV sale con el pico limitado a -6 dBFS
   (`--techo`), pero el **techo de volumen de verdad tiene que estar en el sistema** (límite en
   PipeWire/WirePlumber o en el amplificador) y no se podrá reproducir nada hasta que los
   altavoces tengan su protección.

Latencia esperable, desde que la persona deja de hablar hasta que el texto está en el puente:
**unos 1,0-1,1 s** (0,7 s de silencio para decidir que ha acabado + 0,3-0,4 s de Parakeet). Luego
va lo que tarde el modelo de lenguaje, y la primera frase hablada sale unos 0,25 s después de que
llegue. Con el orbe en «pulsar y soltar» (sin esperar al silencio) quedan 0,3-0,4 s.

## Palabra de activación («Alfred»)

Solo valoración, nada instalado:

- **openWakeWord** (código Apache 2.0): modelos ONNX/TFLite pequeños, corre en onnxruntime, y un
  modelo propio se entrena con frases sintéticas (podría usar las voces de Piper en español). Los
  modelos preentrenados son CC BY-NC-SA. Es la opción más razonable.
- **microWakeWord** (Apache 2.0, de ESPHome): aún más ligero, pensado para microcontroladores;
  también se entrena con muestras sintéticas.
- **Porcupine** (Picovoice): muy bueno y con español, pero privativo y con clave de acceso que se
  valida contra sus servidores. Choca con la privacidad del proyecto.
- **Reconocimiento continuo con VAD + Parakeet** buscando «Alfred»: funciona sin entrenar nada
  (Parakeet transcribió «Alfred» bien), pero cuesta CPU y batería cada vez que hay voz cerca.
- Vosk con gramática cerrada y sherpa-onnx KWS: sin ruedas para musl (ver abajo).

Una palabra de activación siempre escuchando es además una decisión de privacidad y de batería;
mejor empezar por pulsar para hablar.

## Qué se instaló y dónde

`instalar/08-voz.sh` lo reproduce con versiones y sumas fijadas (lo que funcionó, tal cual):

- **apk** (con `--simulate` antes): `py3-piper-tts` 1.8.0 (testing) y `uv` 0.13.7. Arrastran
  `py3-onnxruntime` 1.30.0, `py3-numpy` 2.5.5, `openblas`, `espeak-ng` 1.52.0 y `pcaudiolib`, unos
  195 MiB. Nada de kernel, dispositivo, firmware, Mesa, PipeWire/ALSA/Pulse ni compiladores.
  `pcaudiolib` (dependencia de espeak-ng) enlaza con `libasound`, que ya estaba; Piper inicializa
  espeak-ng en modo síncrono, sin salida de audio (`AUDIO_OUTPUT_SYNCHRONOUS`).
- **Entorno** `~/.local/share/pocketalfred/voz/venv` (25 MB, Python 3.14 del sistema con sus
  paquetes): `pywhispercpp` 1.5.1 (rueda musllinux con whisper.cpp 1.8.5), `onnx-asr` 0.12.0,
  `tqdm` y `platformdirs`, de PyPI con `--require-hashes`.
- **Modelos** en `~/.local/share/pocketalfred/voz/modelos` (700 / 600):

| Conjunto | Modelo | Tamaño | Fuente |
|---|---|---|---|
| recomendado | Parakeet TDT 0.6B v3 int8 (codificador + decodificador, vocabulario) | 639 MB | `istupakov/parakeet-tdt-0.6b-v3-onnx` (Hugging Face) |
| recomendado | Silero VAD 6.2 | 2,2 MB | `istupakov/silero-vad-onnx` |
| recomendado | Piper es_ES davefx medium | 61 MB | `rhasspy/piper-voices` |
| alternativa | Whisper base q8_0 | 78 MB | `ggerganov/whisper.cpp` |
| alternativa | Piper es_ES sharvard medium | 73 MB | `rhasspy/piper-voices` |
| medidas | Canary 180M Flash int8, Whisper tiny q8_0, small q5_1 y q8_0, Kokoro v1.0 int8 + voces | 0,9 GB | `istupakov/canary-180m-flash-onnx`, `ggerganov/whisper.cpp`, releases de `thewh1teagle/kokoro-onnx` |

En el teléfono quedan lo recomendado y las alternativas: **853 MB de modelos + 25 MB de entorno +
unos 195 MiB de apk**. Los descartados se borraron (`08-voz.sh medidas` los vuelve a bajar).
Comprobado que transcribe y sintetiza sin red (`unshare -rn`, sin interfaz de red).

Los WAV de prueba y los resultados viven en `~/.local/share/pocketalfred/voz/pruebas` y
`.../voz/medidas` (28 MB), nunca en el repo.

## Licencias

| Pieza | Licencia | Notas |
|---|---|---|
| onnx-asr | MIT | |
| onnxruntime, numpy | MIT, BSD | de apk |
| pywhispercpp, whisper.cpp | MIT | |
| Piper (piper1-gpl) 1.8 | **GPL-3.0-or-later** | apk dice MIT, pero el paquete y el repositorio son GPL-3. `voz/motores.py` lo importa: el programa que corre es GPL; el código de pocketAlfred (MIT) es compatible |
| espeak-ng | GPL-3.0-or-later | lo usa Piper para los fonemas |
| Parakeet TDT 0.6B v3 | CC BY 4.0 (NVIDIA) | redistribuible con atribución |
| Canary 180M Flash | CC BY 4.0 (NVIDIA) | |
| Whisper | MIT (OpenAI) | |
| Silero VAD | MIT | |
| Piper davefx | repositorio MIT; dataset CC0 | |
| Piper sharvard | repositorio MIT; dataset CC BY 3.0 (Sharvard corpus) | atribución |
| Kokoro-82M | Apache 2.0; kokoro-onnx MIT | |

Todo permite que la persona lo descargue; los modelos CC BY permiten además redistribuirlos con
atribución. Nada va en el repo.

## Descartados

- **whisper.cpp de Alpine** (`whisper.cpp` 1.9.5, community): roto en edge el 2026-11-25; pide
  `libggml.so.0` y `libggml-base.so.0`, que ya no existe (`libggml` 1.0.0 cambió de versión).
  Se usó la rueda musllinux de pywhispercpp en su lugar.
- **Moonshine** (`moonshine-voice`, con español): solo ruedas manylinux (glibc); la versión ONNX
  antigua (`useful-moonshine-onnx`) arrastra numba y librosa, sin ruedas para musl.
- **Vosk**: solo rueda manylinux.
- **sherpa-onnx** (voz a texto y texto a voz): solo ruedas y binarios para glibc.
- **faster-whisper**: depende de CTranslate2, sin rueda para musl.
- **Canary 180M Flash**: frases vacías y bucles (ver arriba).
- **Whisper small**: 6-9 s por frase con 4 hilos.
- **Kokoro**: RTF 0,68 (10 veces más lento que Piper) y su paquete arrastra phonemizer y un
  espeak-ng para glibc. Se midió con un conductor propio (fonemas de espeak-ng de Piper y
  vocabulario de kokoro-onnx), así que su calidad en español no es la que daría el paquete oficial.

## Audio de prueba

- **Humano**: 12 frases de [Tatoeba](https://tatoeba.org) con audio (`voz/pruebas/humano.tsv`, con
  números de frase y de audio): 5 de la voz `hayastan` (CC BY 4.0) y 7 de `marcelostockle` (CC
  BY-NC 4.0, uso no comercial, aceptable para pruebas locales). Textos de las frases: CC BY 2.0 FR
  (Tatoeba). Unos 2,4 MB en WAV. `voz/medir.sh preparar` los baja y los convierte en el ordenador.
- **Sintético**: las 10 frases de uso de `voz/pruebas/frases.tsv` (inventadas), sintetizadas con
  las dos voces de Piper. Son más fáciles que la voz real en acústica, pero ponen a prueba los
  nombres propios y las cifras.

**Ojo con las cifras de las frases sintéticas.** Después de medir, las frases de uso y el párrafo
de `frases.tsv` se sustituyeron por equivalentes con lugares y nombres genéricos o de otros países
(la misma forma: un viaje, un vuelo con hora, un mensaje a alguien, una reserva en un restaurante,
el tiempo en una ciudad). Todas las cifras de este documento que salen de esas frases (WER
sintético, frase corta y párrafo de texto a voz, palabras contadas) corresponden al **conjunto
original**, no se han vuelto a medir con el nuevo y pueden cambiar un poco. Las frases humanas
(`humano.tsv`) no han cambiado.

Ninguna frase se grabó: no hay voz de la persona ni del teléfono en las pruebas.

## Ficheros

- `voz/transcribir.py <wav>`: imprime el texto (biblioteca estándar; lanza el motor del entorno).
- `voz/sintetizar.py "<texto>" <salida.wav>`: escribe el WAV; nunca abre un dispositivo de audio.
- `voz/motores.py`: los motores (corre en el entorno). Incluye el modo residente
  (`continuo stt <motor>`) y el detector de fin de frase (`vad <wav>`).
- `voz/medir.sh` y `voz/medir.py`: las medidas de este documento, reproducibles.
- `instalar/08-voz.sh`: la instalación.

## Pendiente

- Escuchar las voces en el ordenador (los WAV están en `.../voz/medidas/a/wav/`) y elegir entre
  davefx y sharvard. Nadie las ha oído.
- Probar con la voz real de la persona y con el micrófono del teléfono (ruido, distancia, 48 kHz).
- Captura desde PipeWire a 16 kHz y techo de volumen en el sistema, cuando el audio esté listo.
- Conectar el proceso residente al orbe y al puente de Hermes (servicio de usuario o hijo del
  shell: decisión de quien lleva `nucleo/` y `shell/`).
- Medir con el teléfono en reposo: todas las medidas se hicieron con otro agente usando GPU y CPU.
- Batería y temperatura con uso continuado (no medido).
- Si `whisper.cpp` de Alpine se arregla, ver si su ggml usa dotprod/i8mm (podría acercar Whisper a
  Parakeet en velocidad, no en calidad).
- Palabra de activación: entrenar un modelo de openWakeWord para «Alfred» si se quiere.
