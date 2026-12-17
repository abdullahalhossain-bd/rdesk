#!/usr/bin/env bash
# Run from the project root on a machine with Flutter + Android SDK (flutter doctor must be green).
set -euo pipefail
flutter create --org com.rdesk --project-name rdesk_app --platforms=android .
cp -r native/android/. android/
# dispatchGesture needs API 24+
sed -i 's/minSdk = flutter.minSdkVersion/minSdk = 24/; s/minSdkVersion flutter.minSdkVersion/minSdkVersion 24/' android/app/build.gradle* || true
flutter pub get
flutter test
flutter build apk --debug
echo "APK: build/app/outputs/flutter-apk/app-debug.apk"
