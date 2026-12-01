#Requires AutoHotkey v2.0

; UI and process orchestration stay in AHK. Windows PowerShell 5.1 performs
; network, Authenticode and transactional file operations off the GUI thread.
class AppUpdater {
    __New(app) {
        this.App := app
        this.Busy := false
        this.WorkerPid := 0
        this.WorkerHandle := 0
        this.Directory := ""
        this.HandedOff := false
        this.PollCallback := ObjBindMethod(this, "Poll")
    }

    static IsNewer(latest, current) {
        if !RegExMatch(latest, "^(0|[1-9]\d*)\.(0|[1-9]\d*)\.(0|[1-9]\d*)$")
            || !RegExMatch(current, "^(0|[1-9]\d*)\.(0|[1-9]\d*)\.(0|[1-9]\d*)(?:\.0)?$")
            throw ValueError("Invalid application or release version.")
        return VerCompare(latest, current) > 0
    }

    Check(*) {
        if this.Busy
            return
        if !A_IsCompiled {
            MsgBox("Self-updates are available in the compiled portable EXE. Compile and sign the application first.",
                "Elodie's Magix updates", "Iconi Owner" this.App.Window.Hwnd)
            return
        }
        this.Busy := true
        this.HandedOff := false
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
        this.Dialog := Gui("+Owner" this.App.Window.Hwnd " -MinimizeBox -MaximizeBox", "Elodie's Magix updates")
        this.Dialog.BackColor := "FFF8FB"
        this.Dialog.SetFont("s17 cC25478", "Segoe Script")
        this.Dialog.AddText("x24 y18 w512 h40", "A little more Magix")
        this.Dialog.SetFont("s10 c344054", "Segoe UI")
        this.Versions := this.Dialog.AddText("x24 y66 w512 h40", "Current version: " GetAppVersion())
        this.Notes := this.Dialog.AddEdit("x24 y114 w512 h236 ReadOnly BackgroundFFFFFF", "Checking GitHub for updates...")
        this.ProgressText := this.Dialog.AddText("x24 y362 w512 h36 c8863B8", "Checking for updates...")
        this.Progress := this.Dialog.AddProgress("x24 y402 w512 h8 c8863B8 BackgroundF1EFF9 +0x8")
        SendMessage(0x040A, 1, 35, this.Progress.Hwnd) ; PBM_SETMARQUEE
        this.UpdateButton := this.Dialog.AddButton("x24 y430 w156 h32 Disabled Default", "Update now")
        this.ViewButton := this.Dialog.AddButton("x202 y430 w156 h32 Disabled", "View release")
        this.LaterButton := this.Dialog.AddButton("x380 y430 w156 h32", "Later")
        this.UpdateButton.OnEvent("Click", ObjBindMethod(this, "Update"))
        this.ViewButton.OnEvent("Click", (*) => this.ViewRelease())
        this.LaterButton.OnEvent("Click", ObjBindMethod(this, "Close"))
        this.Dialog.OnEvent("Close", ObjBindMethod(this, "Close"))
        this.Dialog.OnEvent("Escape", ObjBindMethod(this, "Close"))
        this.Draw := GuiCustomDraw(this.Dialog)
        this.Draw.Add(this.UpdateButton, (button, data) => GuiTheme.DrawSaveButton(button, data, true))
        for button in [this.ViewButton, this.LaterButton]
            this.Draw.Add(button, (control, data) => GuiTheme.DrawUtilityButton(control, data))
        this.App.Window.Opt("+Disabled")
        this.Dialog.Show("w560 h484")
    }

