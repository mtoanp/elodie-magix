# Elodie's magix

Alt + ²: show/hide UI
Alt + ESC: quit

Default action shortcuts use the French AZERTY number row, without Shift:

| Action | Shortcut |
| --- | --- |
| Previous Desktop | `Alt + &` |
| Next Desktop | `Alt + é` |
| Switch Monitor | `Alt + "` |
| Swap Monitors | `Alt + '` |
| Pin Window | `Alt + (` |
| Second Screen | `Alt + -` |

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
`app/Elodie's Magix.exe` with SHA-256. The non-exportable private key stays in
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
release shows its version and notes, with **Update now**, **View release** and
**Later** buttons. Development `.ahk` scripts cannot update themselves.

**Update now** downloads in the background with progress and cancellation. The
updater checks GitHub's SHA-256 asset digest, byte length, PE architecture,
application identity, embedded version, and Windows Authenticode signature against
the exact pinned publisher certificate. It only tolerates the specific Windows
untrusted-root error for that self-signed certificate. It rejects modified files,
other publishers, expired certificates, identical versions and downgrades.
No certificates are added to Windows trust stores.

After verification, the app validates and saves the current settings (including
pending edits) using the existing Save behavior. Invalid settings cancel the
update. A temporary Windows PowerShell 5.1 worker waits for the app to exit,
atomically replaces the EXE with a backup, then restarts it from the same path and
working directory. The new app must acknowledge successful initialization within
30 seconds and stay alive for two more seconds. Startup or installation failures
restore and restart the original EXE. `config.ini` and Windows startup shortcuts
stay in place. Successful updates remove their backup and temporary files;
failures after shutdown retain diagnostic files and report any recovery path.

The worker is embedded by Ahk2Exe using `FileInstall`; no permanent updater,
PowerShell module, GitHub token or administrator elevation is needed. The portable
directory and EXE must be writable and Windows PowerShell must be permitted by
the machine's policy. Security products can also block PowerShell from starting a
new executable; that failure restores and restarts the original application.
A machine-wide named mutex prevents simultaneous workers
for the same executable. Checking is always manual.

For each release:

1. Set `Version` in `metadata.ini`, compile, and run `sign.ps1`.
2. Upload the signed EXE to a stable GitHub Release tagged with the matching
   `vMAJOR.MINOR.PATCH`. Prefer the original filename `Elodie's Magix.exe`; if that
   name is absent, only a release with a single EXE is selected. Architecture is
   checked again before installation.
3. Ensure the asset API supplies a `sha256:...` digest. Older assets without a
   digest must be uploaded again. Missing/ambiguous assets disable **Update now**
   while keeping release notes and **View release** available.

The pinned certificate expires **26 November 2027** and the current signing process
has no trusted timestamp. Plan a certificate transition while clients can still
accept an update signed by this certificate; changing only the signing key or
the public `.cer` file will make older clients reject new releases. Releases
installed through this updater must retain its startup acknowledgment protocol.

Run the isolated tests on Windows with AutoHotkey v2, Ahk2Exe and the pinned local
signing key (temporary test EXEs are compiled and signed, then removed):

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File tests\UpdateWorker.Tests.ps1
```

The version-only tests need no signing key:

```powershell
& 'C:\Program Files\AutoHotkey\v2\AutoHotkey64.exe' /ErrorStdOut tests\AppUpdater.ahk
```
