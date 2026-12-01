# Despliegue local

Guía para levantar Phishing Club en una estación de trabajo con Docker Desktop
(Windows). Para el entorno de desarrollo con `make` y recarga en caliente, ver el
[`DEVELOPMENT.md`](../DEVELOPMENT.md) upstream.

## Requisitos

- Docker Desktop con engine Linux en ejecución.
- Puertos libres: `8000` (administración), `8080` (phishing HTTP), `8443`
  (phishing HTTPS) y `443` para el laboratorio completo.
- 2 GB de RAM libres como mínimo si se usa la imagen oficial.

## Puertos y conflicto con Zebra

En este equipo `80` y `443` los ocupa `ppme-service` (Zebra Printer Profile
Manager Enterprise). Sin `443` el stack funciona en `8080`/`8443`, pero las URLs
que genera Phishing Club son `https://<dominio>` sin puerto y el flujo de
campaña no se puede probar.

`local/scripts/desktop-lab.ps1` detiene `ppme-service` mientras dura el
laboratorio y lo reactiva con `-Down`. Comprobar el ocupante:

```powershell
netstat -ano | Select-String "LISTENING" | Select-String ":80\s|:443\s"
Get-Process -Id <PID> | Select-Object Id,ProcessName
```

Zebra tiene inicio automático: tras reiniciar Windows vuelve a tomar el 443 y el
stack no arranca hasta ejecutar `desktop-lab.ps1` otra vez.

## Modos de ejecución

**1. Laboratorio completo (recomendado)**

`docker-compose.lab.yml`, versionado en el repo. Publica `80`, `443` y `8000`
más Mailpit:

```yaml
services:
  phishingclub:
    image: ghcr.io/phishingclub/phishingclub:latest
    container_name: phishingclub
    restart: always
    init: true
    volumes:
      - ./config:/app/config
      - phishingclub-data:/app/data
      - ./data/certs/own-managed:/app/data/certs/own-managed
    ports:
      - "127.0.0.1:80:8080"
      - "127.0.0.1:443:8443"
      - "127.0.0.1:8000:8000"
    networks:
      - phishingclub

  mailpit:
    image: axllent/mailpit:latest
    container_name: lab-mailpit
    restart: always
    environment:
      MP_SMTP_TLS_CERT: /certs/cert.pem
      MP_SMTP_TLS_KEY: /certs/cert.key
    volumes:
      - ./config/certs/mailpit:/certs:ro
    ports:
      - "127.0.0.1:1025:1025"
      - "127.0.0.1:8025:8025"
    networks:
      - phishingclub

networks:
  phishingclub:
    driver: bridge

volumes:
  phishingclub-data:
    name: phishingclub-data
```

**2. Sin 443 (solo preparar contenido)**

`docker-compose.local.yml`, local y no versionado. Usa `8080`/`8443` en lugar de
`443`; sirve para editar plantillas, pero no para probar el flujo completo.

**3. Alternativa WSL (sin tocar Zebra)**

