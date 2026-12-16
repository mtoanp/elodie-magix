#Requires AutoHotkey v2.0
#Include ..\main.ahk

path := A_Temp "\Magix-starter-" DllCall("GetCurrentProcessId", "UInt") "-" A_TickCount ".ini"
greeting := 0
exitCode := 0
try {
    defaults := Map("StarterDuration", 12345, "StarterPosition", "tr", "StarterSize", 480)
    keys := HotkeySpec.Defaults(Map())
    store := ConfigStore(path, keys, defaults)
    AssertStarter(!store.HasStarterSettings(), "A new config must need starter preferences.")
    AssertStarterSettings(store.LoadStarterSettings(), 12345, "tr", 480)
    AssertStarter(store.LoadStarterSettings()["StarterAuto"], "New configs must enable StarterAuto by default.")

    values := keys.Clone()
    enabled := HotkeySpec.EnabledDefaults()
    HotkeySpec.AppendMapping(values, enabled, "^!F20", "^c")
    store.Save(values, -1, enabled, false, Map("Desktop", false, "Custom", true, "Tool", false))
    AssertStarter(store.HasStarterSettings(), "Saving must seed every starter preference.")
    AssertStarter(IniRead(path, "Starter", "StarterAuto") = "true"
        && IniRead(path, "Starter", "StarterLoop") = "0", "Starter defaults must be persisted under the new keys.")
    AssertStarter(IniRead(path, "Starter", "StarterBg", "missing") = "missing",
        "The background must remain an app setting.")
    AssertStarter(IniRead(path, "Starter", "StarterDuration") = "12345",
        "The supplied app defaults must be written to config.ini.")

    IniDelete(path, "Starter")
    IniWrite("0", path, "Interface", "ShowGreetingOnStart")
    IniWrite(3500, path, "Starter", "Loop")
    AssertStarter(!store.HasStarterSettings(), "An older config must need migration.")
    AssertStarter(!store.LoadStarterSettings()["StarterAuto"] && store.LoadStarterSettings()["StarterLoop"] = 3500,
        "Legacy startup and loop preferences must override app defaults when the new keys are missing.")
    saved := store.Load()
    store.Save(saved.Values, store.LoadMonitorDirection(), saved.Enabled)
    AssertStarterSettings(store.LoadStarterSettings(), 12345, "tr", 480)
    AssertStarter(store.Load().Values[1] = "^!F20" && store.Load().Values[HotkeySpec.MappingOutput(1)] = "^c",
        "Migration must preserve custom mappings.")
    AssertStarter(store.LoadMonitorDirection() = -1 && !store.LoadShowOnStart() && !store.LoadStarterSettings()["StarterAuto"]
        && !store.LoadSectionExpanded("Desktop") && !store.LoadSectionExpanded("Tool"),
        "Migration must preserve monitor and interface settings.")
    AssertStarter(IniRead(path, "Starter", "StarterAuto") = "false"
        && IniRead(path, "Starter", "StarterLoop") = "3500"
        && IniRead(path, "Starter", "Loop", "missing") = "missing"
        && IniRead(path, "Interface", "ShowGreetingOnStart", "missing") = "missing",
        "Migration must write only the new starter keys.")
    FileAppend("PASS: new and existing configs inherit and save app defaults without losing settings.`n", "*")

    IniWrite("true", path, "Starter", "StarterAuto")
    IniWrite(9000, path, "Starter", "StarterLoop")
    IniWrite("0", path, "Interface", "ShowGreetingOnStart")
    IniWrite(3500, path, "Starter", "Loop")
    AssertStarter(store.LoadStarterSettings()["StarterAuto"] && store.LoadStarterSettings()["StarterLoop"] = 9000,
        "The new keys must take priority over conflicting legacy preferences.")
    store.SetStarterSettings(Map("StarterDuration", 9000, "StarterPosition", "bl", "StarterSize", 320))
    store.SetShowOnStart(true)
    store.SetStarterSettings(Map("StarterAuto", false, "StarterLoop", 0))
    store.SetSectionExpanded("Desktop", true)
    saved := store.Load()
    store.Save(saved.Values, store.LoadMonitorDirection(), saved.Enabled)
    AssertStarterSettings(store.LoadStarterSettings(), 9000, "bl", 320)
    AssertStarter(store.Load().Values[1] = "^!F20", "Starter updates must preserve custom mappings.")
    store.SetStarterSettings(Map("StarterPosition", " TR "))
    AssertStarterSettings(store.LoadStarterSettings(), 9000, "tr", 320)
    AssertStarter(!store.LoadStarterSettings()["StarterAuto"] && store.LoadStarterSettings()["StarterLoop"] = 0
        && store.HasStarterSettings(), "All save paths must preserve StarterAuto and StarterLoop and remove legacy keys.")
    FileAppend("PASS: starter updates and all config save paths preserve saved preferences.`n", "*")

    updatedDefaults := Map("StarterAuto", true, "StarterLoop", 1000,
        "StarterDuration", 15000, "StarterPosition", "center", "StarterSize", 600)
    store := ConfigStore(path, keys, updatedDefaults)
    AssertStarterSettings(store.LoadStarterSettings(), 9000, "tr", 320)
    AssertStarter(!store.LoadStarterSettings()["StarterAuto"] && store.LoadStarterSettings()["StarterLoop"] = 0,
        "Saved starter flags must override later app defaults.")
    IniDelete(path, "Starter", "StarterDuration")
    AssertStarter(!store.HasStarterSettings(), "A partial section must need its missing defaults saved.")
    AssertStarterSettings(store.LoadStarterSettings(), 15000, "tr", 320)
    saved := store.Load()
    store.Save(saved.Values, store.LoadMonitorDirection(), saved.Enabled)
    AssertStarter(IniRead(path, "Starter", "StarterDuration") = "15000", "Missing defaults must be persisted.")

    for duration in ["0", "-1", "4294967296", "999999999999999999999999", "bad"] {
        IniWrite(duration, path, "Starter", "StarterDuration")
        AssertStarter(store.LoadStarterSettings()["StarterDuration"] = 15000,
            "Invalid duration must use the app default: " duration)
    }
    IniWrite("unknown", path, "Starter", "StarterPosition")
    for size in ["0", "-1", "1.5", "bad", "400x400", "320x240", "999999999999999999999999"] {
        IniWrite(size, path, "Starter", "StarterSize")
        AssertStarterSettings(store.LoadStarterSettings(), 15000, "center", 600)
        AssertStarter(!store.HasStarterSettings(), "Invalid or obsolete formats must be replaced on startup.")
    }
    saved := store.Load()
    store.Save(saved.Values, store.LoadMonitorDirection(), saved.Enabled)
    AssertStarter(IniRead(path, "Starter", "StarterSize") = "600" && store.HasStarterSettings(),
        "The saved size must use the single-number format.")
    FileAppend("PASS: saved overrides, partial sections, and invalid-value defaults.`n", "*")

    for automatic in [["true", true], ["false", false], ["1", true], ["0", false],
        [" TRUE " Chr(59) " enabled", true], [" False " Chr(59) " disabled", false], ["bad", true], ["2", true], ["", true]] {
        IniWrite(automatic[1], path, "Starter", "StarterAuto")
        AssertStarter(store.LoadStarterSettings()["StarterAuto"] = automatic[2],
            "StarterAuto must accept booleans and numeric flags, with invalid input using the app default.")
    }
    store.SetStarterSettings(Map("StarterAuto", false))
    FileAppend("PASS: starter key migration, canonical precedence, saved flags, and boolean validation.`n", "*")

    SplitPath(A_ScriptDir, , &project)
    appDefaults := ReadBuildMetadata(project "\app.ini", "Starter")
    background := ResolveStarterBackground(appDefaults, project)
    AssertStarter(background = project "\assets\starter.png" && FileExist(background),
        "StarterBg must resolve to assets\starter.png.")
    LoadCompilerStarterBackground()
    AssertStarter(U_StarterBg = EscapeDirectiveValue(background),
        "The compiler must import the StarterBg asset.")
    appDefaults["StarterBg"] := background
    greeting := StartupGreeting(appDefaults)
    host := {Store: store, Starter: greeting, StarterMenu: 0,
        StartupMessages: ["Coffee first, world domination later"], RefreshStartupGreetingButton: (*) => 0}
    MonitorGetWorkArea(MonitorGetPrimary(), &left, &top, &right, &bottom)
    for position in ["center", "br", "bl", "topl", "tr"] {
        store.SetStarterSettings(Map("StarterDuration", 7000, "StarterPosition", position, "StarterSize", 320))
        HotkApp.Prototype.ShowTodayMessage.Call(host)
        WinGetPos(&x, &y, &width, &height, greeting.Window.Hwnd)
        AssertStarter(width = 320 && height = 320 && greeting.Duration = 7000,
            "Each message must reload its saved dimensions and duration.")
        switch position {
            case "br":
                AssertStarter(x + width = right && y + height = bottom, "Bottom-right placement failed.")
            case "bl":
                AssertStarter(x = left && y + height = bottom, "Bottom-left placement failed.")
            case "topl":
                AssertStarter(x = left && y = top, "Top-left placement failed.")
            case "tr":
                AssertStarter(x + width = right && y = top, "Top-right placement failed.")
            default:
                AssertStarter(Abs((x - left) - (right - x - width)) <= 1
                    && Abs((y - top) - (bottom - y - height)) <= 1, "Center placement failed.")
        }
        greeting.Close()
    }
    store.SetStarterSettings(Map("StarterSize", 100000))
    HotkApp.Prototype.ShowTodayMessage.Call(host)
    WinGetPos(&x, &y, &width, &height, greeting.Window.Hwnd)
    AssertStarter(width = height && width = Min(right - left, bottom - top)
        && x >= left && y >= top && x + width <= right && y + height <= bottom,
        "Oversized windows must remain square and fit the work area.")
    greeting.Close()
    store.SetStarterSettings(Map("StarterDuration", 80, "StarterSize", 360))
    HotkApp.Prototype.ShowTodayMessage.Call(host)
    WinGetPos(, , &width, &height, greeting.Window.Hwnd)
    AssertStarter(width = 360 && height = 360, "Size changes must apply to the existing greeting object.")
    Sleep(200)
    AssertStarter(!greeting.Window, "The saved duration must control automatic closing.")
    FileAppend("PASS: StarterBg import, live reload, all positions, resizing, and duration timer.`n", "*")
} catch as err {
    FileAppend("FAIL: " err.Message " (line " err.Line ")`n", "**")
    exitCode := 1
} finally {
    if IsObject(greeting)
        greeting.Close()
    if FileExist(path)
        FileDelete(path)
}
ExitApp(exitCode)

AssertStarter(condition, message) {
    if !condition
        throw Error(message)
}

AssertStarterSettings(settings, duration, position, size) {
    AssertStarter(settings["StarterDuration"] = duration && settings["StarterPosition"] = position
        && settings["StarterSize"] = size, "Unexpected starter preferences.")
}
