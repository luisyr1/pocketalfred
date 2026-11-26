"""Adaptador "teams": ESBOZO, sin implementar. No abre conexiones ni lee credenciales.

Está para fijar la forma; `disponible = False` y todos sus métodos dicen "no_disponible".
Cómo sería (pendiente de decidir con la persona dueña, ver docs/FUENTES.md):

- Microsoft Graph con el flujo de código de dispositivo (la persona entra desde otro aparato,
  como en el onboarding de DISENO.md), permisos delegados de solo lectura (`Chat.Read`,
  `ChannelMessage.Read.All` si hace falta) y nada de `*.Send` ni `*.ReadWrite`.
- El token de refresco vive en el llavero (Secret Service) o en un fichero 600 fuera de
  ~/.hermes, nunca en el entorno de Hermes ni en fuentes.json. No sale del servidor.
- `listar(limite)`: `GET /me/chats?$top=...` y, por chat, `GET /chats/{id}/messages?$top=...`
  (o la consulta delta), solo id, fecha y tamaño. `obtener(ref)`: un mensaje; `body.content`
  viene en HTML: se quita con el mismo `sin_etiquetas` del adaptador carpeta y va al lector con
  el esquema `mensaje` ("De:" = displayName del remitente, sin su id de Azure AD).
- Solo HTTPS a graph.microsoft.com y login.microsoftonline.com con verificación de certificado;
  tiempo máximo por petición; sin seguir enlaces del contenido ni descargar adjuntos (de los
  adjuntos solo el tipo, como en el correo).
- Alternativa sin red en este servidor: un exportador aparte que deje un .json por mensaje
  ({"tipo": "mensaje", "de", "fecha", "texto"}) en ~/.local/share/pocketalfred/fuentes/teams/,
  y el adaptador carpeta tal cual.
"""
from . import Adaptador


class Teams(Adaptador):
    nombre = "teams"
    disponible = False
