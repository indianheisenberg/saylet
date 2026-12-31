#!/bin/bash
# Writes <file>.sig for each file: base64 Ed25519, made with $UPDATE_KEY (base64 of the 32 byte key). Needs OpenSSL 3.
set -euo pipefail
umask 077; tmp=$(mktemp -d); trap 'rm -r "$tmp"' EXIT
{ printf '\x30\x2e\x02\x01\x00\x30\x05\x06\x03\x2b\x65\x70\x04\x22\x04\x20'; printf %s "$UPDATE_KEY" | base64 -d; } > "$tmp/key.der"
for f in "$@"; do openssl pkeyutl -sign -rawin -inkey "$tmp/key.der" -keyform DER -in "$f" | base64 -w0 > "$f.sig"; done
