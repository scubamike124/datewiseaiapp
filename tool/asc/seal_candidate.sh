#!/usr/bin/env bash
# Only authenticated ciphertext leaves this build machine. Use OpenSSL 3
# since macOS also provides LibreSSL under the name openssl.
set -euo pipefail
umask 077
test "$#" = 2
openssl_bin=openssl
if [[ "$(uname)" = Darwin ]]; then
  openssl_bin="$(brew --prefix openssl@3)/bin/openssl"
fi
cert=tool/asc/rc-recipient.crt
"$openssl_bin" x509 -in "$cert" -checkend 3600 -noout
"$openssl_bin" cms -encrypt -binary -aes-256-gcm -outform DER \
  -in "$1" -out "$2" -recip "$cert" \
  -keyopt rsa_padding_mode:oaep -keyopt rsa_oaep_md:sha256
test -s "$2"
