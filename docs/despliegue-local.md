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
      - "10.110.110.19:80:8080"
      - "10.110.110.19:443:8443"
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
2. genera el certificado self-signed de `lab.10.110.110.19.nip.io` si falta,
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
| Phishing (laboratorio) | `https://lab.10.110.110.19.nip.io` | Puerto 443 en LAN; 404 en la raíz es normal |
| Phishing HTTP | `http://localhost:8080` | Sin TLS, para pruebas puntuales |
| Phishing HTTPS | `https://localhost:8443` | Certificado del dominio configurado |
| Mailpit | `http://localhost:8025` | Buzón de laboratorio |

Las credenciales iniciales se imprimen **una sola vez** en el arranque:

```powershell
docker logs phishingclub | Select-String -Pattern "Username|Password"
```

Cámbialas en el primer inicio de sesión. No las guardes en documentación ni en
el repositorio.

## Compartir en LAN

El laboratorio se comparte con compañeros en la misma red:

- `10.110.110.19:443` → servidor de phishing. Dominio
  `lab.10.110.110.19.nip.io` (resuelve a la IP privada por DNS público).
- `8000` (admin) y `8025` (Mailpit) siguen solo en `127.0.0.1`.
- Regla de firewall `Phishing Club Lab 443` para perfiles Dominio/Privada:

```powershell
# crear (admin)
New-NetFirewallRule -DisplayName "Phishing Club Lab 443" -Direction Inbound `
  -Protocol TCP -LocalPort 443 -Action Allow -Profile Domain,Private

