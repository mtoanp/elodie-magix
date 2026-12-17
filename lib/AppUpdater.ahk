#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\GuiDialog.ahk
#Include %A_LineFile%\..\GuiInputField.ahk
#Include %A_LineFile%\..\GuiProgressBar.ahk

; UI and process orchestration stay in AHK. Windows PowerShell 5.1 performs
; network, Authenticode and transactional file operations off the GUI thread.
class AppUpdater {
    static VersionColors := {
        Current: {Fill: 0xF6EFF7, Border: 0xE6DAEC, Text: "694395"},
        Newer: {Fill: 0xE8F5EC, Border: 0xC3E0CC, Text: "226044"}}
    static ResultTones := Map(
        "success", {Fill: 0xE8F5EC, Border: 0xC3E0CC, Text: "226044", Glyph: 0xE73E},
        "info", {Fill: 0xF1E8F8, Border: 0xD9CBEA, Text: "694395", Glyph: 0xE946},
        "error", {Fill: 0xFBE6EA, Border: 0xF0C6CF, Text: "B42318", Glyph: 0xE711})

    __New(app, verifyPublisherSignature := true) {
        ; Windows may retain a replaced, loaded image until its instance exits.
        ; Remove only its own temporary image names on the next normal launch.
        if A_IsCompiled {
            loop files A_ScriptFullPath "~RF*.TMP", "F"
                try FileDelete(A_LoopFileFullPath)
        }
        this.App := app
        this.VerifyPublisherSignature := verifyPublisherSignature
        this.Busy := false
        this.WorkerPid := 0
        this.WorkerHandle := 0
        this.Directory := ""
        this.Installing := false
        this.RestartPending := false
        this.CurrentVersion := GetAppVersion()
        this.PollCallback := ObjBindMethod(this, "Poll")
    }

    static IsNewer(latest, current) {
        if !RegExMatch(latest, "^(0|[1-9]\d*)\.(0|[1-9]\d*)\.(0|[1-9]\d*)$")
        || !RegExMatch(current, "^(0|[1-9]\d*)\.(0|[1-9]\d*)\.(0|[1-9]\d*)(?:\.0)?$")
            throw ValueError("Invalid application or release version.")
        return VerCompare(latest, current) > 0
    }

    ; Show common GitHub Markdown as plain text; View release has the full formatting.
    static FormatNotes(text) {
        text := StrReplace(text, "`r`n", "`n")
        text := RegExReplace(text, "m)^#{1,6}[ \t]+", "")
        text := RegExReplace(text, "m)^([ \t]*)[-*+][ \t]+", "$1" Chr(0x2022) " ")
        text := RegExReplace(text, "\*\*(.+?)\*\*", "$1")
        return RegExReplace(text, "\[([^\]\n]+)\]\(https?://[^)\s]+\)", "$1")
    }

    Check(*) {
        if this.Busy || this.RestartPending
            return
        if !A_IsCompiled {
            this.ShowUpdateResult(this.CurrentVersion, "Updates need the app",
                "Self-updates are available in the compiled portable EXE. Compile and sign the application first.",
                "OK", ObjBindMethod(this, "CloseUpdateResult"), "info")
            return
        }
        this.Busy := true
        this.Installing := false
        this.WorkerPid := 0
        this.App.CheckUpdatesButton.Enabled := false
        try {
            this.Directory := A_Temp "\ElodieMagix-update-" this.NewToken()
            DirCreate(this.Directory)
            ; Ahk2Exe embeds the worker, preserving the single-EXE distribution.
            FileInstall "lib\UpdateWorker.ps1", this.Directory "\worker.ps1", true
            this.OpenDialog()
            this.LaunchWorker("Check")
            SetTimer(this.PollCallback, 150)
        } catch as err {
            this.Fail(err.Message)
        }
    }

