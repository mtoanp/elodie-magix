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
| Restart Snipping Tool      | Unassigned  |

Action shortcuts use the French AZERTY number row without Shift. The second
screen shortcut toggles between **Extend** and **PC screen only**.

Drag the title bar on the main window or today's message settings popup to move
it. Both use the same rose-colored **X** button to hide the window.

The first three shortcut groups are inside **Desktop**, followed by **Custom**
and **Tool**. Use each section's arrow to expand or collapse it. All sections
start expanded by default, and changes are saved immediately in `config.ini`.
In **Custom**, the arrow is after **+**; adding a mapping expands the section
automatically and saves that preference.

Right-click the **Start with Windows** toolbar button to open the startup folder
for the **current user** (`shell:startup`) or **all users** (`shell:common startup`).
Left-click the button to toggle starting Magix with Windows.

The heart (**Today msgs**) toggles `StarterAuto`: red enables messages at launch,
gray disables them and stops any active message or pending repeat. Clicking it
on also shows a message immediately. The message uses `StarterBg` from `[Starter]` in
`app.ini`. `StarterAuto` (`true` or `false`), `StarterDuration` (milliseconds), `StarterPosition` (`center`, `br`,
`bl`, `topl`, `tr`), `StarterSize` (square side length in pixels, such as `600`), and
`StarterLoop` (delay in milliseconds after closing; `0` disables repetition) in
`app.ini` provide the defaults for `[Starter]` in `config.ini`. Missing preferences are
saved on startup; saved values take priority and are read each time the message
is shown. Older `ShowGreetingOnStart` and `Loop` preferences migrate to the new keys.

Right-click the heart (**Today msgs**) to open its themed popup. Use **▶** beside
the close button to preview the message at any time. Choose one of
the five colored position buttons, or use the minus/plus buttons to adjust the
square size by 100 pixels, duration by one second, and loop delay by one hour.
You can also type values into the fields: size in pixels, duration in seconds,
and loop delay in hours (`1.5` means 1 hour 30 minutes; `0` turns looping off).
Press Enter or leave a field to save; Escape discards unfinished edits.
Changes save silently. Use **▶** to preview them.
`StarterLoop` remains stored as milliseconds in `config.ini`.
A loop waits until the message closes, then waits its delay
before showing another message. Entering **0** stops the loop and closes the message.
The large deep-red **×**, with no background, closes the message immediately and pauses repeating until
you show the message again. Press Escape or click outside the settings popup to close it.

The **Restart Snipping Tool** row inside **Tool** has a button on the left and
a shortcut field on the right. Click the field, press your shortcut, then click
**Save**. The button or saved shortcut force-stops `SnippingTool.exe` and
`ScreenClippingHost.exe` silently, without administrator privileges. The feedback
area reports success or an error. Press `Win + Shift + S` afterward to let Windows
relaunch screen snipping normally.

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

This signs `app/Elodie Magix.exe` using the private key for the publisher
certificate pinned by the updater. The repository's `mtoanp.cer` contains only
the public certificate. The signing certificate and key must be available in
`Cert:\CurrentUser\My` for the Windows account running the script.

The original signing script created the key as non-exportable. If the key is
missing, sign on the original PC under the Windows profile that still has it.
If you already have a matching PFX backup, run these commands under the Windows
account you use to sign.

```powershell
Import-PfxCertificate -FilePath 'C:\path\to\backup.pfx' `
    -CertStoreLocation 'Cert:\CurrentUser\My' `
    -Password (Read-Host 'PFX password' -AsSecureString)
.\sign.ps1
```

If the key cannot be recovered, replacing the publisher certificate requires a
manual upgrade for users whose installed updater pins the original certificate.

## Releases

Download the [latest release](https://github.com/mtoanp/elodie-magix/releases/latest)
or browse [all releases](https://github.com/mtoanp/elodie-magix/releases). The
compiled portable EXE can check for and install newer releases.

Set `Version` and `ReleaseApi` in the `[Release]` section of `app.ini`. The API endpoint returns
the latest release’s version, notes, and download URLs/checksums. Rebuild the EXE
to apply changes. See the [GitHub API documentation](https://docs.github.com/en/rest/releases/releases#get-the-latest-release).
