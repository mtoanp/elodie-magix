#Requires AutoHotkey v2.0
#Include ..\main.ahk

path := A_Temp "\Magix-starter-loop-" DllCall("GetCurrentProcessId", "UInt") "-" A_TickCount ".ini"
app := 0
exitCode := 0
try {
    inline := "[Starter]" Chr(10) "StarterAuto = true " Chr(59) " Enabled" Chr(10)
    . "StarterLoop = 120 " Chr(59) " Repeat delay" Chr(10)
    . "StarterDuration = 80 " Chr(59) " Visible time" Chr(10) "StarterPosition = tr " Chr(59) " Top right" Chr(10)
    . "StarterSize = 320 " Chr(59) " Square size"
    defaults := StartupGreeting.NormalizeSettings(ReadIniSection(inline, "Starter"))
    AssertStarterLoop(defaults["StarterAuto"] && defaults["StarterLoop"] = 120 && defaults["StarterDuration"] = 80
        && defaults["StarterPosition"] = "tr" && defaults["StarterSize"] = 320,
        "Starter settings must accept inline comments.")
    SplitPath(A_ScriptDir, , &project)
    defaults["StarterBg"] := project "\assets\starter.png"
    app := StarterLoopHarness(path, defaults)
    saved := app.Store.Load()
    app.Store.Save(saved.Values, 1, saved.Enabled)
    AssertStarterLoop(IniRead(path, "Starter", "StarterLoop") = "120", "The app loop default must be saved.")
    for invalid in ["-1", "1.5", "bad", "4294967296", "999999999999999999999999"] {
        IniWrite(invalid, path, "Starter", "StarterLoop")
        AssertStarterLoop(app.Store.LoadStarterSettings()["StarterLoop"] = 120,
        "Invalid loop delays must use the app default: " invalid)
    }
    IniWrite(120, path, "Starter", "StarterLoop")
    FileAppend("PASS: loop defaults, persistence, invalid delays, and inline comments." Chr(10), "*")

    app.ShowTodayMessage()
    AssertStarterLoop(app.Starter.ShowCount = 1 && app.Starter.CloseWindow
        && DllCall("IsWindowVisible", "Ptr", app.Starter.CloseWindow.Hwnd), "Each message must show its close control."
    )
    AssertStarterLoop(WinGetExStyle(app.Starter.Window.Hwnd) & 0x20,
    "The message image must remain click-through.")
    AssertStarterLoop(!(WinGetExStyle(app.Starter.CloseWindow.Hwnd) & 0x20)
    && (WinGetExStyle(app.Starter.CloseWindow.Hwnd) & 0x08000000),
    "The close control must be clickable without taking focus.")
    region := DllCall("gdi32\CreateRectRgn", "Int", 0, "Int", 0, "Int", 0, "Int", 0, "Ptr")
    try {
        DllCall("GetWindowRgn", "Ptr", app.Starter.CloseWindow.Hwnd, "Ptr", region)
        WinGetPos(, , &closeWidth, &closeHeight, app.Starter.CloseWindow.Hwnd)
        AssertStarterLoop(!DllCall("gdi32\PtInRegion", "Ptr", region, "Int", 1, "Int", 1)
        && DllCall("gdi32\PtInRegion", "Ptr", region, "Int", closeWidth // 2, "Int", closeHeight // 2)
        && app.Starter.CloseWindow.BackColor = "8B1026",
        "The deep-red close control must have a clickable X and no surrounding background.")
    } finally {
        DllCall("gdi32\DeleteObject", "Ptr", region)
    }
    WaitStarterClosed(app)
    AssertStarterLoop(!app.Starter.CloseWindow, "Auto-close must also remove the close control.")
    Sleep(50)
    AssertStarterLoop(app.Starter.ShowCount = 1, "A loop must wait its delay after the message closes.")
    WaitStarterShows(app, 2)
    AssertStarterLoop(app.Starter.Window && app.Starter.CloseWindow,
        "A repeated message must create its close control.")
    closeButton := app.Starter.CloseButton
    command := DllCall("GetDlgCtrlID", "Ptr", closeButton.Hwnd, "Int")
    PostMessage(0x0111, command, closeButton.Hwnd, app.Starter.CloseWindow.Hwnd)
    WaitStarterClosed(app)
    Sleep(300)
    AssertStarterLoop(app.Starter.ShowCount = 2 && !app.Starter.CloseWindow
        && IniRead(path, "Starter", "StarterLoop") = "120",
        "The close X must cancel repeating without changing the saved loop preference.")
    FileAppend("PASS: delayed repetition, clickable close X, immediate dismissal, and repeat cancellation." Chr(10),
    "*")

    app.Store.SetStarterSettings(Map("StarterLoop", 0))
    app.ShowTodayMessage()
    WaitStarterClosed(app)
    Sleep(250)
    AssertStarterLoop(app.Starter.ShowCount = 3, "Loop zero must allow one message without repeating.")

    shows := app.Starter.ShowCount
    app.SaveStarterSetting("StarterLoop", 120)
    AssertStarterLoop(app.Starter.ShowCount = shows && !app.Starter.Window,
        "Saving a loop setting must not start a preview.")
    app.ShowTodayMessage()
    WaitStarterClosed(app)
    shows := app.Starter.ShowCount
    app.SaveStarterSetting("StarterLoop", 0)
    Sleep(300)
    AssertStarterLoop(app.Starter.ShowCount = shows && !app.Starter.Window && !app.Starter.CloseWindow,
        "Switching Loop off must cancel a pending repeat without showing another message.")

    app.Store.SetStarterSettings(Map("StarterLoop", 120))
    app.ShowTodayMessage()
    WaitStarterClosed(app)
    shows := app.Starter.ShowCount
    app.Store.SetStarterSettings(Map("StarterLoop", 0))
    Sleep(300)
    AssertStarterLoop(app.Starter.ShowCount = shows,
        "A pending repeat must reread the saved loop setting before showing.")

    app.Store.SetStarterSettings(Map("StarterAuto", true, "StarterLoop", 120))
    app.ShowTodayMessage()
    WaitStarterClosed(app)
    shows := app.Starter.ShowCount
    app.SaveStarterSetting("StarterAuto", false)
    Sleep(300)
    AssertStarterLoop(app.Starter.ShowCount = shows && !app.Starter.Auto,
        "Saving StarterAuto off must cancel a pending repeat immediately.")

    app.Store.SetStarterSettings(Map("StarterAuto", true))
    app.ShowTodayMessage()
    WaitStarterClosed(app)
    shows := app.Starter.ShowCount
    app.Store.SetStarterSettings(Map("StarterAuto", false))
    Sleep(300)
    AssertStarterLoop(app.Starter.ShowCount = shows && !app.Starter.Auto,
        "A pending repeat must honor StarterAuto being disabled in the saved config.")
    app.ShowTodayMessage()
    WaitStarterClosed(app)
    shows := app.Starter.ShowCount
    Sleep(300)
    AssertStarterLoop(app.Starter.ShowCount = shows,
        "A preview while StarterAuto is off must not schedule repeats.")
    AssertStarterLoop(app.LastError = "", "Repeating must not cause display errors: " app.LastError)
    FileAppend(
        "PASS: one-shot behavior at zero, restart, pending-repeat cancellation, saved-setting reload, and StarterAuto off." Chr(
            10), "*")
} catch as err {
    FileAppend("FAIL: " err.Message " (line " err.Line ")" Chr(10), "**")
    exitCode := 1
} finally {
    if IsObject(app)
        app.Starter.Close()
    if FileExist(path)
        FileDelete(path)
}
ExitApp(exitCode)

AssertStarterLoop(condition, message) {
    if !condition
        throw Error(message)
}

WaitStarterClosed(app) {
    deadline := A_TickCount + 1500
    while app.Starter.Window && A_TickCount < deadline
        Sleep(10)
    AssertStarterLoop(!app.Starter.Window, "The message did not close in time.")
}

WaitStarterShows(app, count) {
    deadline := A_TickCount + 1500
    while app.Starter.ShowCount < count && A_TickCount < deadline
        Sleep(10)
    AssertStarterLoop(app.Starter.ShowCount = count, "The message did not repeat as expected.")
}

class StarterLoopHarness extends HotkApp {
    __New(path, defaults) {
        this.Store := ConfigStore(path, HotkeySpec.Defaults(Map()), defaults)
        this.StarterMenu := 0
        this.StartupMessages := ["Coffee first, world domination later"]
        this.Starter := CountingStarterGreeting(defaults, ObjBindMethod(this, "ShowTodayMessage", true))
        this.LastError := ""
    }

    SetSuccess(message) {
        this.LastError := ""
    }

    RefreshStartupGreetingButton() {
    }

    SetStatus(message, isError := false, details := "", *) {
        this.LastError := isError ? details : ""
    }
}

class CountingStarterGreeting extends StartupGreeting {
    __New(settings, callback) {
        super.__New(settings, callback)
        this.ShowCount := 0
    }

    Show(message) {
        super.Show(message)
        this.ShowCount += 1
    }
}
