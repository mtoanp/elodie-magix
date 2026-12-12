#Requires AutoHotkey v2.0

class HotkeySpec {
    static Actions := ["PreviousDesktop", "NextDesktop", "NextMonitor", "SwapMonitors", "ToggleAllDesktops",
        "ToggleSecondScreen"]
    static Labels := Map("NextDesktop", "Next Desktop",
        "PreviousDesktop", "Prev Desktop", "NextMonitor", "Switch Monitor",
        "SwapMonitors", "Swap Monitors", "ToggleAllDesktops", "Pin Window",
        "ToggleSecondScreen", "Second Screen")

    static Defaults(settings) {
        defaults := Map()
        for action in this.Actions
            defaults[action] := settings.Get(action, "")
        return defaults
    }

    static EnabledDefaults() {
        return Map("NextDesktop", true, "PreviousDesktop", true, "NextMonitor", true,
            "SwapMonitors", true, "ToggleAllDesktops", true, "ToggleSecondScreen", true)
    }

    ; Use one representation for aliases, modifier order and physical key identity.
    static Normalize(value) {
        value := Trim(value)
        if value = ""
            return ""
        if !RegExMatch(value, "^([\^!+#]*)([a-zA-Z0-9]+)$", &match)
            throw ValueError("Use a modifier combination and one keyboard key.")

        modifiers := ""
        for symbol in ["^", "!", "+", "#"] {
            if InStr(match[1], symbol)
                modifiers .= symbol
        }

        key := match[2]
        sc := GetKeySC(key)
        vk := GetKeyVK(key)
        if !vk || vk < 8 || vk = 0x10 || vk = 0x11 || vk = 0x12
            || vk = 0x5B || vk = 0x5C || (vk >= 0xA0 && vk <= 0xA5)
            throw ValueError("Choose a keyboard key, rather than a modifier or mouse button.")
        if RegExMatch(key, "i)^sc([0-9a-f]+)$", &code)
            && (Integer("0x" code[1]) < 1 || Integer("0x" code[1]) > 0x1FF)
            throw ValueError("The scan code is outside the supported keyboard range.")
        if !InStr(modifiers, "^") && !InStr(modifiers, "!") && !InStr(modifiers, "#")
            && !(vk >= 0x70 && vk <= 0x87)
            throw ValueError("Include Ctrl, Alt or Win, or use a function key.")

        return modifiers . (sc ? Format("sc{:03X}", sc) : Format("vk{:02X}", vk))
    }

    static ValidateOne(value) {
        normalized := this.Normalize(value)
        if normalized = ""
            return ""
        ; Keep the GUI accessible and do not intercept common shell/task shortcuts.
        for reserved in ["!sc029", "^sc029", "#^Right", "#^Left", "#^d", "#^F4",
            "^!Delete", "^Escape", "^+Escape", "!Tab", "!+Tab", "!Escape",
            "!+Escape", "!F4", "#l", "#Tab", "#d", "#e", "#r", "#Space"] {
            if normalized = this.Normalize(reserved)
                throw ValueError("This combination is reserved for Windows or the GUI toggle.")
        }
        return normalized
    }

    static Validate(values, enabled := 0) {
        result := Map()
        seen := Map()
        for action in this.Actions {
            try key := this.ValidateOne(values[action])
            catch as err
                throw ValueError(this.Labels[action] ": " err.Message)
            active := !IsObject(enabled) || enabled[action]
            if active && key != "" && seen.Has(key)
                throw ValueError(this.Labels[action] " duplicates " this.Labels[seen[key]] ".")
            if active && key != ""
                seen[key] := action
            result[action] := key
        }
        return result
    }

    static ActiveValues(values, enabled) {
        active := values.Clone()
        for action in this.Actions {
            if !enabled[action]
                active[action] := ""
        }
        return active
    }

    static Display(value) {
        if value = ""
            return ""
        try normalized := this.Normalize(value)
        catch
            return value
        RegExMatch(normalized, "^([\^!+#]*)(.+)$", &match)
        text := ""
        for index, label in ["Ctrl", "Alt", "Shift", "Win"] {
            symbol := SubStr("^!+#", index, 1)
            if InStr(match[1], symbol)
                text .= label " + "
        }
        ; Label the physical number row as 1-0 without changing its scan codes.
        sc := GetKeySC(match[2])
        if sc >= 0x002 && sc <= 0x00B
            name := Mod(sc - 1, 10)
        else
            name := GetKeyName(match[2])
        return text . (StrLen(name) = 1 ? StrUpper(name) : name)
    }

    static ModifiersDown() {
        return (GetKeyState("Ctrl", "P") ? "^" : "")
            . (GetKeyState("Alt", "P") ? "!" : "")
            . (GetKeyState("Shift", "P") ? "+" : "")
            . ((GetKeyState("LWin", "P") || GetKeyState("RWin", "P")) ? "#" : "")
    }

    static IsModifier(vk) {
        return vk = 0x10 || vk = 0x11 || vk = 0x12 || vk = 0x5B || vk = 0x5C
            || (vk >= 0xA0 && vk <= 0xA5)
    }

    ; RegisterHotKey detects combinations already registered by Windows/other apps.
    ; Hook-based shortcuts in other utilities cannot be discovered by this API.
    static CheckAvailability(values) {
        registered := []
        try {
            for index, action in this.Actions {
                key := values[action]
                if key = ""
                    continue
                RegExMatch(key, "^([\^!+#]*)(.+)$", &match)
                modifiers := (InStr(match[1], "!") ? 1 : 0)
                    | (InStr(match[1], "^") ? 2 : 0)
                    | (InStr(match[1], "+") ? 4 : 0)
                    | (InStr(match[1], "#") ? 8 : 0)
                id := 0x6000 + index
                if !DllCall("RegisterHotKey", "Ptr", A_ScriptHwnd, "Int", id,
                    "UInt", modifiers | 0x4000, "UInt", GetKeyVK(match[2]), "Int")
                    throw Error(this.Labels[action] ": " this.Display(key)
                        " is unavailable or already registered by Windows or another application.")
                registered.Push(id)
            }
        } finally {
            for id in registered
                DllCall("UnregisterHotKey", "Ptr", A_ScriptHwnd, "Int", id)
        }
    }
}

