# Documentación del fork interno

Este repositorio es un fork interno de [Phishing Club](https://github.com/phishingclub/phishingclub)
fijado al tag **v1.45.0** (`6d6cc1d`), publicado el 2026-11-29. Sustituye al
stack propio basado en GoPhish que vivía antes en este repositorio.

Uso previsto: simulaciones de phishing y formación en concienciación **solo para
empleados de la organización**, con autorización escrita y coordinación con
RR. HH. y legal.

## Documentación propia

| Documento | Contenido |
| --- | --- |
| [`despliegue-local.md`](despliegue-local.md) | Arranque en Docker Desktop, puertos, credenciales iniciales, datos persistentes y problemas comunes |
| [`operacion.md`](operacion.md) | Backups, restauración del stack anterior, actualización desde upstream y controles de seguridad |

Contenido local adicional, fuera del árbol upstream:

- `local/pages/` — plantillas propias (clon del login de Jovyweb)
- `local/scripts/` — scripts de importación vía API

Ver [`despliegue-local.md`](despliegue-local.md#plantillas-locales).

## Documentación upstream (sin modificar)

Los siguientes documentos pertenecen al proyecto original y se mantienen tal
cual para facilitar futuras actualizaciones:

- [`README.md`](../README.md) — descripción general y características
- [`DEVELOPMENT.md`](../DEVELOPMENT.md) — entorno de desarrollo con `make`
- [`CONTRIBUTING.md`](../CONTRIBUTING.md) — proceso de contribución upstream
- [`SECURITY.md`](../SECURITY.md) — política de reporte de vulnerabilidades
- [`RELEASE.md`](../RELEASE.md) — proceso de release
- [`NOTICE`](../NOTICE), [`COPYRIGHT`](../COPYRIGHT), [`LICENSE`](../LICENSE) y
  [`THIRD_PARTY_LICENSES.md`](../THIRD_PARTY_LICENSES.md) — licencias y atribución

Los `README.md` dentro de `backend/`, `frontend/`, `docker/` y
`api-test-server/` también son upstream. `backend/vendor/` contiene
dependencias de terceros: no editar.

## Convenciones

- La documentación propia se escribe en español; el código y los identificadores
  se mantienen en inglés.
- No se commitean secretos, bases de datos, certificados ni `config/config.json`.
  El estado local se excluye vía `.git/info/exclude`.
- Cualquier cambio local debe ser compatible con la licencia **AGPL-3.0**.
