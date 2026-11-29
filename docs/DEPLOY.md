# Deploying Rootward

Godot 4.5.1, GDScript only. Presets for macOS, Windows Desktop and Linux are in `export_presets.cfg`. Exports go
to `export/`, which is gitignored.

## 1. Install the export templates (once)

The templates must match the editor exactly (4.5.1.stable).

Editor: Editor menu, Manage Export Templates, Download and Install.

Command line:

    mkdir -p /tmp/tpz && cd /tmp/tpz
    curl -L -o templates.tpz https://github.com/godotengine/godot-builds/releases/download/4.5.1-stable/Godot_v4.5.1-stable_export_templates.tpz
    unzip -q templates.tpz            # makes ./templates
    # Linux:  ~/.local/share/godot/export_templates/4.5.1.stable/
    # macOS:  ~/Library/Application Support/Godot/export_templates/4.5.1.stable/
    mkdir -p ~/.local/share/godot/export_templates/4.5.1.stable
    cp -r templates/* ~/.local/share/godot/export_templates/4.5.1.stable/

The download is about 1.3 GB. If it is blocked on your network, download the `.tpz` in a browser from the URL above
and use Editor, Manage Export Templates, Install From File.

## 2. Export for Mac

    godot --headless --path /path/to/rootward --import      # after adding files
    godot --headless --path /path/to/rootward --export-release "macOS" export/Rootward-mac.zip

The zip holds `Rootward.app`: a universal binary (Apple Silicon and Intel), icon from `icon.png`, bundle id
`com.rootward.game`, name "Rootward". Unzip it, then drag `Rootward.app` to Applications or run it from anywhere.

This works from Linux or Windows too: the exporter signs with Godot's built-in ad-hoc codesigner, so no Mac or Xcode is needed.

### Ad-hoc signing (what the preset does)

`codesign/codesign = Built-in (ad-hoc only)`, notarization off. Ad-hoc means the app is signed with no identity, so macOS
treats it as an unidentified developer's app. It runs fine on Apple Silicon (which requires some signature) but Gatekeeper
warns the first time. For a signed and notarized build you need an Apple Developer account (99 USD a year); change
the preset's Codesign and Notarization options then.

### Opening past Gatekeeper

If the app was downloaded (itch.io, a zip over chat), macOS quarantines it and says it cannot verify it. Either:

- Right-click (or Control-click) `Rootward.app`, choose Open, then Open again in the dialog. Only needed once.
- Or in Terminal: `xattr -dr com.apple.quarantine /path/to/Rootward.app`
- On recent macOS: if the first double-click is refused, open System Settings, Privacy and Security, scroll to the
  message about Rootward and press Open Anyway.

### Folder access on macOS (non-sandboxed, ad-hoc)

The app is not sandboxed (`app_sandbox/enabled=false`), so it needs no entitlement to use the folder picker (CHOOSE FOLDER
opens the native macOS open panel) or to read a folder you pick or paste. What macOS adds on its own is TCC prompts:
the first time Rootward reads inside Desktop, Documents, Downloads, a network volume or a removable drive, macOS asks
"Rootward would like to access files in your Documents folder". The prompt text comes from the Info.plist keys the preset
sets (`NSDesktopFolderUsageDescription`, `NSDocumentsFolderUsageDescription`, `NSDownloadsFolderUsageDescription`,
`NSNetworkVolumesUsageDescription`, `NSRemovableVolumesUsageDescription`). The player taps Allow. If they tapped Don't
Allow, fix it in System Settings, Privacy and Security, Files and Folders (or Full Disk Access) and tick Rootward. Folders
outside those (the home folder itself, `~/code`, and so on) need no prompt. Picking a folder through the open panel
also grants access to that folder for the session. No entitlements are needed because the app is not sandboxed; with an
app sandbox you would need `files_user_selected` read-only instead.

An ad-hoc app gets a new identity on every re-export, so macOS may ask again after an update. This is expected.

## 3. Windows and Linux

    godot --headless --path . --export-release "Windows Desktop" export/windows/Rootward.exe
    godot --headless --path . --export-release "Linux" export/linux/Rootward.x86_64

Both embed the data pack in the executable (one file). Windows resources (icon in the exe) need rcedit, which the
preset leaves off; the game still runs and shows the icon in its window. Smoke test the Linux build:

    export/linux/Rootward.x86_64 --headless --quit

For a full visual pass of any build: `Rootward.x86_64 --autostart=/some/folder --shots=/tmp/shots` (needs a display, or `xvfb-run`).

## 4. itch.io with butler

1. Create the game page on itch.io (Kind of project: Downloadable). Note your user and game, for example `you/rootward`.
2. Install butler: itch.io/docs/butler (a single binary), then `butler login` once.
3. Push each build to its own channel, one command each:

        butler push export/Rootward-mac.zip you/rootward:mac --userversion 0.1.0
        cd export/windows && butler push . you/rootward:windows --userversion 0.1.0
        cd ../linux && butler push . you/rootward:linux --userversion 0.1.0

   A channel name containing `mac`, `osx`, `windows` or `linux` sets the platform tag on the page automatically.
   butler uploads only the diff after the first push.
4. On the game page, tell Mac players about right-click, Open (section above).

## 5. Where audio goes

Drop files in `audio/sfx/<name>.ogg|.wav|.mp3` and `audio/music/<name>.ogg|.mp3`. Names are listed with a one-line
description in `audio/README.md`. Open the project in the editor once so they import, then export again. Missing files
fall back to quiet generated placeholders (sfx) and silence (music), so a partial set is fine.