    OpenDialog() {
        this.Dialog := GuiDialog(this.App.Window, 440, "Elodie Magix updates", "A little more Magix",
            ObjBindMethod(this, "Close"))
        window := this.Dialog.Window
        draw := this.Dialog.Draw
        this.CurrentVersionCard := this.AddVersionCard(18, "Current version", this.CurrentVersion)
        this.LatestVersionCard := this.AddVersionCard(236, "Latest version", Chr(0x2026))
        arrow := window.AddText("x204 y62 w32 h54 Center +0x200 cB79CCF BackgroundFFF8FB", Chr(0xE72A))
        arrow.SetFont("s10", "Segoe MDL2 Assets")
        notesLabel := window.AddText("x18 y130 w404 h18 c806A8A BackgroundFFF8FB", "What's new")
        notesLabel.SetFont("s9", "Segoe UI")
        this.Notes := GuiInputField(window, draw, 18, 152, 404, 196, "FFF8FB", "scroll").Edit
        this.Notes.Opt("+ReadOnly")
        this.SetNotes("Release notes will appear here.")
        this.ProgressText := window.AddText("x18 y360 w404 h18 c694395 BackgroundFFF8FB")
        this.ProgressText.SetFont("s9", "Segoe UI")
        this.Progress := GuiProgressBar(window, draw, 18, 384, 404)
        this.ViewButton := window.AddButton("x18 y408 w132 h38 Disabled", "View release")
        this.UpdateButton := window.AddButton("x262 y408 w160 h38 Disabled Default", "Update now")
        for button in [this.ViewButton, this.UpdateButton]
            button.SetFont("s11", "Segoe UI")
        this.UpdateButton.OnEvent("Click", ObjBindMethod(this, "Update"))
        this.ViewButton.OnEvent("Click", (*) => this.ViewRelease())
        draw.Add(this.UpdateButton, (button, data) => GuiTheme.DrawSaveButton(button, data, true))
        draw.Add(this.ViewButton, (control, data) => GuiTheme.DrawUtilityButton(control, data))
        this.SetProgress("Checking for updates...", "busy")
        this.Dialog.Show(464, this.Dialog.TitleBar.CloseButton)
    }

    AddVersionCard(x, caption, version) {
        window := this.Dialog.Window
        card := {Panel: this.Dialog.AddPanel(x, 62, 186, 54, AppUpdater.VersionColors.Current)}
        card.Caption := window.AddText("x" (x + 14) " y69 w158 h16", caption)
        card.Caption.SetFont("s8", "Segoe UI")
        card.Value := window.AddText("x" (x + 14) " y85 w158 h24", version)
        card.Value.SetFont("s12", "Segoe UI Semibold")
        this.Dialog.Lower(card.Panel)
        this.SetCardColors(card, AppUpdater.VersionColors.Current)
        return card
    }

    SetCardColors(card, colors) {
        card.Panel.Colors := colors
        for label in [card.Caption, card.Value] {
            label.Opt("Background" Format("{:06X}", colors.Fill))
            label.SetFont("c" colors.Text)
        }
        DllCall("InvalidateRect", "Ptr", card.Panel.Hwnd, "Ptr", 0, "Int", false)
    }

    SetNotes(text) {
        edit := this.Notes
        ; Measure with the scroll bar present; text that fits beside it also fits without it.
        DllCall("ShowScrollBar", "Ptr", edit.Hwnd, "Int", 1, "Int", true)
        edit.Value := text
        bounds := Buffer(16)
        SendMessage(0x00B2, 0, bounds.Ptr, edit.Hwnd) ; EM_GETRECT
        lines := SendMessage(0x00BA, 0, 0, edit.Hwnd) ; EM_GETLINECOUNT
        lineHeight := Round(20 * DllCall("GetDpiForWindow", "Ptr", edit.Hwnd, "UInt") / 96)
        overflows := lines * lineHeight > NumGet(bounds, 12, "Int") - NumGet(bounds, 4, "Int")
        DllCall("ShowScrollBar", "Ptr", edit.Hwnd, "Int", 1, "Int", overflows) ; SB_VERT
    }

    ; Progress is a percentage, "busy" for an unknown duration, or empty when nothing runs.
    SetProgress(text, progress := "", tone := "694395") {
        this.Progress.Visible := progress != ""
        ; Longer messages may wrap into the space left by the hidden bar.
        this.ProgressText.Move(, , , progress = "" ? 36 : 18)
        this.ProgressText.SetFont("c" tone)
        if this.ProgressText.Text != text
            this.ProgressText.Text := text
        if progress = "busy"
            this.Progress.Start()
        else if progress = ""
            this.Progress.Stop()
        else
            this.Progress.Set(progress)
    }

