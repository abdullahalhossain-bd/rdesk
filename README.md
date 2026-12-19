# RDesk

RDesk is an Android-first remote-support client. This repository contains the
Flutter/Android app only. The Cloudflare signaling Worker is maintained in a
separate project and must not be copied into this repository.

## Build (Windows PowerShell)

```powershell
& "D:\flutter\bin\flutter.bat" pub get
& "D:\flutter\bin\dart.bat" format --output=none --set-exit-if-changed lib test
& "D:\flutter\bin\flutter.bat" analyze --no-fatal-infos
& "D:\flutter\bin\flutter.bat" test
& "D:\flutter\bin\flutter.bat" build apk --release
```

APK: `build\app\outputs\flutter-apk\app-release.apk`.

Do not run `flutter create` over this project or copy the obsolete
`native/android` reference tree over `android/`. The active Kotlin host
implementation is maintained in `android/`.

## Architecture

- Ed25519 device identity and signed signaling authentication.
- Pairing with a six-digit Short Authentication String (SAS).
- Host-approved, per-session capabilities.
- WebRTC screen sharing, optional camera stream, two-way opt-in microphone audio, and Android Accessibility based remote input.
- Host-approved live GPS sharing over the encrypted WebRTC data channel, with a persistent Android sharing notification.
- SHA-256 verified file transfer over an encrypted WebRTC data channel.
- Hash-chained security audit events.

The Cloudflare Worker relays signaling only, not audio/video. A TURN service
is required for reliable connectivity across restrictive NATs and networks.
Without TURN, direct ICE connectivity may work on some networks but is not
guaranteed.

## Platform limitations

- Android shows system consent and privacy indicators for protected capture, microphone use and location access.
- Live location is Android-only; the owner starts and stops it explicitly. Map tiles are fetched from OpenStreetMap and require internet access and attribution.
- Voice uses the existing WebRTC peer connection and does not require a paid voice API. TURN is still needed for reliable media connectivity across restrictive NATs.
- Remote control requires the user to enable RDesk Accessibility.
- Clipboard synchronization and Windows host/viewer support are not implemented.
- Camera-only/background operation needs validation against Android camera
  foreground-service requirements on supported OS versions.

## Verification

Source review is not a substitute for a release build or real-device tests.
Validate the commands above, then test camera, accessibility control, file
transfer, and cross-network TURN connectivity on supported Android devices.
