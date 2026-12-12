#Requires AutoHotkey v2.0

class HotkeySpec {
    static BuiltInActions := ["PreviousDesktop", "NextDesktop", "NextMonitor", "SwapMonitors",
        "ToggleAllDesktops", "ToggleSecondScreen"]
    static Labels := Map("NextDesktop", "Next Desktop",
        "PreviousDesktop", "Prev Desktop", "NextMonitor", "Switch Monitor",
        "SwapMonitors", "Swap Monitors", "ToggleAllDesktops", "Pin Window",
        "ToggleSecondScreen", "Second Screen", "Mapping1", "Mapping 1", "Mapping2", "Mapping 2")
    static MappingOutputs := Map("Mapping1", "Mapping1Output", "Mapping2", "Mapping2Output")
    static SequenceTimeout := 1500
    static ModifierSymbols := Map(0x10, "+", 0x11, "^", 0x12, "!", 0x5B, "#", 0x5C, "#",
        0xA0, "+", 0xA1, "+", 0xA2, "^", 0xA3, "^", 0xA4, "!", 0xA5, "!")

    static __New() {
        this.Actions := this.BuiltInActions.Clone()
        for action in this.MappingOutputs
            this.Actions.Push(action)
    }

    static Defaults(settings) {
        defaults := Map()
        for action in this.Actions
            defaults[action] := settings.Get(action, "")
        for , output in this.MappingOutputs
            defaults[output] := ""
        return defaults
    }

    static EnabledDefaults() {
        enabled := Map()
        for action in this.Actions
            enabled[action] := !this.MappingOutputs.Has(action)
        return enabled
    }

    ; Use one representation for aliases, modifier order and physical key identity.
    static Normalize(value, allowPlainKey := false) {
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
        if !vk || vk < 8 || this.IsModifier(vk)
            throw ValueError("Choose a keyboard key, rather than a modifier or mouse button.")
        if RegExMatch(key, "i)^sc([0-9a-f]+)$", &code)
            && (Integer("0x" code[1]) < 1 || Integer("0x" code[1]) > 0x1FF)
            throw ValueError("The scan code is outside the supported keyboard range.")
        if !allowPlainKey && !InStr(modifiers, "^") && !InStr(modifiers, "!") && !InStr(modifiers, "#")
            && !(vk >= 0x70 && vk <= 0x87)
            throw ValueError("Include Ctrl, Alt or Win, or use a function key.")

        return modifiers . (sc ? Format("sc{:03X}", sc) : Format("vk{:02X}", vk))
    }

