#!/usr/bin/env bash
set -e

echo "Bootstrapping local prototype"

if command -v npm >/dev/null 2>&1; then
  echo "Installing root dependencies..."
  npm install
  (cd mediasoup && npm install || true)
fi

if command -v flutter >/dev/null 2>&1; then
  (cd flutter_client && flutter pub get || true)
fi

echo "Bootstrap complete"