# quitar al terminar
Remove-NetFirewallRule -DisplayName "Phishing Club Lab 443"
```

El certificado del dominio LAN es self-signed: los compañeros deben aceptar la
excepción. Si `nip.io` está bloqueado por el DNS corporativo o hay aislamiento
de VLAN, no cargará; diagnóstico en su equipo:

```powershell
Resolve-DnsName lab.10.110.110.19.nip.io
Test-NetConnection 10.110.110.19 -Port 443
```

Los enlaces son por destinatario (`?id=<campaignRecipientID>`). Compartir un
único enlace atribuye todos los eventos a esa persona; para métricas reales,
generar un enlace por participante.

Al terminar, cerrar el puerto y volver el compose a `127.0.0.1:443`.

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

El dominio `lab.10.110.110.19.nip.io` resuelve a `127.0.0.1` por DNS público, sin
editar `hosts`. El certificado es self-signed, dura 30 días y vive en
`data/certs/own-managed/lab.10.110.110.19.nip.io/` como `cert.pem` y `cert.key`
(bind mount sobre el volumen).

El navegador mostrará aviso de certificado. Brave puede bloquear directamente el
dominio; para la auto-prueba se puede aceptar la excepción o usar la variante
HTTP. Para una campaña real se necesita un certificado válido.

Regenerarlo:

```powershell
wsl -d Debian -u root -- bash /mnt/c/<ruta-al-repo>/local/scripts/make-cert.sh `
  lab.10.110.110.19.nip.io /mnt/c/<ruta-al-repo>/data/certs/own-managed/lab.10.110.110.19.nip.io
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
| `local/pages/terminal-lock.html` | Consola falsa que "ejecuta" comandos de reconocimiento y exfiltración |
| `local/pages/modal-storm.html` | Bombardeo de modales de Windows sobre un escritorio simulado |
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

### Terminal

`Jovyweb - Terminal` simula una consola de Windows que ejecuta reconocimiento y
"exfiltración": `whoami`, `hostname`, `systeminfo`, `wmic logicaldisk`,
`net use`, `dir`, `tar` y un `curl` a `10.20.30.40`, con barras de progreso y un
cierre "SESIÓN BLOQUEADA".

- Cifras plausibles para una laptop corporativa: 16 GB de RAM, disco de 238 GB
  con 41 GB libres y una transferencia de 742.6 MB en 318 archivos.
- Es solo texto: no ejecuta comandos, no lee archivos y no hace peticiones de
  red. Los nombres de archivo y el host son ficticios.
- La consola arranca sola al cargar; el fullscreen entra en el primer clic o
  tecla (por ejemplo al enfocar el campo de contraseña). Un enlace de correo no
  puede abrir fullscreen por sí solo: el navegador exige interacción dentro de
  la página y un clic sintético no cuenta. Esc, F11 y Alt+F4 siguen funcionando.
- El campo `password` hace `POST` a `{{.URL}}` y registra *submitted*.
- Es la variante más agresiva: simular exfiltración asusta y puede generar
  reportes reales al helpdesk. Úsala con autorización explícita y aviso previo a
  RR. HH.; conviene medir cuántos reportan en vez de cuántos caen.

### Bombardeo de modales (modal storm)

`Jovyweb - Modal storm` simula un escritorio corporativo invadido: **1000 modales**
con aspecto nativo de Windows 11 (tipografía Segoe UI, barra de título, iconos de
sistema, botones Aceptar/Cancelar) en **posiciones aleatorias** por toda la
pantalla.

- Mensajes sobrios y creíbles: Seguridad de Windows, Microsoft Defender, Windows
  Update, UAC, BitLocker, Escritorio remoto, Centro de sincronización y
  directivas de grupo.
- Mezcla de formatos: avisos con Aceptar/Cancelar, diálogos de **carga y
  transferencia** ("Copiando 318 elementos", "Clonando perfil de usuario",
  "Enviando datos a 10.20.30.40", "Extrayendo credenciales"), spinners de
  sincronización y listas de archivos copiados. Los de progreso solo muestran
  Cancelar, como en Windows.
- Sin barra de tareas, sin glitches ni efectos de película; fondo con wallpaper
  corporativo tenue.
- El panel de credenciales aparece al final, unos segundos después del último
  modal, con el mismo estilo nativo.
- Al mover el mouse se oculta el cursor al instante. El fullscreen y el Pointer
  Lock no se pueden activar solo con movimiento: el navegador exige un gesto.
  Al primer clic o tecla se pide fullscreen, acelera el bombardeo y retiene el
  puntero 15 s; después el cursor vuelve solo. Esc sale en cualquier momento.
- Aparición lenta y con jitter: un modal cada 80–160 ms (~2 minutos para 1000).
  Al acelerar pasa a 8 cada 25 ms (~3 s).
- 1000 ventanas es pesado a propósito: en equipos modestos puede notarse lento.
  El total se ajusta en la constante `total` del script.
- Es la variante más alarmante: simula bloqueo y robo de sesión. Requiere
  autorización explícita, aviso a RR. HH. y un After claro.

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
| Certificados | `data/certs/own-managed/lab.10.110.110.19.nip.io/` |
| Dominio | `lab.10.110.110.19.nip.io` |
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
   - Domain: `lab.10.110.110.19.nip.io`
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
- Terminal validada: GET devuelve la consola y el POST devuelve la página After.
- Modal storm validada: GET devuelve el escritorio con modales y el POST devuelve
  la página After.

## Reporte por campaña

`local/scripts/campaign-report.ps1` exporta el detalle por destinatario y un
resumen de la campaña:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File local\scripts\campaign-report.ps1 `
  -CampaignId "<uuid>" -Username admin -Password "<tu-password>"
```

Opcional `-OutFile "<ruta.csv>"`; por defecto escribe
`campaign-report-<id>.csv` en el directorio actual.

**Columnas del CSV**: correo, nombre, apellido, departamento, enviado y fecha,
leído, clic y fecha, IP y user-agent del clic, formulario enviado y fecha,
reportado, formación y el último evento notable.

**Resumen en consola**: total, porcentaje de clic, porcentaje de formulario
enviado y porcentaje de reportados, más la lista de quiénes enviaron el
formulario.

Criterios:

- **Clic** = `page_visited` (incluye before/after). Revisa `ClickUserAgent` e IP
  para descartar escáneres corporativos.
- **Formulario** = `submitted_data`. Es el “cayó” real.
- **Leído** = pixel; poco fiable.
- **Reportado** = evento `reported`, si el buzón de reporte está configurado.

El script se autentica con tu usuario, usa una cookie temporal y no guarda
credenciales. El CSV contiene datos personales: está excluido de git
(`campaign-report-*.csv`) y debe borrarse al terminar el reporte.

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
