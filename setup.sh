#!/usr/bin/env bash
# Safe setup/build: never regenerate or overwrite the checked-in Android host.
set -euo pipefail
command -v flutter >/dev/null 2>&1 || { echo "Flutter SDK is not on PATH." >&2; exit 1; }
flutter doctor -v
flutter pub get
dart format --output=none --set-exit-if-changed lib test
flutter analyze --no-fatal-infos
flutter test
flutter build apk --release
echo "APK: build/app/outputs/flutter-apk/app-release.apk"