    LaunchWorker(mode) {
        if this.WorkerHandle {
            DllCall("CloseHandle", "Ptr", this.WorkerHandle)
            this.WorkerHandle := 0
        }
        command := this.Quote(A_WinDir "\System32\WindowsPowerShell\v1.0\powershell.exe")
        . " -NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass -File " this.Quote(this.Directory "\worker.ps1")
        . " -Mode " mode " -Directory " this.Quote(this.Directory)
        . " -Target " this.Quote(A_ScriptFullPath) " -CurrentVersion " this.Quote(this.CurrentVersion)
        . " -ReleaseApi " this.Quote(GetAppReleaseApi())
        . (this.VerifyPublisherSignature ? "" : " -SkipPublisherSignature")
        . " -OriginalPid " DllCall("GetCurrentProcessId", "UInt")
        this.WorkerStarted := A_TickCount
        this.Phase := mode
        Run(command, A_ScriptDir, "Hide", &pid)
        this.WorkerPid := pid
        this.WorkerHandle := DllCall("OpenProcess", "UInt", 0x100001, "Int", false, "UInt", pid, "Ptr")
        if !this.WorkerHandle
            throw OSError(A_LastError, "Tracking the update worker")
    }

    WorkerRunning() {
        ; Keep the original process object alive so a recycled PID can never
        ; cause cancellation to terminate an unrelated application.
        return this.WorkerHandle && DllCall("WaitForSingleObject", "Ptr", this.WorkerHandle,
            "UInt", 0, "UInt") = 0x102
    }

    Poll(*) {
        try {
            path := this.Directory "\status.ini"
            state := IniRead(path, "Update", "State", "")
            if state = "error" {
                ; The worker releases its mutex before a subsequent operation.
                if this.WorkerRunning()
                    return
                this.Fail(FileRead(this.Directory "\error.txt", "UTF-8"))
                return
            }
            if this.Phase = "Check" && state = "checked" {
                if this.WorkerRunning()
                    return
                latest := IniRead(path, "Update", "Version")
                this.ReleaseUrl := IniRead(path, "Update", "Url")
                this.ViewButton.Enabled := true
                if !AppUpdater.IsNewer(latest, this.CurrentVersion) {
                    this.Close()
                    this.ShowUpToDate()
                    return
                }
                this.LatestVersionCard.Value.Text := latest
                this.SetCardColors(this.LatestVersionCard, AppUpdater.VersionColors.Newer)
                notes := FileRead(this.Directory "\notes.txt", "UTF-8")
                this.SetNotes(notes != "" ? AppUpdater.FormatNotes(notes) : "No release notes were provided.")
                installable := IniRead(path, "Update", "Installable", "0") = "1"
                this.UpdateButton.Enabled := installable
                if installable {
                    this.SetProgress("Ready to install. Restart the app after updating.")
                    this.UpdateButton.Focus()
                } else
                    this.SetProgress(FileRead(this.Directory "\asset-error.txt", "UTF-8"), , "B42318")
                SetTimer(this.PollCallback, 0)
                return
            }
            if this.Phase = "Update" {
                if state = "downloading" {
                    percent := Min(100, Max(0, Integer(IniRead(path, "Update", "Percent", "0"))))
                    this.SetProgress("Downloading update... " percent "%", percent)
                } else if state = "verifying" {
                    this.SetProgress("Verifying the update...", "busy")
                } else if state = "installing" {
                    this.SetProgress("Installing update...", "busy")
                } else if state = "complete" {
                    if this.WorkerRunning()
                        return
                    this.RestartPending := true
                    this.Installing := false
                    this.App.SetStatus("Update ready - restart Magix")
                    this.Close()
                    this.ShowUpdateSuccess()
                    return
                } else if state = "ready" {
                    if this.Installing
                        return
                    if !AppUpdater.IsNewer(IniRead(path, "Update", "Version", this.LatestVersion), this.CurrentVersion)
                        throw Error("An older or identical version cannot be installed.")
                    this.SetProgress("Saving settings and installing the update...", "busy")
                    if !this.App.Apply()
                        throw Error("Settings could not be saved. Correct them before updating. " this.App.StatusDetails
                        )
                    ; Keep this instance running while the worker replaces the
                    ; file so the success dialog can offer a restart.
                    stream := FileOpen(this.Directory "\commit", "w")
                    stream.Close()
                    this.Installing := true
                }
            }
            if !this.WorkerRunning() && state != "checked"
                throw Error("The update worker stopped unexpectedly. Please try again.")
            if A_TickCount - this.WorkerStarted > (this.Phase = "Check" ? 60000 : 1020000)
                throw Error("The update operation timed out. Please try again.")
        } catch as err {
            this.Fail(err.Message)
        }
    }

    Update(*) {
        if this.Phase != "Check" || this.WorkerRunning()
            return
        try {
            this.LatestVersion := IniRead(this.Directory "\status.ini", "Update", "Version")
            if !AppUpdater.IsNewer(this.LatestVersion, this.CurrentVersion)
                throw Error("An older or identical version cannot be installed.")
            ; Disabling the focused button would leave the dialog without keyboard focus.
            this.Dialog.TitleBar.CloseButton.Focus()
            this.UpdateButton.Enabled := false
            this.SetProgress("Starting download...", "busy")
            FileDelete(this.Directory "\status.ini")
            this.LaunchWorker("Update")
            SetTimer(this.PollCallback, 150)
        } catch as err {
            this.Fail(err.Message)
        }
    }

