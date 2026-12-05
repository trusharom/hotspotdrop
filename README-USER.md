# HotspotDrop — user guide

Zero-cloud, peer-to-peer file & link transfer between your Android phone and
Windows PC. No internet, no account, no server — both devices just need to be
on the same Wi-Fi or phone hotspot.

## Install
- **Android:** install `HotspotDrop.apk` (allow "install from unknown apps" if asked).
- **Windows:** run `BUILD_ON_WINDOWS.ps1` once (see below) → unzip
  `HotspotDrop-Windows.zip` from your Desktop → run `HotspotDrop.exe`.

## First-time pairing (one minute)
1. Open HotspotDrop on both devices.
2. On one device, open the **Pairing** tab — it shows a code like `HD-7K2P-9QX4`.
3. On the other device, Pairing tab → type that same code → **Use this code**.
4. Done. The radar on the Drop tab turns LINKED when the devices see each other.

Transfers are HMAC-signed with a key derived from this code — other devices
on the same network without the code are rejected.

## Daily use
- **Send files:** Drop tab → **Send files** (or on Android, share from any app:
  Share → HotspotDrop).
- **Send a link/text:** paste it on the Drop tab → **Drop it**.
- **Device away?** Drops wait in the **Queue** and auto-send, in order, when
  the other device comes back. Nothing is lost.
- **Received items** land in the **Inbox**; files are saved in the app's
  Documents folder under `HotspotDrop/Received`.

## Building the Windows EXE (one time, on your PC)
Prerequisite: Visual Studio 2022 (free Community edition) with the
**"Desktop development with C++"** workload.
Then right-click `BUILD_ON_WINDOWS.ps1` → **Run with PowerShell**. It installs
Flutter if needed, builds, and puts `HotspotDrop-Windows.zip` on your Desktop.
Unzip it, keep the folder's contents together, run `HotspotDrop.exe`.
(Flutter Windows apps are an .exe plus its DLLs and a `data` folder — the zip
keeps them together. SmartScreen may ask "More info → Run anyway" once,
because the build is unsigned.)

## Notes
- The Android APK is signed with a debug key: fine for your own devices,
  not a Play Store build.
- Ports used on your local network: UDP 45454 (discovery), TCP 45455 (transfer).
  Allow HotspotDrop through Windows Firewall on private networks when asked.
