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

This creates or reuses a local `mtoanp` code-signing certificate, exports the
public `mtoanp.cer`, and signs `app/Elodie's Magix.exe` with SHA-256. The non-exportable
private key stays in `Cert:\CurrentUser\My` on this Windows account and PC.
Run the tool again after each compilation. No Windows trust settings are changed.
The certificate lasts one year; signatures have no trusted timestamp.
Self-signed certificates do not remove SmartScreen warnings on other PCs:
[Microsoft guidance](https://learn.microsoft.com/en-us/windows/apps/package-and-deploy/smartscreen-reputation).
