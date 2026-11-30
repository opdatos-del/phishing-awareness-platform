# Operación: backups, actualización y seguridad

## Contexto del reemplazo

El 2026-11-30 este repositorio pasó de un stack propio (Spring Boot + React +
GoPhish) a un fork interno de **Phishing Club v1.45.0**
(`6d6cc1d2670bf1bb6ef600e8c32a0383ad0023ca`). Se eliminaron `backend/`,
`frontend/`, `infrastructure/`, `scripts/`, `docs/` y los compose del stack
anterior; el árbol actual es idéntico al tag upstream.

Lo que se conserva del stack anterior: 5 plantillas de correo y landing,
página de formación con quiz y evento de finalización, scheduler de campañas y
cliente GoPhish. Todo sigue disponible en el commit `5ffc640`.

## Respaldo del stack anterior

| Recurso | Ruta |
| --- | --- |
| Rama local | `backup/gophish-2026-11-30` (`5ffc640`) |
| Bundle completo | `..\_backup_gophish_2026-11-30\repo.bundle` |
| Variables de entorno | No existían `.env` en el reemplazo; recrear desde `.env.example` del commit |

Verificar y restaurar:

```powershell
git bundle verify ..\_backup_gophish_2026-11-30\repo.bundle
git clone ..\_backup_gophish_2026-11-30\repo.bundle ..\gophish-restaurado
```

También se puede inspeccionar sin salir del repo actual:

```powershell
git log --oneline backup/gophish-2026-11-30 -5
git show backup/gophish-2026-11-30:docs/campaigns.md
```

El bundle es la copia de seguridad de referencia: no borrarlo hasta que el nuevo
stack esté en producción y validado.

## Actualización desde upstream

El tag fijado actual es `v1.45.0`. Para subir de versión:

```powershell
git remote add upstream https://github.com/phishingclub/phishingclub.git
git fetch upstream --tags
git switch -c chore/upstream-v1.46.0
git read-tree -u --reset upstream/v1.46.0   # árbol exacto del tag, sin merge
git checkout backup/main -- docs README.md DEVELOPMENT.md SECURITY.md CONTRIBUTING.md
git status
```

Notas:

- `read-tree --reset` descarta cambios locales del árbol de código; por eso la
  documentación propia se restaura en el paso siguiente desde el commit anterior
  de `main`.
- Revisa el `README.md` restaurado: el bloque de fork interno debe seguir siendo
  la primera sección.
- No mezcles ramas upstream con merge: el historial no está relacionado y genera
  conflictos masivos.
- Antes de actualizar, revisa `RELEASE.md`, `docs/updates/` y el changelog de la
  release.
- Fija la versión de imagen en producción (`ghcr.io/phishingclub/phishingclub:v1.46.0`),
  no `latest`.

## Controles de seguridad

Phishing Club es una herramienta ofensiva completa: además de simulación incluye
proxy inverso, captura de sesiones y tokens OAuth. Trátala como infraestructura
sensible.

1. **Autorización**: toda campaña requiere aprobación escrita, alcance definido
   (departamentos, fechas, volumen), y coordinación con RR. HH. y legal. Sin eso
   el riesgo es laboral y legal, no solo técnico.
2. **Panel administrativo**: nunca expuesto a Internet sin control. VPN,
   allowlist de IP o proxy con autenticación. Cambia la contraseña inicial y no
   la reutilices.
3. **Separación de dominios**: usa dominios de simulación dedicados, nunca un
   subdominio de producción ni credenciales corporativas reales.
4. **Datos de destinatarios**: son datos personales. Limita los CSV al mínimo,
   restringe el acceso a la base SQLite y define retención y borrado.
5. **Credenciales capturadas**: si se simula captura de contraseñas o sesiones,
   no almacenar valores reales, purgar tras la campaña y documentarlo.
6. **Correo**: configura SPF/DKIM/DMARC del dominio de simulación y monitoriza
   reputación. No envíes desde la infraestructura corporativa principal.
7. **Actualizaciones**: revisa avisos de seguridad upstream y actualiza la imagen
   con versión fijada.
8. **Registro**: conserva evidencia de autorización, alcance y resultados por
   campaña; el reporte trimestral debe poder auditarse.

## Licencia

El proyecto es **AGPL-3.0**. Se conservan `LICENSE`, `NOTICE`, `COPYRIGHT` y
`THIRD_PARTY_LICENSES.md`. El uso interno no obliga a publicar modificaciones,
pero sí a mantener los avisos; si el servicio se ofrece a terceros, revisa las
obligaciones de la AGPL antes de desplegar.

## Limitaciones conocidas del entorno local

- Puertos `8080`/`8443` en lugar de `80`/`443`: afecta a las URLs generadas.
- Certificados autofirmados: los navegadores muestran advertencia y algunos
  clientes rechazan el handshake TLS.
- SQLite local: válido para pruebas; para uso multiusuario planifica backup y
  concurrencia.
