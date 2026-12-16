#Requires AutoHotkey v2.0
#Include ..\main.ahk

path := A_Temp "\Magix-starter-popup-" DllCall("GetCurrentProcessId", "UInt") "-" A_TickCount ".ini"
app := 0
exitCode := 0
try {
    SplitPath(A_ScriptDir, , &project)
    app := StarterMenuHarness(path, project)
    saved := app.Store.Load()
    app.Store.Save(saved.Values, 1, saved.Enabled, false)
    app.Pending := saved.Values.Clone()
    app.Pending["NextDesktop"] := "^!F24"
    originalShortcut := app.Store.Load().Values["NextDesktop"]
    app.Window.Show("NA x40 y40 w240 h80")
    if !A_Args.Length {
        WaitToolbarIconColor(app.StartupButton, 0x98A2B3)
        app.ToggleStartup()
        WaitToolbarIconColor(app.StartupButton, 0x358A5B)
        AssertStarterMenu(app.Startup.IsEnabled(), "Windows startup must enable its isolated test shortcut.")
        app.ToggleStartup()
        WaitToolbarIconColor(app.StartupButton, 0x98A2B3)
        AssertStarterMenu(!app.Startup.IsEnabled(), "Windows startup must remove its isolated test shortcut.")
        WaitToolbarIconColor(app.ShowOnStartButton, 0x98A2B3)
        app.ToggleShowOnStart()
        WaitToolbarIconColor(app.ShowOnStartButton, 0x358A5B)
        AssertStarterMenu(app.Store.LoadShowOnStart(), "Show UI at launch must save its enabled state.")
        app.ToggleShowOnStart()
        WaitToolbarIconColor(app.ShowOnStartButton, 0x98A2B3)
        AssertStarterMenu(!app.Store.LoadShowOnStart(), "Show UI at launch must save its disabled state.")
        AssertStarterMenu(app.Store.Load().Values["NextDesktop"] = originalShortcut
            && app.Pending["NextDesktop"] = "^!F24", "Toolbar toggles must preserve pending shortcut edits.")
        FileAppend("PASS: visible green/gray Windows startup and Show UI icons, persisted settings, and isolated shortcuts." Chr(10), "*")
        WaitStarterHeartColor(app, 0x98A2B3)
        AssertStarterMenu(!app.Starter.Auto && StarterHeartColor(app) = GuiTheme.ColorRef(0x98A2B3),
            "StarterAuto false must display a gray heart.")
        app.ToggleStartupGreeting()
        WaitStarterHeartColor(app, 0xC25478)
        AssertStarterMenu(app.Starter.Auto && IniRead(path, "Starter", "StarterAuto") = "true"
            && StarterHeartColor(app) = GuiTheme.ColorRef(0xC25478) && app.Starter.Window,
            "Enabling the heart must save StarterAuto true, color it red, and show a message.")
        app.ToggleStartupGreeting()
        WaitStarterHeartColor(app, 0x98A2B3)
        AssertStarterMenu(!app.Starter.Auto && IniRead(path, "Starter", "StarterAuto") = "false"
            && StarterHeartColor(app) = GuiTheme.ColorRef(0x98A2B3) && !app.Starter.Window,
            "Disabling the heart must save StarterAuto false, color it gray, and close the message.")
        beforeToggleFailure := FileRead(path)
        app.Store.Path := path ".missing\config.ini"
        app.ToggleStartupGreeting()
        AssertStarterMenu(app.LastError != "" && !app.Starter.Auto
            && StarterHeartColor(app) = GuiTheme.ColorRef(0x98A2B3) && FileRead(path) = beforeToggleFailure,
            "A failed toggle save must preserve the heart color and saved StarterAuto value.")
        app.Store.Path := path
        AssertStarterMenu(app.Store.Load().Values["NextDesktop"] = originalShortcut
            && app.Pending["NextDesktop"] = "^!F24", "Heart toggles must preserve pending shortcut edits.")
        app.Store.SetStarterSettings(Map("StarterAuto", true))
        app.ShowTodayMessage()
        WaitStarterHeartColor(app, 0xC25478)
        AssertStarterMenu(app.Starter.Auto && StarterHeartColor(app) = GuiTheme.ColorRef(0xC25478),
            "Showing a message must refresh the heart from the saved StarterAuto value.")
        app.Store.SetStarterSettings(Map("StarterAuto", false))
        app.ShowTodayMessage(true)
        WaitStarterHeartColor(app, 0x98A2B3)
        AssertStarterMenu(!app.Starter.Auto && StarterHeartColor(app) = GuiTheme.ColorRef(0x98A2B3),
            "A repeat that reloads StarterAuto false must also refresh the heart to gray.")
        app.Starter.Close()
        FileAppend("PASS: persisted StarterAuto toggles, visible red/gray heart pixels, immediate show/close, and failed saves." Chr(10), "*")
    }
    popup := app.BuildStarterMenu()
    popup.Show(app.StartupGreetingButton)

    if A_Args.Length = 2 && (A_Args[1] = "--snapshot" || A_Args[1] = "--close-snapshot") {
        app.Store.SetStarterSettings(Map("StarterSize", 800, "StarterDuration", 6000, "StarterLoop", 5400000))
        popup.Refresh()
        target := popup.Window
        if A_Args[1] = "--close-snapshot" {
            popup.Preview()
            target := app.Starter.CloseWindow
        }
        WinGetPos(&x, &y, &width, &height, target.Hwnd)
        FileAppend(x "," y "," width "," height "," target.Hwnd, A_Args[2])
        deadline := A_TickCount + 20000
        while !FileExist(A_Args[2] ".done") && A_TickCount < deadline
            Sleep(50)
    } else {
        AssertStarterMenu(popup.Visible && popup.PositionButtons.Count = 5, "All five positions must appear directly.")
        target := popup.PositionButtons["br"]
        bounds := Buffer(16)
        DllCall("GetWindowRect", "Ptr", target.Hwnd, "Ptr", bounds)
        point := Buffer(8)
        NumPut("Int", (NumGet(bounds, 0, "Int") + NumGet(bounds, 8, "Int")) // 2,
            "Int", (NumGet(bounds, 4, "Int") + NumGet(bounds, 12, "Int")) // 2, point)
        DllCall("ScreenToClient", "Ptr", popup.Window.Hwnd, "Ptr", point)
        AssertStarterMenu(DllCall("ChildWindowFromPointEx", "Ptr", popup.Window.Hwnd,
            "Int64", NumGet(point, 0, "Int64"), "UInt", 0, "Ptr") = target.Hwnd,
            "The card background must not cover the position buttons.")
        beforePreview := FileRead(path)
        PreviewStarter(popup, app)
        AssertStarterMenu(FileRead(path) = beforePreview, "Previewing must preserve all saved preferences.")
        FileAppend("PASS: play button previews on demand without changing saved preferences." Chr(10), "*")
        previewWindow := app.Starter.Window.Hwnd
        ClickStarter(popup.PositionButtons["br"], app, "StarterPosition", "br")
        AssertStarterMenu(app.Starter.Window.Hwnd = previewWindow && popup.Visible,
            "Position changes must save without replacing the displayed message.")
        AssertStarterMenu(app.Store.Load().Values["NextDesktop"] = originalShortcut
            && app.Pending["NextDesktop"] = "^!F24", "Auto-save must preserve pending shortcut edits.")
        AssertStarterMenu(!app.Store.LoadStarterSettings()["StarterAuto"], "Editing options must preserve the startup toggle.")
        FileAppend("PASS: silent position saves, persistent popup, and shortcut isolation." Chr(10), "*")

        size := popup.Steppers["StarterSize"]
        duration := popup.Steppers["StarterDuration"]
        ClickStarter(size.More, app, "StarterSize", 700)
        WinGetPos(, , &width, &height, app.Starter.Window.Hwnd)
        AssertStarterMenu(width = 600 && height = 600 && size.Value.Value = "700" && size.Unit.Text = "px",
            "Size changes must save without redrawing the current message.")
        PreviewStarter(popup, app)
        WinGetPos(, , &width, &height, app.Starter.Window.Hwnd)
        AssertStarterMenu(width = 700 && height = 700, "Play must preview the latest saved size.")
        ClickStarter(size.Less, app, "StarterSize", 600)
        ClickStarter(duration.Less, app, "StarterDuration", 7000)
        ClickStarter(duration.More, app, "StarterDuration", 8000)
        AssertStarterMenu(duration.Value.Value = "8" && duration.Unit.Text = "s", "Duration controls must display seconds.")
        FileAppend("PASS: size changes by 100 pixels and duration changes by one second, with immediate saves." Chr(10), "*")

        repeating := popup.Steppers["StarterLoop"]
        AssertStarterMenu(repeating.Value.Value = "0" && repeating.Unit.Text = "h" && !repeating.Less.Enabled,
            "Loop must initially show zero hours.")
        ClickStarter(repeating.More, app, "StarterLoop", 3600000)
        AssertStarterMenu(repeating.Value.Value = "1" && app.Starter.Window,
            "The loop control must step by one hour and save milliseconds.")
        previews := app.PreviewCount
        ClickStarter(repeating.Less, app, "StarterLoop", 0)
        AssertStarterMenu(repeating.Value.Value = "0" && !app.Starter.Window && !app.Starter.CloseWindow
            && app.PreviewCount = previews && popup.Visible,
            "Turning looping off must close the message without creating another preview.")
        FileAppend("PASS: one-hour loop steps, persisted milliseconds, and immediate stop at zero." Chr(10), "*")

        TypeStarter(popup, app, "StarterSize", "531", 531)
        AssertStarterMenu(!app.Starter.Window, "Typing a value must not create a preview.")
        PreviewStarter(popup, app)
        WinGetPos(, , &width, &height, app.Starter.Window.Hwnd)
        AssertStarterMenu(width = 531 && height = 531, "Typed pixel sizes must preview exactly.")
        TypeStarter(popup, app, "StarterDuration", "2.5", 2500)
        TypeStarter(popup, app, "StarterLoop", "1.5", 5400000)
        AssertStarterMenu(IniRead(path, "Starter", "StarterLoop") = "5400000" && repeating.Value.Value = "1.5",
            "Typing 1.5 hours must save 90 minutes in milliseconds.")
        ClickStarter(repeating.More, app, "StarterLoop", 9000000)
        ClickStarter(repeating.Less, app, "StarterLoop", 5400000)
        TypeStarter(popup, app, "StarterLoop", "1,5", 5400000)

        duration.Value.Focus()
        duration.Value.Value := "3.25"
        popup.PreviewButton.Focus()
        WaitStarterSetting(app, "StarterDuration", 3250)
        AssertStarterMenu(duration.Value.Value = "3.25", "Leaving a field must save decimal seconds.")
        repeating.Value.Focus()
        beforeTyping := FileRead(path)
        repeating.Value.Value := "1."
        Sleep(50)
        AssertStarterMenu(FileRead(path) = beforeTyping, "Incomplete typing must not save partial input.")
        repeating.Value.Value := "1.5"
        ControlSend("{Enter}", repeating.Value)
        Sleep(50)

        size.Value.Focus()
        size.Value.Value := "545"
        previews := app.PreviewCount
        PreviewStarter(popup, app)
        AssertStarterMenu(app.Store.LoadStarterSettings()["StarterSize"] = 545 && app.PreviewCount = previews + 1,
            "Play must commit the edited value and show exactly one preview.")

        beforeInvalid := FileRead(path)
        previews := app.PreviewCount
        for invalid in [["StarterSize", "0"], ["StarterDuration", "bad"], ["StarterLoop", "1234"]] {
            field := popup.Steppers[invalid[1]].Value
            field.Focus()
            field.Value := invalid[2]
            ControlSend("{Enter}", field)
            Sleep(50)
            AssertStarterMenu(FileRead(path) = beforeInvalid && app.PreviewCount = previews && popup.Visible,
                "Invalid input must neither save nor trigger the play button.")
        }
        ControlSend("{Escape}", repeating.Value)
        Sleep(75)
        AssertStarterMenu(!popup.Visible && !A_IsSuspended && FileRead(path) = beforeInvalid,
            "Escape must discard drafts and restore action shortcuts.")
        popup.Show(app.StartupGreetingButton)
        FileAppend("PASS: editable pixels, decimal seconds and hours, Enter/blur saving, partial input, validation, and Escape." Chr(10), "*")

        app.Store.SetStarterSettings(Map("StarterSize", 100, "StarterDuration", 1000, "StarterLoop", 0))
        popup.Refresh()
        AssertStarterMenu(!size.Less.Enabled && !duration.Less.Enabled && !repeating.Less.Enabled,
            "Minimum values must disable minus buttons.")
        beforeLimit := FileRead(path)
        previews := app.PreviewCount
        popup.Adjust("StarterSize", -1)
        popup.Adjust("StarterDuration", -1)
        popup.Adjust("StarterLoop", -1)
        AssertStarterMenu(FileRead(path) = beforeLimit && app.PreviewCount = previews,
            "Clicks at the lower limits must not write or preview.")
        app.Store.SetStarterSettings(Map("StarterSize", 999999999, "StarterDuration", 0xFFFFFFFF, "StarterLoop", 0xFFFFFFFF))
        popup.Refresh()
        AssertStarterMenu(!size.More.Enabled && !duration.More.Enabled && !repeating.More.Enabled,
            "Upper limits must disable plus buttons.")
        beforeLimit := FileRead(path)
        popup.Adjust("StarterSize", 1)
        popup.Adjust("StarterDuration", 1)
        popup.Adjust("StarterLoop", 1)
        AssertStarterMenu(FileRead(path) = beforeLimit, "Upper limits must not overflow or write invalid values.")
        FileAppend("PASS: lower and upper limits prevent invalid preferences and unnecessary writes." Chr(10), "*")

        app.Store.SetStarterSettings(Map("StarterSize", 600, "StarterDuration", 8000, "StarterLoop", 0))
        popup.Refresh()
        ClickStarter(size.More, app, "StarterSize", 700)
        beforeFailure := FileRead(path)
        beforeLabel := size.Value.Value
        app.Store.Path := path ".missing\config.ini"
        popup.Adjust("StarterSize", 1)
        AssertStarterMenu(app.LastError != "" && app.Starter.Size = 700 && FileRead(path) = beforeFailure
            && size.Value.Value = beforeLabel && InStr(popup.Note.Text, "Could not save"),
            "A failed save must retain the saved preferences and show an inline error.")
        app.Store.Path := path
        popup.Hide()
        popup.Show(app.StartupGreetingButton)
        AssertStarterMenu(size.Value.Value = "700" && popup.Settings["StarterPosition"] = "br",
            "Reopening must restore the saved values and selection.")
        size.Value.Focus()
        size.Value.Value := "725"
        SendMessage(0x0006, 0, 0, popup.Window.Hwnd)
        Sleep(50)
        AssertStarterMenu(!popup.Visible && !A_IsSuspended && app.Store.LoadStarterSettings()["StarterSize"] = 725,
            "Clicking outside must save valid drafts and restore action shortcuts.")
        popup.Show(app.StartupGreetingButton)
        beforeDismiss := FileRead(path)
        size.Value.Focus()
        size.Value.Value := "730"
        ControlSend("{Escape}", size.Value)
        Sleep(100)
        AssertStarterMenu(!popup.Visible && !A_IsSuspended && FileRead(path) = beforeDismiss,
            "Escape must dismiss the popup and discard unsaved input.")
        FileAppend("PASS: failed writes, saved-value reload, outside-click dismissal, and Escape." Chr(10), "*")
    }
} catch as err {
    FileAppend("FAIL: " err.Message " (line " err.Line ")" Chr(10), "**")
    exitCode := 1
} finally {
    if IsObject(app) {
        if IsObject(app.StarterMenu)
            app.StarterMenu.Destroy()
        app.Starter.Close()
        app.CustomDraw.Destroy()
        app.Window.Destroy()
        if DirExist(app.Startup.Folder) {
            app.Startup.SetEnabled(false)
            DirDelete(app.Startup.Folder)
        }
    }
    if FileExist(path)
        FileDelete(path)
}
ExitApp(exitCode)

AssertStarterMenu(condition, message) {
    if !condition
        throw Error(message)
}

StarterHeartColor(app) {
    dc := DllCall("GetDC", "Ptr", app.StartupGreetingButton.Hwnd, "Ptr")
    try {
        SendMessage(0x0138, dc, app.StartupGreetingButton.Hwnd, app.Window.Hwnd) ; WM_CTLCOLORSTATIC
        return DllCall("gdi32\GetTextColor", "Ptr", dc, "UInt")
    } finally {
        DllCall("ReleaseDC", "Ptr", app.StartupGreetingButton.Hwnd, "Ptr", dc)
    }
}

WaitStarterHeartColor(app, rgb) {
    WaitToolbarIconColor(app.StartupGreetingButton, rgb)
}

WaitToolbarIconColor(icon, rgb) {
    deadline := A_TickCount + 750
    while A_TickCount < deadline {
        if ToolbarIconHasColor(icon, GuiTheme.ColorRef(rgb))
            return
        Sleep(10)
    }
    throw Error("The displayed toolbar icon did not repaint to " Format("{:06X}", rgb) ".")
}

ToolbarIconHasColor(icon, color) {
    bounds := Buffer(16)
    DllCall("GetClientRect", "Ptr", icon.Hwnd, "Ptr", bounds)
    dc := DllCall("GetDC", "Ptr", icon.Hwnd, "Ptr")
    try {
        loop NumGet(bounds, 12, "Int") {
            y := A_Index - 1
            loop NumGet(bounds, 8, "Int") {
                if DllCall("gdi32\GetPixel", "Ptr", dc, "Int", A_Index - 1, "Int", y, "UInt") = color
                    return true
            }
        }
        return false
    } finally {
        DllCall("ReleaseDC", "Ptr", icon.Hwnd, "Ptr", dc)
    }
}

ClickStarter(button, app, key, expected) {
    previews := app.PreviewCount
    SendMessage(0x00F5, 0, 0, button.Hwnd)
    WaitStarterSetting(app, key, expected)
    AssertStarterMenu(app.PreviewCount = previews, "Changing " key " must save without previewing.")
}

TypeStarter(popup, app, key, text, expected) {
    previews := app.PreviewCount
    edit := popup.Steppers[key].Value
    edit.Focus()
    edit.Value := text
    ControlSend("{Enter}", edit)
    WaitStarterSetting(app, key, expected)
    AssertStarterMenu(popup.Visible && app.PreviewCount = previews, "Enter must save silently and leave options open.")
}

PreviewStarter(popup, app) {
    previews := app.PreviewCount
    SendMessage(0x00F5, 0, 0, popup.PreviewButton.Hwnd)
    deadline := A_TickCount + 2000
    while app.PreviewCount = previews && A_TickCount < deadline
        Sleep(25)
    AssertStarterMenu(app.PreviewCount = previews + 1 && app.Starter.Window && popup.Visible,
        "Only the play button should preview the message while leaving options open.")
}

WaitStarterSetting(app, key, expected) {
    deadline := A_TickCount + 2000
    while app.Store.LoadStarterSettings()[key] != expected && A_TickCount < deadline
        Sleep(25)
    AssertStarterMenu(app.Store.LoadStarterSettings()[key] = expected, "The button must auto-save " key ". " app.LastError)
}

class StarterMenuHarness extends HotkApp {
    __New(path, project) {
        keys := HotkeySpec.Defaults(ReadBuildMetadata(project "\app.ini", "DefaultKey"))
        defaults := Map("StarterAuto", false, "StarterDuration", 8000, "StarterPosition", "center", "StarterSize", 600,
            "StarterBg", project "\assets\starter.png")
        this.Store := ConfigStore(path, keys, defaults)
        this.Starter := StartupGreeting(defaults, ObjBindMethod(this, "ShowTodayMessage", true))
        this.StarterMenu := 0
        this.StartupMessages := ["Coffee first, world domination later"]
        this.Window := Gui("+AlwaysOnTop", "Starter popup test")
        this.Window.BackColor := "FFF8FB"
        this.Window.Opt("+0x2000000")
        this.CustomDraw := GuiCustomDraw(this.Window)
        this.CustomDraw.SetBackground("", 240, 80, this.Window.BackColor)
        this.Window.SetFont("s10 c344054", "Segoe UI")
        this.Startup := StartupManager(project "\main.ahk", false, A_AhkPath, path ".startup")
        this.StartupButton := this.Window.AddText("x30 y20 w24 h24 Center +0x200 BackgroundF6EFF7", Chr(0xE7E8))
        this.StartupButton.OnEvent("Click", ObjBindMethod(this, "ToggleStartup"))
        this.ShowOnStart := false
        this.ShowOnStartButton := this.Window.AddText("x60 y20 w24 h24 Center +0x200 BackgroundF6EFF7", Chr(0xE890))
        this.ShowOnStartButton.OnEvent("Click", ObjBindMethod(this, "ToggleShowOnStart"))
        this.StartupGreetingButton := this.Window.AddText("x90 y20 w24 h24 Center +0x200 BackgroundF6EFF7", Chr(0x2665))
        this.StartupGreetingButton.OnEvent("Click", ObjBindMethod(this, "ToggleStartupGreeting"))
        this.Capturing := false
        this.RefreshStartupButton()
        this.RefreshShowOnStartButton()
        this.RefreshStartupGreetingButton()
        this.PreviewCount := 0
        this.LastError := ""
    }

    SetSuccess(message) {
        this.LastError := ""
    }

    SetStatus(message, isError := false, details := "", *) {
        this.LastError := isError ? details : ""
    }

    ShowTodayMessage(repeating := false) {
        this.PreviewCount += 1
        super.ShowTodayMessage(repeating)
    }
}
