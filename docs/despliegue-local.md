# Despliegue local

Guía para levantar Phishing Club en una estación de trabajo con Docker Desktop
(Windows). Para el entorno de desarrollo con `make` y recarga en caliente, ver el
[`DEVELOPMENT.md`](../DEVELOPMENT.md) upstream.

## Requisitos

- Docker Desktop con engine Linux en ejecución.
- Puertos libres: `8000` (administración), `8080` (phishing HTTP) y `8443`
  (phishing HTTPS).
- 2 GB de RAM libres como mínimo si se usa la imagen oficial.

## Puertos y conflicto con servicios del host

En este equipo los puertos `80` y `443` ya están ocupados por `ppme-service`
(proceso Java del host). Por eso el stack local se publica en `8080`/`8443`.

Comprobar el ocupante:

```powershell
netstat -ano | Select-String "LISTENING" | Select-String ":80\s|:443\s"
Get-Process -Id <PID> | Select-Object Id,ProcessName
```

No detengas ese servicio sin confirmar qué es.

## Archivo de compose local

`docker-compose.local.yml` es local y no se versiona (está en
`.git/info/exclude`). Contenido:

```yaml
services:
  phishingclub:
    image: ghcr.io/phishingclub/phishingclub:latest
    container_name: phishingclub
    restart: unless-stopped
    init: true
    volumes:
      - ./config:/app/config
      - ./data:/app/data
    ports:
      - "8080:8080"
      - "8443:8443"
      - "8000:8000"
    networks:
      - phishingclub

networks:
  phishingclub:
    driver: bridge
```

Se usa un compose independiente en lugar de un override porque Compose
**concatena** `ports` en lugar de reemplazarlos.

## Arranque

```powershell
docker compose -p phishingclub -f docker-compose.local.yml up -d
docker logs phishingclub
```

El proyecto se llama `phishingclub` para no mezclarse con los contenedores
`paware-*` del stack anterior.

## Acceso

| Servicio | URL | Notas |
| --- | --- | --- |
| Panel de administración | `https://localhost:8000` | Certificado autofirmado; aceptar la excepción |
| Servidor de phishing HTTP | `http://localhost:8080` | La app sirve TLS con el certificado del dominio configurado |
| Servidor de phishing HTTPS | `https://localhost:8443` | Igual que el anterior |

Las credenciales iniciales se imprimen **una sola vez** en el arranque:

```powershell
docker logs phishingclub | Select-String -Pattern "Username|Password"
```

Cámbialas en el primer inicio de sesión. No las guardes en documentación ni en
el repositorio.

## Datos persistentes

| Ruta | Contenido |
| --- | --- |
| `data/db.sqlite3` | Base de datos SQLite (usuarios, campañas, eventos) |
| `config/config.json` | Configuración de la instancia |
| `config/certs/admin/` | Certificados del panel; incluye `private.pem` |

Estas rutas y `docker-compose.local.yml` están excluidas mediante
`.git/info/exclude`:

```text
/config/config.json
/config/certs/
/data/
/docker-compose.local.yml
```

## Operación básica

```powershell
docker compose -p phishingclub -f docker-compose.local.yml ps
docker compose -p phishingclub -f docker-compose.local.yml logs -f
docker compose -p phishingclub -f docker-compose.local.yml restart
docker compose -p phishingclub -f docker-compose.local.yml down
```

Reinicio desde cero (borra datos locales):

```powershell
docker compose -p phishingclub -f docker-compose.local.yml down
Remove-Item -Recurse -Force data, .\config\certs, .\config\config.json
docker compose -p phishingclub -f docker-compose.local.yml up -d
```

## Problemas comunes

**`ports are not available ... bind`** — otro proceso usa el puerto. Revisa el
ocupante y remapea solo el puerto en conflicto; no borres el mapeo del panel.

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

**El panel no responde y Docker Desktop se cayó** — el engine es inestable en
esta máquina. Reinicia Docker Desktop y vuelve a ejecutar `up -d`; el
contenedor tiene `restart: unless-stopped`.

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
  parámetros de campaña. Phishing Club registra el evento *submitted* en ese
  POST.
- La navegación posterior la define el flujo de la campaña: configura una página
  **After** (formación) para el salto final. Sin página After, la app vuelve a
  servir la landing.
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

El laboratorio corre en **Docker dentro de Debian (WSL2)**, porque el puerto 443
del host Windows lo ocupa Zebra Printer Profile Manager y Docker Desktop no
puede publicarlo. WSL2 tiene su propia pila de red, así que ahí el 443 está
libre.

**Arranque**

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File local\scripts\lab-wsl.ps1
```

El script:
1. arranca el daemon de Docker en Debian,
2. obtiene la IP de WSL y genera un certificado self-signed para
   `lab.<ip-wsl>.nip.io` en `data/certs/own-managed/`,
3. actualiza el dominio en la base SQLite de WSL,
4. levanta `phishingclub` y `mailpit` con los puertos 80/443/8000 y 1025/8025.

Salida esperada:

```text
Admin:   https://<ip-wsl>:8000
Phish:   https://lab.<ip-wsl>.nip.io
Mailpit: http://<ip-wsl>:8025
```

**Apagado**

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File local\scripts\lab-wsl.ps1 -Down
```

**Estado del laboratorio**

| Recurso | Ruta / valor |
| --- | --- |
| Datos y configuración | `/opt/phishingclub/{data,config}` dentro de WSL |
| Compose | `/opt/phishingclub/docker-compose.wsl.yml` |
| Certificados | `data/certs/own-managed/lab.<ip>.nip.io/` |
| Dominio | `lab.<ip>.nip.io` con certificado self-signed |
| SMTP | Mailpit, `mailpit:1025` (sin auth) |
| Config SMTP | `Mailpit lab` |
| UI Mailpit | `http://<ip-wsl>:8025` |

La IP de WSL cambia al reiniciar WSL/Windows: vuelve a ejecutar el script y el
dominio y el certificado se regeneran solos. La copia de `data/` en Windows
queda como respaldo previo; el laboratorio vive en `/opt/phishingclub`.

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
   - Domain: `lab.<ip-wsl>.nip.io`
   - SMTP: **Mailpit lab**
   - Identificadores: `id` y `state`
   - Marcar como usable
3. Campaigns → New: plantilla, grupo **Lab 07092026 - jovycandy.com**,
   `SaveSubmittedData` desactivado, ventana de envío inmediata. Iniciar.
4. Abrir Mailpit, clic en el enlace, escribir datos falsos y confirmar que
   aparece "Jovyweb - Caíste" y que el reporte registra *submitted*.

**Alternativa:** detener `ppme-service` y publicar 443 con
`docker-compose.lab.yml` en Docker Desktop. Requiere PowerShell como
administrador y corta el servicio de perfiles de impresora mientras dure la
prueba.

## Limitaciones de este entorno

- Los puertos `8080`/`8443` alteran las URLs que genera la aplicación. Sirve para
  preparar plantillas, landings y formación, no para enviar correo real.
- El envío a empleados requiere dominio propio, DNS, TLS válido, configuración
  de URL pública y un remitente SMTP/API autorizado.
- Para el stack de desarrollo completo (SMTP local, MITMProxy, DNS de pruebas) se
  necesita `make` y, en Windows, WSL. Ver [`DEVELOPMENT.md`](../DEVELOPMENT.md).
