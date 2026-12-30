#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
API_BASE_URL="${API_BASE_URL:-https://siabsen.bkkjateng.co.id/api/v1}"
export BYPASS_PERMISSION_LOCATION_ALWAYS=1
flutter build ios --debug --no-codesign "--dart-define=API_BASE_URL=$API_BASE_URL"