class HotkeyBindings {
    __New(callbacks) {
        this.Callbacks := callbacks
        this.Current := Map()
        for action in HotkeySpec.Actions
            this.Current[action] := ""
    }

    ; Disable the entire old set before rebinding, so swaps and cleared keys work.
    Replace(values) {
        previous := this.Current.Clone()
        try {
            this.Disable(previous)
            for action in HotkeySpec.Actions {
                if values[action] != ""
                    Hotkey("$" values[action], this.Callbacks[action], "On I1 T1 S0")
            }
            this.Current := values.Clone()
        } catch as err {
            this.Disable(values)
            for action in HotkeySpec.Actions {
                if previous[action] != ""
                    Hotkey("$" previous[action], this.Callbacks[action], "On I1 T1 S0")
            }
            throw err
        }
    }

    Disable(values) {
        for action, key in values {
            if key != "" {
                try Hotkey("$" key, "Off")
            }
        }
    }
}

class ConfigStore {
    __New(path, defaultKeys) {
        this.Path := path
        this.DefaultKeys := defaultKeys
    }

    Load() {
        values := this.DefaultKeys.Clone()
        if FileExist(this.Path) {
            for action in HotkeySpec.Actions
                values[action] := IniRead(this.Path, "Hotkeys", action, values[action])
        }
        return values
    }

    LoadMonitorDirection() {
        direction := FileExist(this.Path) ? IniRead(this.Path, "Monitor", "Direction", "Next") : "Next"
        if direction = "Next"
            return 1
        if direction = "Previous"
            return -1
        throw ValueError("Monitor direction must be Next or Previous.")
    }

    LoadEnabled() {
        enabled := HotkeySpec.EnabledDefaults()
        if FileExist(this.Path) {
            for action in HotkeySpec.Actions {
                value := IniRead(this.Path, "Enabled", action, "1")
                if value != "0" && value != "1"
                    throw ValueError(HotkeySpec.Labels[action] ": enabled must be 0 or 1.")
                enabled[action] := value = "1"
            }
        }
        return enabled
    }

    LoadShowOnStart() {
        return this.LoadInterfaceFlag("ShowOnStart", "1")
    }

    LoadShowGreetingOnStart() {
        return this.LoadInterfaceFlag("ShowGreetingOnStart", "0")
    }

    LoadInterfaceFlag(key, fallback) {
        value := FileExist(this.Path) ? IniRead(this.Path, "Interface", key, fallback) : fallback
        if value != "0" && value != "1"
            throw ValueError(key " must be 0 or 1.")
        return value = "1"
    }

    SetShowOnStart(enabled) {
        ; Read saved settings so a toolbar click cannot commit pending hotkey edits.
        this.Save(this.Load(), this.LoadMonitorDirection(), this.LoadEnabled(), enabled)
    }

    SetShowGreetingOnStart(enabled) {
        this.Save(this.Load(), this.LoadMonitorDirection(), this.LoadEnabled(), , enabled)
    }

    Save(values, monitorDirection := 1, enabled := 0, showOnStart := unset, showGreetingOnStart := unset) {
        if monitorDirection != 1 && monitorDirection != -1
            throw ValueError("Monitor direction must be 1 (next) or -1 (previous).")
        if !IsSet(showOnStart)
            showOnStart := this.LoadShowOnStart()
        if showOnStart != 0 && showOnStart != 1
            throw ValueError("ShowOnStart must be 0 or 1.")
        if !IsSet(showGreetingOnStart)
            showGreetingOnStart := this.LoadShowGreetingOnStart()
        if showGreetingOnStart != 0 && showGreetingOnStart != 1
            throw ValueError("ShowGreetingOnStart must be 0 or 1.")
        text := "[Hotkeys]`r`n"
        for action in HotkeySpec.Actions
            text .= action "=" values[action] "`r`n"
        text .= "`r`n[Enabled]`r`n"
        for action in HotkeySpec.Actions
            text .= action "=" (!IsObject(enabled) || enabled[action] ? "1" : "0") "`r`n"
        text .= "`r`n[Monitor]`r`nDirection=" (monitorDirection = 1 ? "Next" : "Previous") "`r`n"
        text .= "`r`n[Interface]`r`nShowOnStart=" (showOnStart ? "1" : "0") "`r`n"
        text .= "ShowGreetingOnStart=" (showGreetingOnStart ? "1" : "0") "`r`n"
        temporaryPath := this.Path "." DllCall("GetCurrentProcessId", "UInt") ".tmp"
        try {
            stream := FileOpen(temporaryPath, "w", "UTF-8-RAW")
            try {
                if stream.Write(text) != StrPut(text, "UTF-8") - 1
                    throw Error("Could not write the complete configuration.")
                if !DllCall("FlushFileBuffers", "Ptr", stream.Handle, "Int")
                    throw OSError(A_LastError, "Writing config.ini")
            } finally {
                stream.Close()
            }
            ; Rename only after the complete file has been written successfully.
            if !DllCall("MoveFileExW", "Str", temporaryPath, "Str", this.Path, "UInt", 0x9, "Int")
                throw OSError(A_LastError, "Saving config.ini")
        } finally {
            if FileExist(temporaryPath)
                FileDelete(temporaryPath)
        }
    }
}
