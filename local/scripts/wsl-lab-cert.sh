#!/usr/bin/env bash
# Genera un certificado self-signed para el dominio del laboratorio en WSL y
# actualiza el dominio en la base de datos local. Se ejecuta dentro de Debian.
set -euo pipefail

IP="$(ip -4 -o addr show eth0 | awk '{print $4}' | cut -d/ -f1)"
DOMAIN="lab.${IP}.nip.io"
CERT_DIR="/opt/phishingclub/data/certs/own-managed/${DOMAIN}"

mkdir -p "${CERT_DIR}"
openssl req -x509 -newkey rsa:2048 -nodes \
  -keyout "${CERT_DIR}/cert.key" \
  -out "${CERT_DIR}/cert.pem" \
  -days 30 \
  -subj "/CN=${DOMAIN}" \
  -addext "subjectAltName=DNS:${DOMAIN}" >/dev/null 2>&1
chmod 644 "${CERT_DIR}/cert.pem" "${CERT_DIR}/cert.key"

DOMAIN="${DOMAIN}" python3 - <<'PY'
import os
import sqlite3

domain = os.environ["DOMAIN"]
db = sqlite3.connect("/opt/phishingclub/data/db.sqlite3")
db.execute("update domains set name = ?", (domain,))
db.commit()
print("domain:", db.execute("select name from domains").fetchall())
PY

echo "DOMAIN=${DOMAIN}"