    LaunchWorker(mode) {
        if this.WorkerHandle {
            DllCall("CloseHandle", "Ptr", this.WorkerHandle)
            this.WorkerHandle := 0
        }
        command := this.Quote(A_WinDir "\System32\WindowsPowerShell\v1.0\powershell.exe")
            . " -NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass -File " this.Quote(this.Directory "\worker.ps1")
            . " -Mode " mode " -Directory " this.Quote(this.Directory)
            . " -Target " this.Quote(A_ScriptFullPath) " -CurrentVersion " this.Quote(GetAppVersion())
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
                if !AppUpdater.IsNewer(latest, GetAppVersion()) {
                    this.Close()
                    MsgBox("You're up to date. Current version: " GetAppVersion(),
                        "Elodie's Magix updates", "Iconi Owner" this.App.Window.Hwnd)
                    return
                }
                this.Versions.Text := "Current version: " GetAppVersion() "`nLatest available: " latest
                notes := FileRead(this.Directory "\notes.txt", "UTF-8")
                this.Notes.Value := notes != "" ? notes : "No release notes were provided."
                installable := IniRead(path, "Update", "Installable", "0") = "1"
                this.UpdateButton.Enabled := installable
                this.ProgressText.Text := installable ? "Ready when you are. Settings will be saved before restarting."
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
                    this.ProgressText.Text := "Verifying checksum, publisher signature and executable version..."
                } else if state = "ready" {
                    if !AppUpdater.IsNewer(IniRead(path, "Update", "Version", this.LatestVersion), GetAppVersion())
                        throw Error("An older or identical version cannot be installed.")
                    this.ProgressText.Text := "Saving settings and restarting..."
                    if !this.App.Apply()
                        throw Error("Settings could not be saved. Correct them before updating. " this.App.StatusDetails)
                    ; Flush the commit marker before exiting. The worker must not
                    ; replace anything until both this marker and process exit.
                    stream := FileOpen(this.Directory "\commit", "w")
                    stream.Close()
                    this.HandedOff := true
                    SetTimer(this.PollCallback, 0)
                    ExitApp()
                }
            }
            if !this.WorkerRunning() && state != "checked"
                throw Error("The update worker stopped unexpectedly. The current executable was preserved.")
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
            if !AppUpdater.IsNewer(this.LatestVersion, GetAppVersion())
                throw Error("An older or identical version cannot be installed.")
            this.UpdateButton.Enabled := false
            this.LaterButton.Text := "Cancel"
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
        this.App.SetStatus("Update failed", true, message)
        this.Close()
        MsgBox(message, "Elodie's Magix updates", "Icon! Owner" this.App.Window.Hwnd)
    }

    StopMarquee() {
        SendMessage(0x040A, 0, 0, this.Progress.Hwnd)
        this.Progress.Opt("-0x8")
    }

    Close(*) {
        SetTimer(this.PollCallback, 0)
        if this.Directory != "" && !this.HandedOff {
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
        this.App.CheckUpdatesButton.Enabled := true
        this.Busy := false
    }

    Shutdown() {
        if this.Busy && !this.HandedOff
            this.Close()
    }

    static AcknowledgeStartup() {
        if !A_IsCompiled
            return
        for argument in A_Args {
            if RegExMatch(argument, "^--magix-update-ready=([a-f0-9]{32})$", &match) {
                handle := DllCall("OpenEventW", "UInt", 0x2, "Int", false,
                    "Str", "Local\ElodieMagix.Ready." match[1], "Ptr")
                if handle {
                    DllCall("SetEvent", "Ptr", handle)
                    DllCall("CloseHandle", "Ptr", handle)
                }
            }
        }
    }

    NewToken() {
        guid := Buffer(16)
        if DllCall("ole32\CoCreateGuid", "Ptr", guid, "Int") != 0
            throw Error("Could not create an update directory.")
        token := ""
        Loop 16
            token .= Format("{:02x}", NumGet(guid, A_Index - 1, "UChar"))
        return token
    }

    Quote(value) {
        if InStr(value, Chr(34)) || InStr(value, "`n") || InStr(value, "`r")
            throw ValueError("Invalid update argument.")
        return Chr(34) value Chr(34)
    }
}
