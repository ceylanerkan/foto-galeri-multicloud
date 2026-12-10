#!/usr/bin/env bash
# Thumbnail Lambda paketini uretir: lambda/dist/lambda.zip
# - Sadece calisma zamani bagimliliklari (sharp'in Linux x64 surumu, AWS SDK)
# - Deterministik: ayni kod -> ayni zip -> ayni hash; Terraform gereksiz yere Lambda'yi guncellemez
# GitHub Actions'ta (ubuntu) calisir.
set -euo pipefail

cd "$(dirname "$0")/../lambda"
rm -rf dist node_modules
npm ci --omit=dev --no-audit --no-fund
mkdir -p dist

find src node_modules package.json -exec touch -h -t 202001010000.00 {} +
find src node_modules package.json -type f -print | LC_ALL=C sort | zip -qX dist/lambda.zip -@

echo "lambda/dist/lambda.zip hazir ($(du -h dist/lambda.zip | cut -f1))"
