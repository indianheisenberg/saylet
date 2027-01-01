#!/bin/bash
# Makes the key that signs Saylet's Android releases, once, on the owner's computer, and stores it as secrets of the
# repository. Android installs an update only when it is signed with the same key as the version before.
# It is kept in ~/.saylet-keys. BACK THAT FOLDER UP: without the key, people have to uninstall Saylet to update it.
set -euo pipefail
umask 077
dir=$HOME/.saylet-keys; repo=indianheisenberg/saylet
mkdir -p "$dir"; cd "$dir"
if [ -e android.p12 ]; then echo "$dir/android.p12 exists already; no new key was made" >&2
else
  openssl rand -hex 16 | tr -d '\n' > android.password
  openssl req -x509 -newkey rsa:4096 -nodes -days 20000 -subj "/CN=Saylet" -keyout android.pem -out android.crt 2>/dev/null
  openssl pkcs12 -export -inkey android.pem -in android.crt -name saylet -passout file:android.password -out android.part
  rm android.pem android.crt; mv android.part android.p12
fi
gh auth status >/dev/null 2>&1 || { echo "Sign in with 'gh auth login' and run this again to store the secrets." >&2; exit 1; }
base64 < android.p12 | gh secret set ANDROID_KEY -R "$repo"
gh secret set ANDROID_KEY_PASSWORD -R "$repo" < android.password
echo "Stored as secrets of $repo"
