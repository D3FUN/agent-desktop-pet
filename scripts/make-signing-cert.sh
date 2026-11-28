#!/bin/bash
# Создаёт в связке ключей «Вход» локальный сертификат подписи кода «ClaudePet Local».
# Зачем: macOS привязывает доступ Accessibility к подписи приложения. С ad-hoc подписью
# он слетает после каждой пересборки, а с постоянным сертификатом выдаётся один раз.
#
# Сертификат самоподписанный и действует только на этом Mac. Системное доверие ему
# не выдаётся (пароль администратора не нужен), в «Связке ключей» его можно удалить.
set -euo pipefail
NAME="ClaudePet Local"

if security find-identity -p codesigning 2>/dev/null | grep -q "${NAME}"; then
  echo "Сертификат «${NAME}» уже есть — ничего не делаю."
  exit 0
fi

TMP="$(mktemp -d)"
trap 'rm -rf "${TMP}"' EXIT
# Системный LibreSSL: его формат .p12 понимает `security import`.
OPENSSL=/usr/bin/openssl

cat > "${TMP}/cert.cfg" <<CFG
[req]
distinguished_name = dn
x509_extensions = ext
prompt = no
[dn]
CN = ${NAME}
[ext]
basicConstraints = critical, CA:false
keyUsage = critical, digitalSignature
extendedKeyUsage = critical, codeSigning
CFG

"${OPENSSL}" req -x509 -newkey rsa:2048 -nodes -days 3650 \
  -keyout "${TMP}/key.pem" -out "${TMP}/cert.pem" -config "${TMP}/cert.cfg" 2>/dev/null
PASS="$(uuidgen)"
"${OPENSSL}" pkcs12 -export -inkey "${TMP}/key.pem" -in "${TMP}/cert.pem" -name "${NAME}" \
  -out "${TMP}/identity.p12" -passout "pass:${PASS}"
# -T: разрешить codesign пользоваться ключом без лишних вопросов.
security import "${TMP}/identity.p12" -k "$HOME/Library/Keychains/login.keychain-db" \
  -P "${PASS}" -T /usr/bin/codesign >/dev/null

echo "Готово: сертификат «${NAME}» добавлен в связку ключей «Вход»."
echo "Теперь соберите и установите пета: ./run.sh install"
