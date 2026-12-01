#!/usr/bin/env bash
# Genera un certificado self-signed para un dominio y directorio indicados.
# Uso: make-cert.sh <dominio> <directorio-destino>
set -euo pipefail

DOMAIN="${1:?falta el dominio}"
CERT_DIR="${2:?falta el directorio destino}"

mkdir -p "${CERT_DIR}"
openssl req -x509 -newkey rsa:2048 -nodes \
  -keyout "${CERT_DIR}/cert.key" \
  -out "${CERT_DIR}/cert.pem" \
  -days 30 \
  -subj "/CN=${DOMAIN}" \
  -addext "subjectAltName=DNS:${DOMAIN}" >/dev/null 2>&1
chmod 644 "${CERT_DIR}/cert.pem" "${CERT_DIR}/cert.key"
echo "cert: ${CERT_DIR}"
