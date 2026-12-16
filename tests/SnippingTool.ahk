#Requires AutoHotkey v2.0
#Include ..\main.ahk

; Use uniquely named copies of the interpreter so these checks never stop the
; user's actual Snipping Tool or screen clipping session.
work := A_ScriptDir "\.work-snipping-" DllCall("GetCurrentProcessId", "UInt") "-" A_TickCount
fixturePids := []
app := 0
restartMethod := SnippingTool.GetOwnPropDesc("Restart")
exitCode := 0
try {
    DirCreate(work)
    fixture := work "\fixture.ahk"
    FileAppend("#Requires AutoHotkey v2.0`n#SingleInstance Off`nPersistent(true)`n", fixture)
    for index in [1, 2] {
        name := "Magix-snipping-test-" DllCall("GetCurrentProcessId", "UInt") "-" index ".exe"
        executable := work "\" name
        FileCopy(A_AhkPath, executable)
        SnippingTool.StopProcess(name) ; Already stopped is a successful reset.
        loop 2 {
            Run('"' executable '" /ErrorStdOut "' fixture '"', work, "Hide", &pid)
            fixturePids.Push(pid)
            AssertSnipping(ProcessWait(pid, 2), "Fixture failed to start.")
        }
        SnippingTool.StopProcess(name)
        AssertSnipping(!ProcessExist(name), "All matching instances must be terminated.")
        SnippingTool.StopProcess(name) ; Repeating the action is harmless.
    }
    FileAppend("PASS: missing processes, all instances, and repeated reset (admin=" A_IsAdmin ")`n", "*")

    message := ""
    try FailingSnippingTool.Restart()
    catch as err
        message := err.Message
    AssertSnipping(FailingSnippingTool.Attempts.Length = 2, "Both executables must be attempted after failure.")
    for name in ["SnippingTool.exe", "ScreenClippingHost.exe"]
        AssertSnipping(InStr(message, name ": Fixture access denied."), "Missing failure details for " name)
    FileAppend("PASS: both executables attempted and failures reported`n", "*")

    app := HotkApp(work "\config.ini")
    app.LayoutMappings()
    app.SnippingToolBackground.GetPos(, &cardY, , &cardHeight)
    app.SnippingToolButton.GetPos(, &buttonY, , &buttonHeight)
    AssertSnipping(buttonY >= cardY && buttonY + buttonHeight <= cardY + cardHeight,
        "Restart button must fit inside its card.")
    app.MappingBackground.GetPos(, &customY, , &customHeight)
    AssertSnipping(cardY > customY + customHeight, "Restart card must be below Custom.")

    SnippingTool.DefineProp("Restart", {Call: (*) => 0})
    app.RestartSnippingTool()
    AssertSnipping(app.StatusTone = "success" && app.Status.Text = "Snipping Tool reset",
        "Successful reset must appear in the feedback area.")
    AssertSnipping(app.SnippingToolButton.Enabled, "Restart button must be re-enabled after success.")
    SnippingTool.DefineProp("Restart", {Call: (*) => restartMethod.Call.Call(FailingSnippingTool)})
    app.RestartSnippingTool()
    AssertSnipping(app.StatusIsError && app.StatusTone = "error", "Failed reset must show error feedback.")
    AssertSnipping(InStr(app.StatusDetails, "SnippingTool.exe") && InStr(app.StatusDetails, "ScreenClippingHost.exe"),
        "Feedback must retain details for both failed processes.")
    AssertSnipping(app.SnippingToolButton.Enabled, "Restart button must be re-enabled after failure.")
    AssertSnipping(!app.HasUnsavedChanges() && !FileExist(app.Store.Path), "Reset must not change shortcut settings.")
    FileAppend("PASS: card placement, success/error feedback, and unchanged settings`n", "*")

    legacyPath := work "\legacy.ini"
    FileAppend("[Hotkeys]`nToggleSecondScreen=!sc007`n[CustomMappings]`n1=1|^!F20|^c`n", legacyPath)
    legacy := ConfigStore(legacyPath, app.DefaultKeys).Load()
    AssertSnipping(legacy.Values["RestartSnippingTool"] = "" && legacy.Enabled["RestartSnippingTool"],
        "Existing configurations must leave the new shortcut unassigned.")
    AssertSnipping(legacy.Values[1] = "^!F20" && legacy.Values[HotkeySpec.MappingOutput(1)] = "^c",
        "Adding the action must preserve existing custom mappings.")
    HotkeySpec.AppendMapping(legacy.Values, legacy.Enabled, "^!F21", "^v")
    AssertSnipping(legacy.Values[2] = "^!F21", "New custom mappings must keep their sequential indexes.")

    app.Pending["RestartSnippingTool"] := "^!+F24"
    AssertSnipping(app.Apply(), "The personalized restart shortcut must save and register.")
    saved := app.Store.Load()
    key := saved.Values["RestartSnippingTool"]
    AssertSnipping(key = HotkeySpec.ValidateOne("^!+F24") && saved.Enabled["RestartSnippingTool"],
        "The restart shortcut must survive a configuration reload.")
    SnippingTool.DefineProp("Restart", {Call: (*) => 0})
    app.HideStatus()
    app.Bindings.Plan.Global["$" key].Call("$" key)
    AssertSnipping(app.StatusTone = "success" && app.Status.Text = "Snipping Tool reset",
        "The registered shortcut must dispatch to the restart action.")

    previousScreenKey := app.Pending["ToggleSecondScreen"]
    app.Pending["ToggleSecondScreen"] := key
    AssertSnipping(!app.Apply() && InStr(app.StatusDetails, "conflicts"),
        "A duplicate restart shortcut must be rejected.")
    AssertSnipping(app.Bindings.Current.Has("RestartSnippingTool") && !app.Bindings.Current.Has("ToggleSecondScreen"),
        "Rejected settings must preserve the working shortcut.")
    app.Pending["ToggleSecondScreen"] := previousScreenKey
    app.ToggleActionEnabled("RestartSnippingTool")
    AssertSnipping(app.Apply(), "Disabling the restart shortcut must save.")
    AssertSnipping(!app.Bindings.Current.Has("RestartSnippingTool")
        && !app.Store.Load().Enabled["RestartSnippingTool"] && app.SnippingToolButton.Enabled,
        "Disabling the shortcut must leave the action button available.")
    app.ToggleActionEnabled("RestartSnippingTool")
    app.Clear("RestartSnippingTool")
    AssertSnipping(app.Apply() && app.Store.Load().Values["RestartSnippingTool"] = ""
        && !app.Bindings.Current.Has("RestartSnippingTool"), "Clearing the field must remove the shortcut.")
    FileAppend("PASS: shortcut migration, persistence, dispatch, conflicts, disable, and clear`n", "*")
} catch as err {
    FileAppend("FAIL: " err.Message " (line " err.Line ")`n", "**")
    exitCode := 1
} finally {
    SnippingTool.DefineProp("Restart", restartMethod)
    if IsObject(app) {
        app.OnExit()
        app.Window.Destroy()
    }
    for pid in fixturePids {
        if ProcessExist(pid)
            ProcessClose(pid)
        ProcessWaitClose(pid, 2)
    }
    ; A_ScriptDir is absolute; only remove this runner's directory below tests.
    if DirExist(work) && InStr(work, A_ScriptDir "\.work-snipping-") = 1
        DirDelete(work, true)
}
ExitApp(exitCode)

AssertSnipping(condition, message) {
    if !condition
        throw Error(message)
}

class FailingSnippingTool extends SnippingTool {
    static Attempts := []

    static StopProcess(name) {
        this.Attempts.Push(name)
        throw Error("Fixture access denied.")
    }
}
