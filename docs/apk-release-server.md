# OpenHouseAI APK Release Server

This document defines the remote APK release server used by the Android app and the SmallPhone web UI. It is not the local `service-manager` API.

## Layout

The server may be a static HTTPS host:

```text
https://example.com/openhouse/releases/manifest.json
https://example.com/openhouse/releases/openhouseai-0.119.0-universal.apk
```

Clients store the release server base URL and channel in the shared OpenHouseAI settings. Android performs APK download and installation. SmallPhone web only edits the same settings and checks the manifest.

## Manifest v1

```json
{
  "schemaVersion": 1,
  "channel": "stable",
  "packageName": "com.termux",
  "latestVersionCode": 119,
  "latestVersionName": "0.119.0",
  "apkUrl": "https://example.com/openhouse/releases/openhouseai-0.119.0-universal.apk",
  "apkSha256": "64 lowercase hex characters",
  "apkSizeBytes": 123456789,
  "signingCertificateSha256": "optional 64 lowercase hex characters",
  "runtimePayloadVersion": "2026.06.26.1",
  "forceUpdate": false,
  "releaseNotes": "Short user-facing release notes."
}
```

Required fields are `schemaVersion`, `channel`, `packageName`, `latestVersionCode`, `latestVersionName`, `apkUrl`, `apkSha256`, and `apkSizeBytes`.

## Client Rules

- Reject manifests with an unsupported `schemaVersion`.
- Reject manifests whose `packageName` differs from the current Android package.
- Reject same or lower `latestVersionCode`.
- Reject APK URLs that are not `http` or `https`.
- Download the APK stream to app cache and verify `apkSha256`.
- Android must verify the downloaded APK package name and signing certificate compatibility before launching the installer.
- Normal Android devices require a system install confirmation; the app must not assume silent installation.

## Runtime Sync

The APK embeds the runtime payload and bootstrap scripts. After the user installs a new APK and opens the app, the app should run:

```sh
bash ~/.smallphoneai-bootstrap/bootstrap.sh sync-core-stack
```

That action updates bundled runtime components, syncs the OpenHouse registry, starts the local stack, and reports status. It must not run full first-install stages such as system package installation or AI CLI installation.
