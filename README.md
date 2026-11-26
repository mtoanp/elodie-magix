# Elodie's magix

Alt + ²: show/hide UI
Alt + ESC: quit

# With AHK++

Install AutoHotkey v2 and Ahk2Exe, AHK++ vscode ext

Compile: Ctrl+Shift+F9
Debug: Ctrl+Alt+F9
Open help: Ctrl+F1
Run: Ctrl+F9
Run selection: Ctrl+F8
Stop: Ctrl+F6

Run `main.ahk` with AutoHotkey v2, or run the compiled
`app/Elodie's Magix.exe` directly. Keep `config.ini` beside the script or executable.

Set `Version` in `metadata.ini` to change the version shown in the app and embedded in the EXE.

To compile from PowerShell:

```powershell
& 'C:\Program Files\AutoHotkey\Compiler\Ahk2Exe.exe' /in 'main.ahk' /base 'C:\Program Files\AutoHotkey\v2\AutoHotkey64.exe'
```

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
