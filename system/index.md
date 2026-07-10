# OpenHouse System Index

Generated at: 2026-07-10T05:23:42Z

## File Inbox (`file-inbox`)
- Kind: file
- Summary: Shared staging area for files opened with or shared to OpenHouse.
- Service refs: none
- Entries:
  - file: Android inbox
- Locations:
  - android: /storage/emulated/0/OpenHouse/Inbox
  - termux: /data/data/com.termux/files/home/OpenHouse/Inbox
  - ubuntu: /root/OpenHouse/Inbox
- AI description: Files from Android share/open-with flows should be staged here before AI processing. Tell users the Android, Termux, and Ubuntu paths when describing an uploaded file.
- When unavailable: Check whether the Android storage permission and projected inbox directories exist.

## OpenHouse Workspace (`openhouse-workspace`)
- Kind: file
- Summary: Native work partition with Android, Termux, and Ubuntu visible roots.
- Service refs: none
- Entries:
  - file: Android workspace
- Locations:
  - android: /storage/emulated/0/OpenHouse
  - termux: /data/data/com.termux/files/home/OpenHouse
  - ubuntu: /root/OpenHouse
- AI description: Use this workspace when explaining where OpenHouse data lives across Android, Termux, and Ubuntu.
- When unavailable: Check storage permission and root directory projections. This subject has no service-manager service.

## Pi Agent (`pi-agent`)
- Kind: runtime-http
- Summary: OpenHouse main AI workbench and human-facing web entry.
- Service refs: pi-agent@termux/service-manager, pi-web@termux/service-manager
- Entries:
  - web: http://127.0.0.1:30141/
- Locations:
  - termux: /data/data/com.termux/files/home/smallphoneai-repos/pi-agent
  - termux: /data/data/com.termux/files/home/smallphoneai-repos/pi-web
  - termux: /data/data/com.termux/files/home/.pi
  - ubuntu: $HOME/smallphoneai-repos/smallphone-active
- AI description: Pi Agent is the primary OpenHouse AI workbench. Its service state is controlled by service-manager through the pi-web service id.
- When unavailable: First inspect service-manager status and logs for pi-agent/pi-web. If the services are running, run openhouse-system check pi-agent to probe the web endpoint and declared paths.

## Service Control (`service-control`)
- Kind: runtime-http
- Summary: Local service-manager control surface for service status, lifecycle actions, and logs.
- Service refs: none
- Entries:
  - web: http://127.0.0.1:20087/
- Locations:
  - termux: /data/data/com.termux/files/home/.config/openhouseai/service-manager/config.json
- AI description: service-manager is the standing service control layer. It answers service status, lifecycle, and logs for explicit service ids; it does not infer runtime or perform subject endpoint/file/skill checks.
- When unavailable: Repair the Termux native service-manager control plane before using higher-level subject checks.

