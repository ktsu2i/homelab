#!/usr/bin/env bash
# Fail if a file holds a Kubernetes Secret, or is named *.sops.yaml, without SOPS encryption
set -euo pipefail

status=0
for file in "$@"; do
  [[ "$(basename "$file")" == .sops.yaml ]] && continue
  if [[ "$file" == *.sops.yaml || "$file" == *.sops.yml ]] ||
    grep -qE "^kind:[[:space:]]*[\"']?Secret[\"']?[[:space:]]*(#.*)?$" "$file"; then
    if ! grep -q '^sops:' "$file" || ! grep -q 'ENC\[AES256_GCM,' "$file"; then
      echo "$file: Secret is not encrypted with SOPS" >&2
      status=1
    fi
  fi
done
exit "$status"
