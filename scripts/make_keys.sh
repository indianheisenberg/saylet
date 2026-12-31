#!/bin/bash
# Makes the project's two release keys, once, on the owner's Mac, and stores them as secrets of the repository.
#   update key: every app installs only updates signed with it
#   Mac certificate: self-signed; it lets macOS see that a new version is the same app, so permissions stay
# They are kept in ~/.saylet-keys. BACK THAT FOLDER UP: without the update key, installed apps can't be updated.
set -euo pipefail
umask 077
dir=$HOME/.saylet-keys; repo=indianheisenberg/saylet
if [ -e "$dir" ]; then echo "$dir exists already; nothing was made" >&2
else
  mkdir "$dir"; cd "$dir"
  cat > /tmp/saylet-key.$$.swift <<'S'
import CryptoKit
import Foundation
let k = Curve25519.Signing.PrivateKey()
let d = URL(fileURLWithPath: CommandLine.arguments[1])
try k.rawRepresentation.base64EncodedString().write(to: d.appendingPathComponent("update.key"), atomically: true, encoding: .utf8)
try k.publicKey.rawRepresentation.base64EncodedString().write(to: d.appendingPathComponent("update.pub"), atomically: true, encoding: .utf8)
S
  swift /tmp/saylet-key.$$.swift "$dir"; rm /tmp/saylet-key.$$.swift
  printf '[req]\ndistinguished_name=n\nx509_extensions=e\nprompt=no\n[n]\nCN=Saylet\n[e]\nbasicConstraints=critical,CA:false\nkeyUsage=critical,digitalSignature\nextendedKeyUsage=critical,codeSigning\n' > cert.cnf
  /usr/bin/openssl req -x509 -newkey rsa:2048 -nodes -days 7300 -config cert.cnf -keyout mac.pem -out mac.crt 2>/dev/null
  /usr/bin/openssl rand -hex 16 | tr -d '\n' > mac.password
  /usr/bin/openssl pkcs12 -export -inkey mac.pem -in mac.crt -name Saylet -passout file:mac.password -out mac.p12
  rm mac.pem cert.cnf; chmod 600 ./*
fi
cd "$dir"
echo "Public update key: $(cat update.pub)"
if command -v gh >/dev/null && gh auth status >/dev/null 2>&1; then
  gh secret set UPDATE_KEY -R "$repo" < update.key
  base64 -i mac.p12 | gh secret set MAC_CERT -R "$repo"
  gh secret set MAC_CERT_PASSWORD -R "$repo" < mac.password
  echo "Stored as secrets of $repo"
else
  echo "GitHub's gh tool isn't signed in, so the secrets weren't stored. Sign in with 'gh auth login' and run this again."
fi
