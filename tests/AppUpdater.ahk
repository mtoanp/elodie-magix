#Requires AutoHotkey v2.0
#Include ..\main.ahk

try {
    checks := [
        ["1.2.2", "1.2.1", true],
        ["1.10.0", "1.9.9", true],
        ["2.0.0", "1.99.99", true],
        ["1.2.1", "1.2.1", false],
        ["1.2.1", "1.2.1.0", false],
        ["1.2.0", "1.2.1", false],
        ["0.9.9", "1.0.0", false]]
    for check in checks {
        if AppUpdater.IsNewer(check[1], check[2]) != check[3]
            throw Error("Version comparison failed: " check[1] " / " check[2])
    }
    for invalid in ["v1.2.3", "1.2", "1.2.3-beta", "01.2.3", "invalid"] {
        rejected := false
        try AppUpdater.IsNewer(invalid, "1.0.0")
        catch ValueError
            rejected := true
        if !rejected
            throw Error("Invalid release version accepted: " invalid)
    }
    FileAppend("PASS: AHK VerCompare and invalid-version checks (12)`n", "*")

    notes := "## New`r`n- **Bold** item`r`n* See [docs](https://example.com/a)`n`n2 * 3 - 1"
    bullet := Chr(0x2022) " "
    if AppUpdater.FormatNotes(notes) != "New`n" bullet "Bold item`n" bullet "See docs`n`n2 * 3 - 1"
        throw Error("Release notes were not converted to plain text.")
    FileAppend("PASS: release notes formatting`n", "*")

    ; Drive every dialog state from status files, without the compiled app or network worker.
    owner := Gui()
    updater := FixtureUpdater({Window: owner, CheckUpdatesButton: owner.AddButton(, "Updates"), SetStatus: (*) => 0})
    updater.Begin()
    AssertUpdater(WinExist("ahk_id " updater.Dialog.Window.Hwnd), "The update dialog did not open.")
    AssertUpdater(!DllCall("IsWindowEnabled", "Ptr", owner.Hwnd), "The update dialog must be modal.")
    AssertUpdater(updater.Progress.Visible && updater.Progress.Busy, "Checking must show activity.")
    AssertUpdater(!updater.Notes.Focused, "The release notes must not open focused.")
    updater.Report("checked", "1.0.1", "1")
    AssertUpdater(updater.UpdateButton.Enabled && !updater.Progress.Visible && !updater.Progress.Busy
        && updater.LatestVersionCard.Value.Text = "1.0.1", "An available update must be installable.")
    updater.Phase := "Update"
    updater.Running := true
    IniWrite(62, updater.Directory "\status.ini", "Update", "Percent")
    updater.Report("downloading", "1.0.1", "1")
    AssertUpdater(updater.Progress.Visible && updater.Progress.Percent = 62, "Downloading must show its percentage.")
    updater.Running := false
    updater.Close()
    AssertUpdater(DllCall("IsWindowEnabled", "Ptr", owner.Hwnd), "Closing must enable the main window.")

    updater.Begin()
    updater.Report("checked", "1.0.1", "0", "Missing asset")
    AssertUpdater(!updater.UpdateButton.Enabled && updater.ProgressText.Text = "Missing asset",
        "A release without a usable asset must explain why.")
    updater.Close()
    updater.Begin()
    updater.Report("checked", "1.0.0", "1")
    AssertUpdater(!updater.HasOwnProp("Dialog") && WinExist("ahk_id " updater.ResultDialog.Window.Hwnd),
        "The up-to-date result did not replace the update dialog.")
    updater.CloseUpdateResult()
    updater.Begin()
    updater.Fail("Expected test failure")
    AssertUpdater(!updater.Busy && updater.ResultButton.Text = "Close", "A failure must show its result dialog.")
    updater.CloseUpdateResult()
    AssertUpdater(DllCall("IsWindowEnabled", "Ptr", owner.Hwnd), "Closing a result must enable the main window.")
    owner.Destroy()
    FileAppend("PASS: update dialog states`n", "*")
    ExitApp(0)
} catch as err {
    FileAppend("FAIL: " err.Message "`n", "**")
    ExitApp(1)
}

class FixtureUpdater extends AppUpdater {
    Running := false
    WorkerRunning() => this.Running

    Begin() {
        this.CurrentVersion := "1.0.0"
        this.Directory := A_Temp "\ElodieMagix-update-" this.NewToken()
        DirCreate(this.Directory)
        this.OpenDialog()
        this.Busy := true
        this.Phase := "Check"
        this.WorkerStarted := A_TickCount
    }

    Report(state, version, installable, assetError := "") {
        for key, value in Map("State", state, "Version", version, "Installable", installable,
            "Url", "https://example.com/")
            IniWrite(value, this.Directory "\status.ini", "Update", key)
        for name, text in Map("notes", "- Notes", "asset-error", assetError) {
            file := FileOpen(this.Directory "\" name ".txt", "w", "UTF-8")
            file.Write(text)
            file.Close()
        }
        this.Poll()
    }
}

AssertUpdater(condition, message) {
    if !condition
        throw Error(message)
}
