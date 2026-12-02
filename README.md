# Elodie Magix

Elodie Magix is a Windows desktop utility by [mtoanp](https://github.com/mtoanp),
written in AutoHotkey v2. It provides keyboard shortcuts to navigate virtual
desktops, move or swap windows between monitors, pin a window across desktops,
and toggle external displays. Shortcuts can be changed in the app.

## Default shortcuts

| Action                     | Shortcut    |
| -------------------------- | ----------- |
| Show or hide the app       | `Alt + ²`   |
| Quit                       | `Alt + Esc` |
| Previous desktop           | `Alt + &`   |
| Next desktop               | `Alt + é`   |
| Switch monitor             | `Alt + "`   |
| Swap monitors              | `Alt + '`   |
| Pin or unpin active window | `Alt + (`   |
| Toggle second screen       | `Alt + -`   |

Action shortcuts use the French AZERTY number row without Shift. The second
screen shortcut toggles between **Extend** and **PC screen only**.

## With AHK++

Install AutoHotkey v2, Ahk2Exe, and the AHK++ Visual Studio Code extension.

| Action        | Shortcut            |
| ------------- | ------------------- |
| Compile       | `Ctrl + Shift + F9` |
| Debug         | `Ctrl + Alt + F9`   |
| Open help     | `Ctrl + F1`         |
| Run           | `Ctrl + F9`         |
| Run selection | `Ctrl + F8`         |
| Stop          | `Ctrl + F6`         |

## Sign the EXE

After compiling, close the app and run:

```powershell
.\sign.ps1
```

This signs `app/Elodie Magix.exe` with the configured code-signing certificate.

## Releases

Download the [latest release](https://github.com/mtoanp/elodie-magix/releases/latest)
or browse [all releases](https://github.com/mtoanp/elodie-magix/releases). The
compiled portable EXE can check for and install newer releases.

Set `Version` and `ReleaseApi` in the `[Release]` section of `app.ini`. The API endpoint returns
the latest release’s version, notes, and download URLs/checksums. Rebuild the EXE
to apply changes. See the [GitHub API documentation](https://docs.github.com/en/rest/releases/releases#get-the-latest-release).
