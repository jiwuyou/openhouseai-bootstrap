# SmallPhoneAI Bootstrap

This repo is the online bootstrap source for SmallPhoneAI on Termux/Ubuntu.
It prepares the phone runtime, installs agent CLIs, coordinates SmallPhone
runtime components, and exposes machine-readable hooks for the app shell.

The intended runtime split is:

- Termux native: installer, `service-manager` control plane, Ubuntu/proot
  launcher, bridge, status, and recovery fallback.
- Ubuntu/proot: business services and agent runtimes managed by the native
  `service-manager` through `proot-distro` wrappers/providers.

## Commands

```bash
bash bootstrap.sh install
bash bootstrap.sh full
bash bootstrap.sh check
bash bootstrap.sh status
bash bootstrap.sh hooks
bash bootstrap.sh components
bash bootstrap.sh start
bash bootstrap.sh repair
```

Supporting stages are still available:

```bash
bash bootstrap.sh env-check
bash bootstrap.sh prepare
bash bootstrap.sh termux-packages
bash bootstrap.sh ubuntu
bash bootstrap.sh sync-docs
bash bootstrap.sh ubuntu-packages
bash bootstrap.sh entry-ubuntu
bash bootstrap.sh opencode
bash bootstrap.sh codex
bash bootstrap.sh claude-code
bash bootstrap.sh reasonix
```

`install`/`full` is idempotent and runs:

```text
env-check -> prepare -> termux-packages -> ubuntu -> sync-docs ->
ubuntu-packages -> entry-ubuntu -> opencode -> codex -> claude-code ->
reasonix -> components -> start -> status
```

`components` installs `service-manager` in outer Termux first, using
`$HOME/.config/openhouseai/service-manager/config.json`, then enters
Ubuntu/proot only for business component install/check/register work. It
delegates child repo behavior to:

- `service-manager`
- `cc-connect` / `openhouse-connect`
- `SmallPhone`
- `smallphone-likegirl` control test, through the SmallPhone standalone app
  service registration

The required APK asset archives are:

| Component | APK asset path | Runtime target |
| --- | --- | --- |
| service-manager | `openhouse/product-payloads/service-manager.tar` | Termux `$HOME/smallphoneai-repos/service-manager`, installed to `$PREFIX/bin/service-manager` |
| cc-connect/openhouse-connect | `openhouse/product-payloads/openhouse-connect.tar` | `$HOME/smallphoneai-repos/openhouse-connect` |
| SmallPhone | `openhouse/product-payloads/smallphone.tar` | `$HOME/smallphoneai-repos/smallphone-active` |

The Android host or Gradle asset-copy step must extract/copy those payloads to
`$HOME/.smallphoneai-bootstrap/apk-assets/openhouse/product-payloads` before
first run. `50-install-runtime-components.sh` defaults to
`SMALLPHONEAI_COMPONENT_SOURCE_MODE=bundle`; GitHub/network access is an
optional update path only through `SMALLPHONEAI_COMPONENT_SOURCE_MODE=git-update`
and `SMALLPHONEAI_COMPONENTS_ALLOW_GIT_UPDATE=1`.

Each child repo owns its own `scripts/install.sh`, `scripts/check.sh`, and
`scripts/register-service.sh`. This bootstrap only orchestrates those entry
points.

## OpenHouse Main System

The bootstrap also deploys a non-daemon main-system CLI:

```bash
openhouse-system validate
openhouse-system render
openhouse-system describe pi-agent
openhouse-system check pi-agent
```

This is the single maintenance and AI-facing entry point for subject knowledge
and non-service checks. The real implementation and facts live in Termux
native. Ubuntu gets a same-name shim at `/usr/local/bin/openhouse-system`; it
delegates to the Termux native CLI and passes `--caller-runtime ubuntu`, so AI
and maintenance scripts can use the same command from either Termux or Ubuntu
without copying main-system state into Ubuntu.

It reads subject cards from:

```text
$HOME/.config/openhouseai/subjects.d/*.json
```

and renders:

```text
$HOME/.config/openhouseai/system/index.json
$HOME/.config/openhouseai/system/index.md
```

Subject cards describe what exists in the OpenHouse system for humans and AI:
title, kind, summary, `serviceRefs`, entries, locations, AI-facing notes, and
optional `checks.afterServiceOk`. `serviceRefs` may be strings for legacy cards,
or objects such as `{ "id": "pi-web", "runtime": "ubuntu", "manager":
"service-manager" }`. They must not duplicate service commands; service
lifecycle remains owned by `service-manager`.

When troubleshooting a specific app or subject:

1. Run `openhouse-system check <subject-id>`.
2. The CLI checks the linked `service-manager` service status and logs first.
3. If the service layer shows a problem, it stops there and reports the service
   issue.
4. If services are running, the CLI performs endpoint/path/skill/file checks
   using the runtime context from the subject card.

AI and maintenance entry points should call this CLI instead of directly
entering Ubuntu or directly calling service-manager HTTP APIs.

## App Shell Hooks

`bash bootstrap.sh status` and `bash bootstrap.sh check` print JSON only.
`bash bootstrap.sh hooks` prints the app-shell hook contract as JSON.
`install`/`full`, `start`, and `repair` run startup work and then print the
final status JSON for health gating.
The hook and manifest metadata mark those commands with
`reportsFinalHealth: true`; callers should parse the final stdout JSON object
after any progress logs.

Default readiness ports:

| Component | Endpoint |
| --- | --- |
| SmallPhone frontend | `http://127.0.0.1:22082/` |
| SmallPhone core API | `http://127.0.0.1:22000/` |
| cc-connect bridge | `tcp://127.0.0.1:21010` |
| cc-connect management | `tcp://127.0.0.1:21020` |
| cc-connect webhook/callback | `tcp://127.0.0.1:21040` |
| service-manager | `http://127.0.0.1:20087/` |

Control-test app ports:

| Component | URL |
| --- | --- |
| smallphone-likegirl | `http://127.0.0.1:23003/` |
| smallphone-likegirl clone | `http://127.0.0.1:23008/` |

`cc-connect` is part of readiness unless `SMALLPHONEAI_CC_CONNECT_DISABLED=1`
or `SMALLPHONEAI_DISABLE_CC_CONNECT=1` is set.

The maintenance manifest remains at:

```text
https://raw.githubusercontent.com/jiwuyou/openhouseai-bootstrap/main/openhouseai-manifest.json
```