    static ValidateOne(value, allowPlainKey := false) {
        normalized := this.Normalize(value, allowPlainKey)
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

    static NormalizeMapping(value, isTrigger := false) {
        value := Trim(value, " `t")
        if value = ""
            return ""
        strokes := StrSplit(RegExReplace(value, "[ `t]+", " "), " ")
        if strokes.Length > 2
            throw ValueError("Use one or two key combinations.")
        for index, stroke in strokes
            strokes[index] := isTrigger ? this.ValidateOne(stroke, true) : this.Normalize(stroke, true)
        return strokes.Length = 1 ? strokes[1] : strokes[1] " " strokes[2]
    }

    static ValidateTrigger(value, isMapping := false) {
        return isMapping ? this.NormalizeMapping(value, true) : this.ValidateOne(value)
    }

    static TriggersConflict(left, right) {
        return left != "" && right != ""
            && (left = right || InStr(left, right " ") = 1 || InStr(right, left " ") = 1)
    }

    static Validate(values, enabled := 0) {
        if !IsObject(enabled)
            enabled := this.EnabledDefaults()
        result := Map()
        seen := Map()
        for action in this.Actions {
            try key := this.ValidateTrigger(values[action], this.MappingOutputs.Has(action))
            catch as err
                throw ValueError(this.Labels[action] ": " err.Message)
            if enabled[action] && key != "" {
                for other, existing in seen {
                    if this.TriggersConflict(key, existing)
                        throw ValueError(this.Labels[action] " conflicts with " this.Labels[other] ".")
                }
                seen[action] := key
            }
            result[action] := key
        }
        for action, output in this.MappingOutputs {
            try result[output] := this.NormalizeMapping(values[output])
            catch as err
                throw ValueError(this.Labels[action] " action key: " err.Message)
        }
        return result
    }

    static ActiveValues(values, enabled) {
        active := values.Clone()
        for action in this.Actions {
            if !enabled[action]
                active[action] := ""
        }
        for action, output in this.MappingOutputs {
            if active[output] = ""
                active[action] := ""
        }
        return active
    }

    static Display(value) {
        if value = ""
            return ""
        try normalized := this.NormalizeMapping(value)
        catch
            return value
        strokes := StrSplit(normalized, " ")
        return strokes.Length = 1 ? this.DisplayStroke(strokes[1], " + ")
            : this.DisplayStroke(strokes[1], "+") ", " this.DisplayStroke(strokes[2], "+")
    }

    static DisplayStroke(stroke, separator) {
        RegExMatch(stroke, "^([\^!+#]*)(.+)$", &match)
        text := ""
        for index, label in ["Ctrl", "Alt", "Shift", "Win"] {
            symbol := SubStr("^!+#", index, 1)
            if InStr(match[1], symbol)
                text .= label separator
        }
        ; Label the physical number row as 1-0 without changing its scan codes.
        sc := GetKeySC(match[2])
        if sc >= 0x002 && sc <= 0x00B
            name := Mod(sc - 1, 10)
        else
            name := GetKeyName(match[2])
        return text . (StrLen(name) = 1 ? StrUpper(name) : name)
    }

    static ModifiersDown(pressed) {
        modifiers := ""
        for , vk in pressed {
            if this.IsModifier(vk)
                modifiers .= this.ModifierSymbols[vk]
        }
        return modifiers
    }

    static IsModifier(vk) {
        return this.ModifierSymbols.Has(vk)
    }

    ; RegisterHotKey detects combinations already registered by Windows/other apps.
    ; Hook-based shortcuts in other utilities cannot be discovered by this API.
    static CheckAvailability(values) {
        registered := Map()
        try {
            for index, action in this.Actions {
                if values[action] = ""
                    continue
                key := StrSplit(values[action], " ")[1]
                if registered.Has(key)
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
                registered[key] := id
            }
        } finally {
            for , id in registered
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
        this.Chord := 0
        this.PressedPrefix := ""
        this.ChordCondition := ObjBindMethod(this, "CanCompleteChord")
        this.Plan := this.BuildPlan(this.Current)
    }

    ; Disable the entire old set before rebinding, so swaps and cleared keys work.
    Replace(values) {
        previous := this.Plan
        plan := this.BuildPlan(values)
        previousCritical := A_IsCritical
        Critical(true)
        try {
            this.CancelChord()
            this.Configure(previous, false)
            this.Plan := plan
            this.Configure(plan, true)
            this.Current := values.Clone()
        } catch as err {
            this.Configure(plan, false)
            this.Plan := previous
            this.Configure(previous, true)
            throw err
        } finally {
            Critical(previousCritical)
        }
    }

    BuildPlan(values) {
        plan := {Global: Map(), Prefixes: Map(), Suffixes: Map()}
        for action in HotkeySpec.Actions {
            key := values[action]
            if key = ""
                continue
            output := HotkeySpec.MappingOutputs.Get(action, "")
            strokes := StrSplit(key, " ")
            if strokes.Length = 2 {
                prefix := strokes[1]
                suffix := strokes[2]
                if !plan.Prefixes.Has(prefix) {
                    plan.Prefixes[prefix] := Map()
                    plan.Global["$" prefix] := ObjBindMethod(this, "PressPrefix", prefix)
                    plan.Global["$" prefix " Up"] := ObjBindMethod(this, "StartChord", prefix)
                }
                plan.Prefixes[prefix][suffix] := values[output]
                plan.Suffixes["$" suffix] := ObjBindMethod(this, "CompleteChord", suffix)
            } else {
                callback := output = "" ? this.Callbacks[action]
                    : ObjBindMethod(this, "SendMapping", key, values[output])
                plan.Global["$" key] := ObjBindMethod(this, "RunAction", callback)
            }
        }
        return plan
    }

    Configure(plan, enabled) {
        for key, callback in plan.Global
            this.SetHotkey(key, callback, enabled)
        HotIf(this.ChordCondition)
        try {
            for key, callback in plan.Suffixes
                this.SetHotkey(key, callback, enabled)
        } finally {
            HotIf()
        }
    }

    SetHotkey(key, callback, enabled) {
        if enabled
            Hotkey(key, callback, "On I1 T1 S0")
        else
            try Hotkey(key, "Off")
    }

    RunAction(callback, hotkeyName) {
        this.CancelChord()
        callback.Call(hotkeyName)
    }

    PressPrefix(prefix, *) {
        this.CancelChord()
        this.PressedPrefix := prefix
    }

    StartChord(prefix, *) {
        if this.PressedPrefix != prefix || !this.Plan.Prefixes.Has(prefix)
            return
        this.CancelChord()
        ; The conditional hotkey consumes a matching second stroke. Any other
        ; non-modifier key reaches the visible input hook and ends the sequence.
        hook := InputHook("L0 V I1 T" (HotkeySpec.SequenceTimeout / 1000))
        hook.KeyOpt("{All}", "E")
        hook.KeyOpt("{LControl}{RControl}{LAlt}{RAlt}{LShift}{RShift}{LWin}{RWin}", "-E")
        this.Chord := {Hook: hook, Window: DllCall("GetForegroundWindow", "Ptr"),
            Outputs: this.Plan.Prefixes[prefix], Consumed: ""}
        hook.Start()
    }

    CanCompleteChord(hotkeyName) {
        chord := this.Chord
        if !IsObject(chord)
            return false
        suffix := SubStr(hotkeyName, 2)
        if chord.Consumed != ""
            return chord.Consumed = suffix
        return chord.Hook.InProgress && chord.Outputs.Has(suffix)
            && chord.Window = DllCall("GetForegroundWindow", "Ptr")
    }

    CompleteChord(suffix, *) {
        if !this.CanCompleteChord("$" suffix)
            return
        chord := this.Chord
        chord.Consumed := suffix
        chord.Hook.Stop()
        try this.SendMapping(suffix, chord.Outputs[suffix])
        finally {
            if this.Chord = chord
                this.CancelChord()
        }
    }

    CancelChord(*) {
        chord := this.Chord
        this.Chord := 0
        this.PressedPrefix := ""
        if IsObject(chord)
            chord.Hook.Stop()
    }

    SendMapping(trigger, output, *) {
        SendLevel(0) ; Output must not trigger the app's own hotkeys.
        for stroke in StrSplit(output, " ") {
            RegExMatch(stroke, "^([\^!+#]*)(.+)$", &match)
            SendEvent(match[1] "{" match[2] "}")
        }
        KeyWait(RegExReplace(trigger, "^[\^!+#]+"))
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
            for action, output in HotkeySpec.MappingOutputs
                values[output] := IniRead(this.Path, "MappingActions", action, values[output])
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
                fallback := enabled[action] ? "1" : "0"
                value := IniRead(this.Path, "Enabled", action, fallback)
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
        if !IsObject(enabled)
            enabled := HotkeySpec.EnabledDefaults()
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
        text .= "`r`n[MappingActions]`r`n"
        for action, output in HotkeySpec.MappingOutputs
            text .= action "=" values[output] "`r`n"
        text .= "`r`n[Enabled]`r`n"
        for action in HotkeySpec.Actions
            text .= action "=" (enabled[action] ? "1" : "0") "`r`n"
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
