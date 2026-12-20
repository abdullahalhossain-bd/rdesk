# RDesk

RDesk is an Android-first remote-support client. This repository contains the
Flutter/Android app only. The Cloudflare signaling Worker is maintained in a
separate project and must not be copied into this repository.

## Build and release (Windows PowerShell)

Run local checks:

```powershell
& "D:\flutter\bin\flutter.bat" pub get --enforce-lockfile
& "D:\flutter\bin\dart.bat" format --output=none --set-exit-if-changed lib test
& "D:\flutter\bin\flutter.bat" analyze --no-fatal-infos
& "D:\flutter\bin\flutter.bat" test
& "D:\flutter\bin\flutter.bat" build apk --debug
```

Production release builds must use a private upload keystore. Never use the
Android debug key and never commit the keystore or its passwords. Create a
keystore once and back it up securely:

```powershell
keytool -genkeypair -v -keystore "$env:USERPROFILE\rdesk-upload.jks" -keyalg RSA -keysize 2048 -validity 10000 -alias rdesk-upload
```

Set these environment variables in the release shell or CI secret store:

- `RDESK_UPLOAD_STORE_FILE` — absolute path to the keystore file
- `RDESK_UPLOAD_STORE_PASSWORD`
- `RDESK_UPLOAD_KEY_ALIAS`
- `RDESK_UPLOAD_KEY_PASSWORD`

Then build:

```powershell
& "D:\flutter\bin\flutter.bat" build apk --release
```

The release task fails if the signing configuration or keystore is missing.
APK: `build\app\outputs\flutter-apk\app-release.apk`.

Do not run `flutter create` over this project or copy the obsolete
`native/android` reference tree over `android/`. The active Kotlin host
implementation is maintained in `android/`.

## Architecture

- Ed25519 device identity and signed signaling authentication.
- Pairing with a six-digit Short Authentication String (SAS).
- Host-approved, per-session capabilities.
- WebRTC screen sharing, optional camera stream, two-way opt-in microphone audio, and Android Accessibility based remote input. Camera capture declares and uses an Android camera foreground-service type.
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
- Android runtime permissions for camera, microphone and location are requested only after the owner accepts a one-time session. Trusted unattended sessions do not re-prompt; revoked permissions stop the session.
- Screen capture still requires Android's system consent for each new MediaProjection session. Android does not provide a permanent lifetime screen-capture grant.
- For that reason, RDesk refuses unattended grants containing screen or control capabilities. Those sessions must be explicitly accepted and pass Android's capture-consent flow each time.
- Camera foreground capture must be initiated while Android allows camera foreground-service startup (normally while RDesk is visible). Recent Android versions restrict starting camera services from the background, so unattended camera startup while the app is backgrounded is not guaranteed.
- File transfer is limited to 25 MiB per file while the implementation uses bounded in-memory buffering; large-file streaming is a separate future improvement.

## Verification

Source review is not a substitute for a release build or real-device tests.
Validate the commands above, then test camera, accessibility control, file
transfer, and cross-network TURN connectivity on supported Android devices.
