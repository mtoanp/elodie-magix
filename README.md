# Elodie Magix

Alt + ²: show/hide UI
Alt + ESC: quit

Default action shortcuts use the French AZERTY number row, without Shift:

| Action           | Shortcut  |
| ---------------- | --------- |
| Previous Desktop | `Alt + &` |
| Next Desktop     | `Alt + é` |
| Switch Monitor   | `Alt + "` |
| Swap Monitors    | `Alt + '` |
| Pin Window       | `Alt + (` |
| Second Screen    | `Alt + -` |

Saved shortcuts are preserved. Click **Reset**, then **Save** in settings to apply
these defaults to an existing configuration. Reload the script or rebuild and
restart the EXE to use the updated version.

Alt + -: toggle the second screen between **Extend** (**Étendre**) and
**PC screen only** (**Écran du PC uniquement**). Change or disable the shortcut in
the **Second Screen** settings row.
The toggle reads the current Windows display configuration on every press, so
changes made through Win + P are respected. Windows restores its saved extended
layout when enabling the screen again. With more than two displays, this switches
all external screens together, like the Windows projection modes.

Alt + (: toggle **Show this window on all desktops** for the active window
(**Afficher cette fenêtre sur tous les bureaux** in Windows 11). Press again to
unpin it. Change or disable the shortcut in the **Pin Window** settings row.
The targeted window's outline flashes once for about 150 ms: bright green when
pinned, vivid orange when unpinned. The thicker border follows the window's rounded
corner preference and stays square for maximized windows.

This action uses undocumented Windows shell interfaces and may need an update
after Windows changes. If the entire app is already set to appear on all desktops,
turn off **Show windows from this app on all desktops** in Task View first.

To check configuration migration and native pin/unpin behavior, run
`AutoHotkey64.exe /ErrorStdOut tests\WindowPinning.ahk` on the normal Windows
desktop. The check briefly shows its own test window and closes it afterwards.

# With AHK++

Install AutoHotkey v2 and Ahk2Exe, AHK++ vscode ext

Compile: Ctrl+Shift+F9
Debug: Ctrl+Alt+F9
Open help: Ctrl+F1
Run: Ctrl+F9
Run selection: Ctrl+F8
Stop: Ctrl+F6

To manual compile from PowerShell:

```powershell
& 'C:\Program Files\AutoHotkey\Compiler\Ahk2Exe.exe' /in 'main.ahk' /base 'C:\Program Files\AutoHotkey\v2\AutoHotkey64.exe'
```

build find in /app
starter: %APPDATA%\Microsoft\Windows\Start Menu\Programs\Startup

## Sign the EXE

After compiling, close the application and run:

```powershell
.\sign.ps1
```

This uses the existing code-signing certificate matching the committed public
`mtoanp.cer` and the updater's SHA-256 certificate pin, and signs
`app/Elodie Magix.exe` with SHA-256. The non-exportable private key stays in
`Cert:\CurrentUser\My` on this Windows account and PC. Signing fails if the pinned
certificate or its private key is missing or expired; it never silently creates
a different publisher certificate.
Run the tool again after each compilation. No Windows trust settings are changed.
The certificate lasts one year; signatures have no trusted timestamp.
Self-signed certificates do not remove SmartScreen warnings on other PCs:
[Microsoft guidance](https://learn.microsoft.com/en-us/windows/apps/package-and-deploy/smartscreen-reputation).

## Portable updates

The **Check for updates** button in a compiled EXE queries the public GitHub
`releases/latest` API without credentials. A newer stable `vMAJOR.MINOR.PATCH`
release shows the current and latest versions and its notes, with **UPDATE NOW**
and **View release** buttons. Close the update window with its title-bar **X**.
Development `.ahk` scripts cannot update themselves.

**Update now** downloads the executable with progress and cancellation, verifies
its SHA-256 digest, byte length, PE architecture, version and pinned publisher
certificate, then saves the current settings. It replaces the existing EXE,
cleans temporary download/worker files and shows **Update successful**, with the
updated version in the window title (for example, **Elodie Magix v 1.3.1**).

Click the green **RESTART** button to close Magix and open its folder in Explorer
with the updated executable selected. Double-click the app there to launch the
new version. Until the current instance closes, it keeps running with update
checks disabled.
The flow creates no backups or restart-marker files and performs no rollback or
automatic launch. Windows locks the old loaded image until its process exits.
A hidden cleanup command deletes that temporary image as soon as the current
instance closes, without waiting for another launch or creating script files.
The next-launch cleanup remains a fallback. Configuration files and Windows
startup shortcuts stay in place.

The temporary Windows PowerShell 5.1 worker is embedded by Ahk2Exe using
`FileInstall`; the portable distribution remains a single EXE. The application
folder must be writable. No administrator elevation or GitHub token is required.
Signature verification pins the exact publisher certificate and permits only the
specific untrusted-root error for that self-signed certificate. Invalid downloads,
other publishers, identical versions and downgrades are rejected before replacement.

For each release, set `Version` in `metadata.ini`, compile and run `sign.ps1`.
Upload the signed EXE with a matching `vMAJOR.MINOR.PATCH` tag. Prefer the original
filename declared in `metadata.ini`; otherwise the release must contain one EXE.
GitHub must supply a SHA-256 asset digest. Missing or ambiguous assets disable
**Update now** while keeping the release notes and **View release** available.
The pinned certificate expires on **26 November 2027**; plan its transition before
expiry, since the signing process has no trusted timestamp.

Run the isolated tests on Windows with AutoHotkey v2, Ahk2Exe and the pinned local
signing key. Temporary test executables are compiled and signed, then removed:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File tests\UpdateWorker.Tests.ps1
```

Version-only tests do not need a signing key:

```powershell
& 'C:\Program Files\AutoHotkey\v2\AutoHotkey64.exe' /ErrorStdOut tests\AppUpdater.ahk
```
