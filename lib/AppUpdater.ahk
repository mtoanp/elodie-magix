#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\GuiInputField.ahk

; UI and process orchestration stay in AHK. Windows PowerShell 5.1 performs
; network, Authenticode and transactional file operations off the GUI thread.
class AppUpdater {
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

    Check(*) {
        if this.Busy || this.RestartPending
            return
        if !A_IsCompiled {
            MsgBox("Self-updates are available in the compiled portable EXE. Compile and sign the application first.",
                "Elodie Magix updates", "Iconi Owner" this.App.Window.Hwnd)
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
        this.Dialog := Gui("+Owner" this.App.Window.Hwnd " -MinimizeBox -MaximizeBox", "Elodie Magix updates")
        this.Dialog.BackColor := "FFF8FB"
        GuiTheme.BlendTitleBar(this.Dialog)
        this.Draw := GuiCustomDraw(this.Dialog)
        this.Dialog.SetFont("s17 cC25478", "Segoe Script")
        this.Dialog.AddText("x24 y18 w512 h40", "A little more Magix")
        this.Dialog.SetFont("s10 c344054", "Segoe UI")
        this.CurrentVersionLabel := this.Dialog.AddText("x24 y64 w244 h28 +0x200 c8863B8",
            "Current: " this.CurrentVersion)
        this.LatestVersionLabel := this.Dialog.AddText("x292 y64 w244 h28 Right +0x200 c8863B8", "Latest: ...")
        for label in [this.CurrentVersionLabel, this.LatestVersionLabel]
            label.SetFont("s11", "Segoe Script")
        this.Notes := GuiInputField(this.Dialog, this.Draw, 24, 106, 512, 244, "FFF8FB", "scroll").Edit
        this.Notes.Opt("+ReadOnly")
        this.Notes.Value := "Checking GitHub for updates..."
        this.ProgressText := this.Dialog.AddText("x24 y370 w376 h32 c8863B8", "Checking for updates...")
        this.ProgressText.SetFont("s9", "Segoe UI")
        this.Progress := this.Dialog.AddProgress("x24 y402 w512 h8 c8863B8 BackgroundF1EFF9 +0x8")
        SendMessage(0x040A, 1, 35, this.Progress.Hwnd) ; PBM_SETMARQUEE
        this.UpdateButton := this.Dialog.AddButton("x164 y430 w232 h44 Disabled Default", "UPDATE NOW")
        this.UpdateButton.SetFont("s11 bold", "Segoe UI")
        this.ViewButton := this.Dialog.AddButton("x416 y362 w120 h32 Disabled", "View release")
        this.UpdateButton.OnEvent("Click", ObjBindMethod(this, "Update"))
        this.ViewButton.OnEvent("Click", (*) => this.ViewRelease())
        this.Dialog.OnEvent("Close", ObjBindMethod(this, "Close"))
        this.Dialog.OnEvent("Escape", ObjBindMethod(this, "Close"))
        this.Draw.Add(this.UpdateButton, (button, data) => GuiTheme.DrawSaveButton(button, data, true))
        this.Draw.Add(this.ViewButton, (control, data) => GuiTheme.DrawUtilityButton(control, data))
        this.App.Window.Opt("+Disabled")
        this.Dialog.Show("w560 h498")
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
                this.StopMarquee()
                if !AppUpdater.IsNewer(latest, this.CurrentVersion) {
                    this.Close()
                    this.ShowUpToDate()
                    return
                }
                this.LatestVersionLabel.Text := "Latest: " latest
                notes := FileRead(this.Directory "\notes.txt", "UTF-8")
                this.Notes.Value := notes != "" ? notes : "No release notes were provided."
                installable := IniRead(path, "Update", "Installable", "0") = "1"
                this.UpdateButton.Enabled := installable
                this.ProgressText.Text := installable ? "Restart the app after updating"
                    : FileRead(this.Directory "\asset-error.txt", "UTF-8")
                SetTimer(this.PollCallback, 0)
                return
            }
            if this.Phase = "Update" {
                if state = "downloading" {
                    this.StopMarquee()
                    percent := Min(100, Max(0, Integer(IniRead(path, "Update", "Percent", "0"))))
                    this.Progress.Value := percent
                    this.ProgressText.Text := "Downloading update... " percent "%"
                } else if state = "verifying" {
                    this.ProgressText.Text := "Verifying the update executable..."
                } else if state = "installing" {
                    this.ProgressText.Text := "Installing update..."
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
                    this.ProgressText.Text := "Saving settings and installing the update..."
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
            this.UpdateButton.Enabled := false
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
            this.ProgressText.Text := "Could not open the release: " err.Message
    }

    Fail(message) {
        if !this.WorkerRunning()
            this.Installing := false
        this.App.SetStatus("Update failed", true, message)
        this.Close()
        MsgBox(message, "Elodie Magix updates", "Icon! Owner" this.App.Window.Hwnd)
    }

    ShowUpToDate() {
        this.ShowUpdateResult(this.CurrentVersion, "You're up to date", "You have the latest Magix.",
            "OK", ObjBindMethod(this, "CloseUpdateResult"))
    }

    ShowUpdateSuccess() {
        this.ShowUpdateResult(this.LatestVersion, "Update successful", "Restart Magix to use the new version.",
            "RESTART", ObjBindMethod(this, "RestartAfterUpdate"))
    }

    ShowUpdateResult(version, heading, hint, buttonText, onClick) {
        this.ResultDialog := Gui("+Owner" this.App.Window.Hwnd " -MinimizeBox -MaximizeBox",
            "Elodie Magix v " version)
        this.ResultDialog.BackColor := "FFF8FB"
        GuiTheme.BlendTitleBar(this.ResultDialog)
        this.ResultDialog.SetFont("s17 cC25478", "Segoe Script")
        this.ResultDialog.AddText("x24 y18 w432 h40 Center", heading)
        this.ResultDialog.SetFont("s10 c8863B8", "Segoe UI")
        this.ResultDialog.AddText("x24 y74 w432 h24 Center", hint)
        this.ResultButton := this.ResultDialog.AddButton("x124 y122 w232 h44 Default", buttonText)
        this.ResultButton.SetFont("s11 bold", "Segoe UI")
        this.ResultButton.OnEvent("Click", onClick)
        this.ResultDialog.OnEvent("Close", ObjBindMethod(this, "CloseUpdateResult"))
        this.ResultDialog.OnEvent("Escape", ObjBindMethod(this, "CloseUpdateResult"))
        this.ResultDraw := GuiCustomDraw(this.ResultDialog)
        this.ResultDraw.Add(this.ResultButton, (button, data) => GuiTheme.DrawSaveButton(button, data, true))
        this.App.Window.Opt("+Disabled")
        this.ResultDialog.Show("w480 h190")
        this.ResultButton.Focus()
    }

    CloseUpdateResult(*) {
        if !this.HasOwnProp("ResultDialog")
            return
        this.ResultDraw.Destroy()
        this.ResultDialog.Destroy()
        this.DeleteProp("ResultDraw")
        this.DeleteProp("ResultDialog")
        this.DeleteProp("ResultButton")
        this.App.Window.Opt("-Disabled")
    }

    RestartAfterUpdate(*) {
        this.ResultButton.Enabled := false
        try this.FinishAfterExit(true)
        catch as err {
            this.ResultButton.Enabled := true
            MsgBox("Could not schedule the restart. Please try again.`n`n" err.Message,
                this.ResultDialog.Title, "Icon! Owner" this.ResultDialog.Hwnd)
            return
        }
        ; The restart process also cleans up the old image after exit.
        this.RestartPending := false
        ExitApp()
    }

    StopMarquee() {
        SendMessage(0x040A, 0, 0, this.Progress.Hwnd)
        this.Progress.Opt("-0x8")
    }

    Close(*) {
        if this.Installing && this.WorkerRunning() {
            this.Dialog.Hide()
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
        if this.HasOwnProp("Draw")
            this.Draw.Destroy()
        if this.HasOwnProp("Dialog")
            this.Dialog.Destroy()
        this.App.Window.Opt("-Disabled")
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
