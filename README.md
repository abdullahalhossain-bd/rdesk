# rdesk_app (Flutter, Android first)

Original remote-desktop client for the `rdesk-signaling` server.

## Build
    ./setup.sh        # flutter create + copy native files + pub get + flutter test + build apk --debug
Then open the app -> Settings -> enter `wss://<your signaling server>`.
Needs a TURN server (coturn) for networks without direct connectivity; the server hands out credentials.

## What is implemented (source written, NOT yet compiled or run)
- Device identity (Ed25519, stored in secure storage), 9-digit ID, signaling client, auto-reconnect
- Pairing with 6-digit SAS check, paired-device pinning
- Host approval screen (accept/reject, can narrow permissions), per-session capabilities
- WebRTC screen share (host) + viewer with letterbox-aware touch mapping, quality indicator (RTT)
- Remote input via Android AccessibilityService: tap, long-press, swipe, back/home/recents, text append
  (native side ignores everything unless an approved 'control' session is active)
- File transfer over a data channel (chunked, backpressure, SHA-256 verified, 200 MB cap)
- Signed-SDP verification before setRemoteDescription (peer authentication independent of the server)
- Screens: Home, Connect (on Home), Incoming (overlay), Viewer, Files, Recent, Security, Settings

## Known gaps / risks
- Nothing here has been compiled. Expect fixes: plugin API drift (flutter_webrtc, cryptography), version pins.
- Android 14+: flutter_webrtc must run a mediaProjection foreground service while capturing. If getDisplayMedia
  fails on a real phone, a small custom foreground service is needed (not written).
- Android limits (cannot be bypassed): consent each session, no unattended access, secure windows are black,
  arbitrary key injection impossible (text only into focused fields), background clipboard sync blocked.
- Clipboard sync: not implemented.  Windows host/viewer: not implemented.  Android viewer->Windows: needs the Windows host.
- Hardware encoder / codec preference and adaptive resolution are left to WebRTC defaults; no measurements yet.
- UI has no custom branding/icons yet.
