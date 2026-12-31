#!/bin/sh
# Draws every page of the built app into a folder. usage: apps/macos/screenshots.sh build/shots
set -eu
cd "$(dirname "$0")/../.."
mkdir -p "$1"
CFFIXED_USER_HOME=$(mktemp -d) build/Saylet.app/Contents/MacOS/Saylet --screenshots "$PWD/$1"
ls "$1"
