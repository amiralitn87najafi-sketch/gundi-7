#!/usr/bin/env bash
set -euo pipefail
cp lib/core/networking/nearby_transport_stub.dart lib/core/networking/nearby_transport.dart
sed -i.bak -E '/^  (nearby_connections|permission_handler):/d' pubspec.yaml
rm pubspec.yaml.bak
