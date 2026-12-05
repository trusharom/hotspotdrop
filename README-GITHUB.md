# HotspotDrop — build the EXE free on GitHub (no installs on your laptop)

GitHub Actions gives you a free Windows cloud machine that compiles
`HotspotDrop.exe` for you. Public repos: unlimited free build minutes.
Private repos: 2,000 free minutes a month (this build uses ~10).

## Steps
1. On github.com, create a **new repository** named `hotspotdrop`
   (sign up for a free account first if you don't have one).
2. Upload **everything in this folder** to it — including the `.github`
   folder (GitHub's web upload shows hidden folders when you drag the
   whole folder; if `.github` won't drag, open it and upload
   `workflows/build-windows.yml` to the same path).
3. Click **Commit changes**.
4. Open the **Actions** tab and wait for the green tick.
   The Windows and Android jobs run independently, so the Windows build
   still gets produced even if the Android job fails.
5. Open the finished run → **Artifacts** → download
   **HotspotDrop-Windows** → unzip it → run `HotspotDrop.exe` inside
   (keep the folder's contents together: exe + DLLs + `data`).

## If the build goes red
Open the failed job, copy the red error text, and paste it back to your
assistant — it gets fixed from that error.

## What this zip contains
- `lib/` — the full app (UDP discovery, HMAC-signed transfer, offline queue)
- `android/` and `windows/` — the platform projects (no local paths)
- `.github/workflows/build-windows.yml` — the free cloud build definition
- `BUILD_ON_WINDOWS.ps1` — if you'd rather build on your own PC instead
- `README-USER.md` — how to use the app once both devices run it
