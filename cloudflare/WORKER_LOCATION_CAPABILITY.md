# Cloudflare signaling Worker update

Apply these two changes to the existing `src/index.js` in the separate
`rdesk-signaling-cloudflare` project. The Worker source is not part of this
Flutter repository, so this note keeps the required server change explicit.

1. In `validCaps()`, add `"location"` to the allowed set:

```js
const allowed = new Set([
  "view",
  "control",
  "files",
  "clipboard",
  "camera",
  "location",
]);
```

2. In `isValidSessionCaps()`, allow a location-only session:

```js
return (
  caps.length > 0 &&
  caps.length === value.length &&
  (caps.includes("view") ||
    caps.includes("camera") ||
    caps.includes("location")) &&
  (!caps.includes("control") || caps.includes("view"))
);
```

Do not change the Worker media relay or existing `view` / `control` rules.
After editing, deploy from the Cloudflare Worker project directory with
`npx wrangler deploy`, then verify `/health`.


## Two-way voice capability

For the optional WebRTC voice feature, also add `"audio"` to the Worker's `validCaps()` allowlist and permit `caps.includes("audio")` in the source-capability condition inside `isValidSessionCaps()`. This is required for audio-only sessions as well as combined screen/voice sessions. The Worker continues to relay only SDP/ICE signaling; audio media flows peer-to-peer over WebRTC.