    ViewRelease() {
        try Run(this.ReleaseUrl)
        catch as err
            this.SetProgress("Could not open the release: " err.Message, , "B42318")
    }

    Fail(message) {
        if !this.WorkerRunning()
            this.Installing := false
        this.App.SetStatus("Update failed", true, message)
        this.Close()
        if !this.Installing {
            try {
                this.ShowUpdateResult(this.CurrentVersion, "Update failed", message,
                    "Close", ObjBindMethod(this, "CloseUpdateResult"), "error")
                return
            }
            try this.CloseUpdateResult()
        }
        ; While the worker is still installing, block here so Poll cannot report the failure repeatedly.
        MsgBox(message, "Elodie Magix updates", "Icon! Owner" this.App.Window.Hwnd)
    }

    ShowUpToDate() {
        this.ShowUpdateResult(this.CurrentVersion, "You're up to date", "You have the latest Magix.",
            "OK", ObjBindMethod(this, "CloseUpdateResult"))
    }

    ShowUpdateSuccess() {
        this.ShowUpdateResult(this.LatestVersion, "Update successful", "Restart Magix to use the new version.",
            "Restart", ObjBindMethod(this, "RestartAfterUpdate"))
    }

    ShowUpdateResult(version, heading, hint, buttonText, onClick, tone := "success") {
        this.CloseUpdateResult()
        colors := AppUpdater.ResultTones[tone]
        this.ResultDialog := GuiDialog(this.App.Window, 360, "Elodie Magix v " version, "Elodie Magix",
            ObjBindMethod(this, "CloseUpdateResult"))
        window := this.ResultDialog.Window
        badge := this.ResultDialog.AddPanel(154, 60, 52, 52, colors, 26)
        icon := window.AddText("x168 y74 w24 h24 Center +0x200 c" colors.Text
            " Background" Format("{:06X}", colors.Fill), Chr(colors.Glyph))
        icon.SetFont("s14", "Segoe MDL2 Assets")
        this.ResultDialog.Lower(badge)
        window.SetFont("s16 cC25478", "Segoe Script")
        window.AddText("x18 y122 w324 h36 Center +0x200 BackgroundFFF8FB", heading)
        ; Without a height, the label grows to fit long error messages.
        window.SetFont("s10 c806A8A", "Segoe UI")
        hintLabel := window.AddText("x26 y164 w308 Center BackgroundFFF8FB", hint)
        hintLabel.GetPos(, &hintTop, , &hintHeight)
        versionLabel := window.AddText("x26 y" (hintTop + hintHeight + 4) " w308 h18 Center c8863B8 BackgroundFFF8FB",
            "Version " version)
        versionLabel.SetFont("s9 italic", "Segoe UI")
        buttonTop := hintTop + hintHeight + 38
        this.ResultButton := window.AddButton("x100 y" buttonTop " w160 h38 Default", buttonText)
        this.ResultButton.SetFont("s11 norm", "Segoe UI")
        this.ResultButton.OnEvent("Click", onClick)
        this.ResultDialog.Draw.Add(this.ResultButton, tone = "success"
            ? (button, data) => GuiTheme.DrawSaveButton(button, data, true)
            : (button, data) => GuiTheme.DrawUtilityButton(button, data))
        this.ResultDialog.Show(buttonTop + 38 + 20, this.ResultButton)
    }

    CloseUpdateResult(*) {
        if !this.HasOwnProp("ResultDialog")
            return
        this.ResultDialog.Destroy()
        this.DeleteProp("ResultDialog")
        this.DeleteProp("ResultButton")
    }

    RestartAfterUpdate(*) {
        this.ResultButton.Enabled := false
        try this.FinishAfterExit(true)
        catch as err {
            this.ResultButton.Enabled := true
            MsgBox("Could not schedule the restart. Please try again.`n`n" err.Message,
                this.ResultDialog.Window.Title, "Icon! Owner" this.ResultDialog.Window.Hwnd)
            return
        }
        ; The restart process also cleans up the old image after exit.
        this.RestartPending := false
        ExitApp()
    }

