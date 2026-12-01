#!/usr/bin/env bash
# Pruebas en Linux de la lógica pura de Shared/ (vinculación, Wire, recepción de archivos).
# No forman parte de los targets de Xcode. Uso: Tests/linux/run.sh
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/../.." && pwd)"
IMAGE="${SWIFT_IMAGE:-mirror.gcr.io/library/swift:6.0-noble}"

python3 "$HERE/prep.py"

SOURCES=(
  Shared/AppInfo.swift
  Shared/Pairing.swift
  Shared/FileTransfer.swift
  Tests/linux/build/ProtocolStripped.swift
  Tests/linux/main.swift
)

docker run --rm -v "$ROOT":/src -w /src "$IMAGE" bash -c "
  set -e
  swiftc -swift-version 5 -o /tmp/remoto-linux-tests ${SOURCES[*]}
  /tmp/remoto-linux-tests
"