El stack corre en Docker dentro de Debian (WSL2). Ver
[Alternativa WSL](#alternativa-wsl).

## Arranque

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File local\scripts\desktop-lab.ps1
```

El script:
1. detiene `ppme-service` (pide UAC),
2. genera el certificado self-signed de `lab.127.0.0.1.nip.io` si falta,
3. levanta `phishingclub` y `mailpit` con el compose del laboratorio.

Apagado (baja el stack y reactiva Zebra):

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File local\scripts\desktop-lab.ps1 -Down
```

El proyecto se llama `phishingclub` para no mezclarse con los contenedores
`paware-*` del stack anterior.

## Acceso

| Servicio | URL | Notas |
| --- | --- | --- |
| Panel de administración | `https://localhost:8000` | Certificado autofirmado; aceptar la excepción |
| Phishing (laboratorio) | `https://lab.127.0.0.1.nip.io` | Puerto 443; 404 en la raíz es normal |
| Phishing HTTP | `http://localhost:8080` | Sin TLS, para pruebas puntuales |
| Phishing HTTPS | `https://localhost:8443` | Certificado del dominio configurado |
| Mailpit | `http://localhost:8025` | Buzón de laboratorio |

Las credenciales iniciales se imprimen **una sola vez** en el arranque:

```powershell
docker logs phishingclub | Select-String -Pattern "Username|Password"
```

Cámbialas en el primer inicio de sesión. No las guardes en documentación ni en
el repositorio.

## Datos persistentes

| Ruta | Contenido |
| --- | --- |
| Volumen `phishingclub-data` | Base SQLite, assets y certificados por dominio (`/app/data`) |
| `data/certs/own-managed/<dominio>/` | Bind mount de certificados; se puede regenerar desde el host |
| `config/config.json` | Configuración de la instancia |
| `config/certs/admin/` | Certificados del panel; incluye `private.pem` |
| `config/certs/mailpit/` | Certificado STARTTLS de Mailpit |

La base **no** está en el bind mount de Windows: SQLite sobre ese mount pierde
escrituras y bloquea el archivo. Vive en el volumen Docker; el host no puede
leerla directamente.

Excluidos de git mediante `.git/info/exclude`:

```text
/config/config.json
/config/certs/
/data/
/docker-compose.local.yml
/docker-compose.wsl.yml
/.serena/
```

Respaldo y restauración del volumen:

```powershell
docker run --rm -v phishingclub-data:/data -v "${PWD}:/backup alpine `
  tar czf /backup/phishingclub-data.tgz -C /data .

docker run --rm -v phishingclub-data:/data -v "${PWD}:/backup alpine `
  tar xzf /backup/phishingclub-data.tgz -C /data
```

Para inspeccionar la base sin la API, copia el directorio completo (incluye
`-wal`; copiar solo `db.sqlite3` da datos obsoletos):

```powershell
docker cp phishingclub:/app/data $env:TEMP\pc-data
```

`docker-compose.lab.yml` **sí** se versiona.

## Certificado del laboratorio

El dominio `lab.127.0.0.1.nip.io` resuelve a `127.0.0.1` por DNS público, sin
editar `hosts`. El certificado es self-signed, dura 30 días y vive en
`data/certs/own-managed/lab.127.0.0.1.nip.io/` como `cert.pem` y `cert.key`
(bind mount sobre el volumen).

El navegador mostrará aviso de certificado. Brave puede bloquear directamente el
dominio; para la auto-prueba se puede aceptar la excepción o usar la variante
HTTP. Para una campaña real se necesita un certificado válido.

Regenerarlo:

```powershell
wsl -d Debian -u root -- bash /mnt/c/<ruta-al-repo>/local/scripts/make-cert.sh `
  lab.127.0.0.1.nip.io /mnt/c/<ruta-al-repo>/data/certs/own-managed/lab.127.0.0.1.nip.io
```

Phishing Club cachea los certificados al arrancar; reinicia el contenedor
después de generarlo.

## Operación básica

```powershell
# laboratorio
docker compose -p phishingclub -f docker-compose.lab.yml ps
docker compose -p phishingclub -f docker-compose.lab.yml logs -f
docker compose -p phishingclub -f docker-compose.lab.yml restart

# sin 443
docker compose -p phishingclub -f docker-compose.local.yml ps
```

Reinicio desde cero (borra datos locales, incluido el volumen):

```powershell
docker compose -p phishingclub -f docker-compose.lab.yml down -v
Remove-Item -Recurse -Force .\config\certs, .\config\config.json
powershell -NoProfile -ExecutionPolicy Bypass -File local\scripts\desktop-lab.ps1
```

## Problemas comunes

**`ports are not available ... bind`** — otro proceso usa el puerto. En el
laboratorio casi siempre es Zebra: detén `ppme-service` o ejecuta
`desktop-lab.ps1`.

**`Conflict. The container name "/phishingclub" is already in use`** — queda un
contenedor de un intento anterior:

```powershell
docker rm -f phishingclub
```

**`Found orphan containers (paware-*)`** — son del stack GoPhish anterior,
detenidos. Puedes eliminarlos:

```powershell
docker rm paware-frontend paware-backend paware-relay paware-gophish paware-caddy paware-mailpit
```

**El panel no responde** — reinicia Docker Desktop y vuelve a ejecutar
`desktop-lab.ps1`; confirma que `ppme-service` esté detenido.

**La base del host no coincide con el panel** — la base vive en el volumen
`phishingclub-data` y en modo WAL. `data/db.sqlite3` del host está obsoleto y
bloqueado. Usa la API o `docker cp phishingclub:/app/data` (directorio completo,
no solo el archivo).

**La web deja de responder y los contenedores se reinician solos** — solo pasa
en la alternativa WSL, que se apaga por inactividad. Ver esa sección.

## Plantillas locales

Se conserva el clon del login de Jovyweb usado en el último laboratorio:

| Ruta | Contenido |
| --- | --- |
| `local/pages/jovyweb-nueva-contrasena.html` | Landing en formato Phishing Club (`{{.URL}}`, imágenes como `__ASSET_*__`) |
| `local/pages/jovyweb-caiste.html` | Página After: aviso de simulación y guía para detectar phishing |
| `local/pages/assets/login-background.webp` | Fondo original |
| `local/pages/assets/nino-jovy.webp` | Mascota original |
| `local/scripts/import-jovyweb-page.ps1` | Inlinea las imágenes y crea la página vía API |

Ambas páginas están cargadas en la instancia local: **Jovyweb - Nueva
contraseña** (landing) y **Jovyweb - Caíste** (after). Para replicarlas en otra
instancia:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File local\scripts\import-jovyweb-page.ps1 `
  -Username admin -Password "<tu-password>"

powershell -NoProfile -ExecutionPolicy Bypass -File local\scripts\import-jovyweb-page.ps1 `
  -Username admin -Password "<tu-password>" `
  -PageFile "pages/jovyweb-caiste.html" -Name "Jovyweb - Caíste"
```

Flujo esperado en la plantilla de campaña:

```text
Landing page        -> Jovyweb - Nueva contraseña
After landing page  -> Jovyweb - Caíste
```

El POST del formulario lleva `state=after`, así que Phishing Club registra el
evento *submitted* y devuelve la página After. Sin página After, el flujo vuelve
a la landing.

Detalles de comportamiento:

- El formulario hace `POST` a `{{.URL}}`, que es la URL de la página con los
  parámetros de campaña.
- Los errores tipográficos del clon (`contrasena`, `actulizada`,
  `correctamete`) son intencionados: vienen del original usado en el
  laboratorio. No los "corrijas" sin decisión explícita.
- Las imágenes son material de marca de la organización: uso interno, no
  redistribuir.

## Destinatarios

El grupo **Lab 07092026 - jovycandy.com** contiene los 160 destinatarios del CSV
`User_Download_07092026_120823.csv` (export de Google Workspace). Solo se
cargaron nombres y correo; no se creó ninguna campaña ni se envió correo.

Para recargar o importar otro CSV:

```powershell
python local\scripts\import-recipients-csv.py "<ruta.csv>" --group "<nombre del grupo>"
```

El script es idempotente: reutiliza destinatarios existentes por email y el grupo
por nombre, valida el formato de correo y enlaza al grupo. Ignora el resto de
columnas del export (licencias, último acceso).

Estos datos son información personal de empleados: no los exportes fuera de la
instancia, no los incluyas en el repositorio y elimínalos cuando el laboratorio
termine.

## Laboratorio end-to-end (auto-prueba)

Objetivo: recibir el correo, abrir la landing, enviar el formulario y ver la
página "Caíste".

**Estado del laboratorio**

| Recurso | Ruta / valor |
| --- | --- |
| Datos | volumen `phishingclub-data` |
| Configuración | `./config` |
| Compose | `docker-compose.lab.yml` |
| Certificados | `data/certs/own-managed/lab.127.0.0.1.nip.io/` |
| Dominio | `lab.127.0.0.1.nip.io` |
| SMTP | Mailpit, `mailpit:1025` (sin auth) |
| Config SMTP | `Mailpit lab` |
| UI Mailpit | `http://localhost:8025` |

**Pasos en el panel**

1. Emails → New. Cuerpo de ejemplo:
   ```html
   <p>Hola {{.FirstName}},</p>
   <p>Necesitamos que actualices tu contraseña antes de hoy:</p>
   <p><a href="{{.URL}}">Actualizar contraseña</a></p>
   <p>Equipo de soporte</p>
   ```
2. Campaign Templates → New:
   - Email: el anterior
   - Landing page: **Jovyweb - Nueva contraseña**
   - After landing page: **Jovyweb - Caíste**
   - Domain: `lab.127.0.0.1.nip.io`
   - SMTP: **Mailpit lab**
   - Identificadores: `id` y `state`
   - Marcar como usable
3. Campaigns → New: plantilla, grupo **Lab 07092026 - jovycandy.com**,
   `SaveSubmittedData` desactivado, ventana de envío inmediata. Iniciar.
4. Abrir Mailpit, clic en el enlace, escribir datos falsos y confirmar que
   aparece "Jovyweb - Caíste" y que el reporte registra *submitted*.

Si `SaveSubmittedData` está activo, la app guarda lo que se escriba en el
formulario, incluidas contraseñas. Para concienciación déjalo desactivado o
purga los datos al terminar.

Mailpit exige STARTTLS: el compose le monta un certificado en
`config/certs/mailpit`. Sin él, el envío falla con
`TLSMandatory ... target host does not support STARTTLS`.

**Validación realizada (2026-12-01)**

- Campaña creada con un destinatario del grupo; correo entregado en Mailpit.
- Landing servida con `state=after`; el POST del formulario devolvió la página
  After ("Simulación de seguridad - Jovyweb").
- Estadísticas del campaign: `emailsSent 1`, `trackingPixelLoaded 1`,
  `clickedLink 1`, `submittedData 1`.
- Campaña pausada después para no seguir enviando al buzón local.
- `SaveSubmittedData=false`: se registra el evento *submitted* sin guardar los
  valores escritos.

## Alternativa WSL

Sin detener Zebra, el stack corre en Docker dentro de Debian (WSL2), que tiene
su propia pila de red:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File local\scripts\lab-wsl.ps1
powershell -NoProfile -ExecutionPolicy Bypass -File local\scripts\lab-wsl.ps1 -Down
```

Diferencias:

- Contenedores en `/opt/phishingclub` dentro de WSL; no aparecen en Docker
  Desktop porque usan otro engine (`/usr/bin/docker`, contexto `default`).
- Dominio `lab.<ip-wsl>.nip.io`, con IP variable; el script regenera dominio y
  certificado en cada arranque.
- La tarea programada `PhishingClubLabKeepalive` mantiene viva la VM; sin ella
  WSL se apaga por inactividad y los contenedores reinician.

## Limitaciones de este entorno

- Sin `443` (modo `docker-compose.local.yml`), las URLs que genera la aplicación
  no coinciden con los puertos publicados. Sirve para preparar plantillas,
  landings y formación, no para enviar correo real.
- El envío a empleados requiere dominio propio, DNS, TLS válido, configuración
  de URL pública y un remitente SMTP/API autorizado.
- Para el stack de desarrollo completo (SMTP local, MITMProxy, DNS de pruebas) se
  necesita `make` y, en Windows, WSL. Ver [`DEVELOPMENT.md`](../DEVELOPMENT.md).