    Close(*) {
        if this.Installing && this.WorkerRunning() {
            this.Dialog.Window.Hide()
            return
        }
        SetTimer(this.PollCallback, 0)
        if this.Directory != "" && !this.Installing {
            try FileAppend("", this.Directory "\cancel")
            ; No replacement is possible before commit. Stop a blocked network
            ; worker before cleaning its files or allowing another check.
            if this.WorkerRunning() {
                DllCall("TerminateProcess", "Ptr", this.WorkerHandle, "UInt", 1)
                DllCall("WaitForSingleObject", "Ptr", this.WorkerHandle, "UInt", 3000)
            }
            SplitPath(this.Directory, &leaf, &parent)
            if StrCompare(RTrim(parent, "\"), RTrim(A_Temp, "\"), false) = 0
            && RegExMatch(leaf, "^ElodieMagix-update-[a-f0-9]{32}$")
            && !(DllCall("GetFileAttributesW", "Str", this.Directory, "UInt") & 0x400)
            && !this.WorkerRunning() {
                try DirDelete(this.Directory, true)
            }
        }
        if this.WorkerHandle {
            DllCall("CloseHandle", "Ptr", this.WorkerHandle)
            this.WorkerHandle := 0
        }
        if this.HasOwnProp("Progress")
            this.Progress.Stop()
        if this.HasOwnProp("Dialog") {
            this.Dialog.Destroy()
            this.DeleteProp("Dialog")
        }
        this.App.CheckUpdatesButton.Enabled := !this.RestartPending
        this.Busy := false
    }

    Shutdown() {
        this.CloseUpdateResult()
        if this.RestartPending
            try this.FinishAfterExit()
        if this.Busy && !this.Installing
            this.Close()
    }

    FinishAfterExit(restart := false) {
        ; Match the original process by creation time as well as PID.
        times := Buffer(32)
        if !DllCall("GetProcessTimes", "Ptr", -1, "Ptr", times, "Ptr", times.Ptr + 8,
            "Ptr", times.Ptr + 16, "Ptr", times.Ptr + 24)
            throw OSError(A_LastError, "Reading the Magix process creation time")
        created := NumGet(times, "Int64")
        target := RegExReplace(A_ScriptFullPath, "['\x{2018}-\x{201B}]", "$0$0")
        command := "$ErrorActionPreference='Stop'; $target='" target "'; "
        . "$directory=[IO.Path]::GetDirectoryName($target); try { "
        . "$old=Get-Process -Id " DllCall("GetCurrentProcessId", "UInt") " -ErrorAction SilentlyContinue; "
        . "if($old){try { "
        . "try {$null=$old.Handle} catch [InvalidOperationException] {if(-not $old.HasExited){throw}}; "
        . "if(-not $old.HasExited -and $old.StartTime.ToFileTimeUtc() -eq " created
        . " -and -not $old.WaitForExit(30000)){throw 'The previous instance did not exit.'} "
        . "} finally {$old.Dispose()}}; "
        . "$pattern=[IO.Path]::GetFileName($target)+'~RF*.TMP'; "
        . "Get-ChildItem -LiteralPath $directory -Filter $pattern -File -ErrorAction SilentlyContinue | "
        . "ForEach-Object {Remove-Item -LiteralPath $_.FullName -Force -ErrorAction SilentlyContinue}; "
        if restart {
            command .= "$start=[Diagnostics.ProcessStartInfo]::new($target); "
            . "$start.WorkingDirectory=$directory; $start.UseShellExecute=$false; "
            . "[Diagnostics.Process]::Start($start).Dispose(); "
        }
        command .= restart ? "} catch {Add-Type -AssemblyName System.Windows.Forms; "
            . "$null=[Windows.Forms.MessageBox]::Show(('Could not restart Magix. Open it from '+$directory+"
            . "[Environment]::NewLine+$_.Exception.Message),'Elodie Magix updates','OK','Error')}"
            : "} catch {}"
        Run(this.Quote(A_WinDir "\System32\WindowsPowerShell\v1.0\powershell.exe")
        . " -NoLogo -NoProfile -NonInteractive -WindowStyle Hidden -Command " this.Quote(command), A_ScriptDir, "Hide")
    }

    NewToken() {
        guid := Buffer(16)
        if DllCall("ole32\CoCreateGuid", "Ptr", guid, "Int") != 0
            throw Error("Could not create an update directory.")
        token := ""
        loop 16
            token .= Format("{:02x}", NumGet(guid, A_Index - 1, "UChar"))
        return token
    }

    Quote(value) {
        if InStr(value, Chr(34)) || InStr(value, "`n") || InStr(value, "`r")
            throw ValueError("Invalid update argument.")
        return Chr(34) value Chr(34)
    }
}
