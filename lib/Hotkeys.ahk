#Requires AutoHotkey v2.0

class HotkeySpec {
    static BuiltInActions := ["PreviousDesktop", "NextDesktop", "NextMonitor", "SwapMonitors",
        "ToggleAllDesktops", "ToggleSecondScreen", "RestartSnippingTool"]
    static Labels := Map("NextDesktop", "Next Desktop",
        "PreviousDesktop", "Prev Desktop", "NextMonitor", "Switch Monitor",
        "SwapMonitors", "Swap Monitors", "ToggleAllDesktops", "Pin Window",
        "ToggleSecondScreen", "Second Screen", "RestartSnippingTool", "Restart Snipping Tool")
    static SequenceTimeout := 1500
    static ModifierSymbols := Map(0x10, "+", 0x11, "^", 0x12, "!", 0x5B, "#", 0x5C, "#",
        0xA0, "+", 0xA1, "+", 0xA2, "^", 0xA3, "^", 0xA4, "!", 0xA5, "!")

    static Defaults(settings) {
        defaults := Map()
        for action in this.BuiltInActions
            defaults[action] := settings.Get(action, "")
        return defaults
    }

    static EnabledDefaults() {
        enabled := Map()
        for action in this.BuiltInActions
            enabled[action] := true
        return enabled
    }

    ; Custom triggers use their 1-based row index as the action key.
    static MappingOutput(action) {
        return action is Integer ? "Mapping" action "Output" : ""
    }

    static Label(action) {
        return this.Labels.Get(action, "Mapping " action)
    }

    static AppendMapping(values, enabled, trigger := "", output := "", isEnabled := true) {
        action := enabled.Count - this.BuiltInActions.Length + 1
        values[action] := trigger
        values[this.MappingOutput(action)] := output
        enabled[action] := isEnabled
    }

    static CompleteSettings(values, enabled) {
        completeValues := Map()
        completeEnabled := Map()
        for action, isEnabled in enabled {
            output := this.MappingOutput(action)
            if output != "" {
                if Trim(values[action]) = "" || Trim(values[output]) = ""
                    continue
                completeValues[output] := values[output]
            }
            completeValues[action] := values[action]
            completeEnabled[action] := isEnabled
        }
        return {Values: completeValues, Enabled: completeEnabled}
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
        for action, isEnabled in enabled {
            output := this.MappingOutput(action)
            try key := this.ValidateTrigger(values[action], output != "")
            catch as err
                throw ValueError(this.Label(action) ": " err.Message)
            if isEnabled && key != "" {
                for other, existing in seen {
                    if this.TriggersConflict(key, existing)
                        throw ValueError(this.Label(action) " conflicts with " this.Label(other) ".")
                }
                seen[action] := key
            }
            result[action] := key
            if output != "" {
                try result[output] := this.NormalizeMapping(values[output])
                catch as err
                    throw ValueError(this.Label(action) " action key: " err.Message)
            }
        }
        return result
    }

    static ActiveValues(values, enabled) {
        active := Map()
        for action, isEnabled in enabled {
            if !isEnabled || values[action] = ""
                continue
            field := this.MappingOutput(action)
            output := field = "" ? "" : values[field]
            if field = "" || output != ""
                active[action] := {Trigger: values[action], Output: output}
        }
        return active
    }

    static Display(value, keySeparator := " + ") {
        if value = ""
            return ""
        try normalized := this.NormalizeMapping(value)
        catch
            return value
        strokes := StrSplit(normalized, " ")
        return strokes.Length = 1 ? this.DisplayStroke(strokes[1], keySeparator)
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
    static CheckAvailability(active) {
        registered := Map()
        try {
            for action, binding in active {
                key := StrSplit(binding.Trigger, " ")[1]
                if registered.Has(key)
                    continue
                RegExMatch(key, "^([\^!+#]*)(.+)$", &match)
                modifiers := (InStr(match[1], "!") ? 1 : 0)
                    | (InStr(match[1], "^") ? 2 : 0)
                    | (InStr(match[1], "+") ? 4 : 0)
                    | (InStr(match[1], "#") ? 8 : 0)
                id := 0x6001 + registered.Count
                if !DllCall("RegisterHotKey", "Ptr", A_ScriptHwnd, "Int", id,
                    "UInt", modifiers | 0x4000, "UInt", GetKeyVK(match[2]), "Int")
                    throw Error(this.Label(action) ": " this.Display(key)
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
        for action, binding in values {
            key := binding.Trigger
            output := binding.Output
            strokes := StrSplit(key, " ")
            if strokes.Length = 2 {
                prefix := strokes[1]
                suffix := strokes[2]
                if !plan.Prefixes.Has(prefix) {
                    plan.Prefixes[prefix] := Map()
                    plan.Global["$" prefix] := ObjBindMethod(this, "PressPrefix", prefix)
                    plan.Global["$" prefix " Up"] := ObjBindMethod(this, "StartChord", prefix)
                }
                plan.Prefixes[prefix][suffix] := output
                plan.Suffixes["$" suffix] := ObjBindMethod(this, "CompleteChord", suffix)
            } else {
                callback := output = "" ? this.Callbacks[action]
                    : ObjBindMethod(this, "SendMapping", key, output)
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
    __New(path, defaultKeys, starterDefaults := unset) {
        this.Path := path
        this.DefaultKeys := defaultKeys
        this.StarterDefaults := StartupGreeting.NormalizeSettings(IsSet(starterDefaults) ? starterDefaults : Map())
    }

    Load() {
        values := this.DefaultKeys.Clone()
        enabled := HotkeySpec.EnabledDefaults()
        if FileExist(this.Path) {
            for action in HotkeySpec.BuiltInActions {
                values[action] := IniRead(this.Path, "Hotkeys", action, values[action])
                enabled[action] := this.ReadEnabled(action, HotkeySpec.Labels[action], "1")
            }
            rows := IniRead(this.Path, "CustomMappings", , "")
            if rows = "" {
                ; Earlier versions always saved two slots, even when both fields were empty.
                loop 2 {
                    key := "Mapping" A_Index
                    trigger := IniRead(this.Path, "Hotkeys", key, "")
                    output := IniRead(this.Path, "MappingActions", key, "")
                    if trigger != "" || output != "" {
                        isEnabled := this.ReadEnabled(key, "Mapping " A_Index, "0")
                        HotkeySpec.AppendMapping(values, enabled, trigger, output, isEnabled)
                    }
                }
            } else {
                loop parse rows, "`n", "`r" {
                    if !RegExMatch(A_LoopField, "^\d+=([01])\|([^|]*)\|([^|]*)$", &row)
                        throw ValueError("Invalid custom mapping row " A_Index ".")
                    HotkeySpec.AppendMapping(values, enabled, row[2], row[3], row[1] = "1")
                }
            }
        }
        return {Values: values, Enabled: enabled}
    }

    LoadMonitorDirection() {
        direction := FileExist(this.Path) ? IniRead(this.Path, "Monitor", "Direction", "Next") : "Next"
        if direction = "Next"
            return 1
        if direction = "Previous"
            return -1
        throw ValueError("Monitor direction must be Next or Previous.")
    }

    LoadStarterSettings() {
        settings := Map()
        if FileExist(this.Path) {
            for key, fallback in this.StarterDefaults {
                ; Preserve preferences from configs saved before the starter keys were renamed.
                if key = "StarterAuto"
                    fallback := IniRead(this.Path, "Interface", "ShowGreetingOnStart", fallback)
                else if key = "StarterLoop"
                    fallback := IniRead(this.Path, "Starter", "Loop", fallback)
                settings[key] := IniRead(this.Path, "Starter", key, fallback)
            }
        }
        return StartupGreeting.NormalizeSettings(settings, this.StarterDefaults)
    }

    HasStarterSettings() {
        if !FileExist(this.Path)
            return false
        for key, value in this.LoadStarterSettings() {
            expected := key = "StarterAuto" ? (value ? "true" : "false") : String(value)
            if IniRead(this.Path, "Starter", key, "") != expected
                return false
        }
        if IniRead(this.Path, "Starter", "Loop", "") != ""
            || IniRead(this.Path, "Interface", "ShowGreetingOnStart", "") != ""
            return false
        return true
    }

    SetStarterSettings(settings) {
        starterSettings := StartupGreeting.NormalizeSettings(settings, this.LoadStarterSettings())
        saved := this.Load()
        this.Save(saved.Values, this.LoadMonitorDirection(), saved.Enabled, , , starterSettings)
        return starterSettings
    }

    ReadEnabled(key, label, fallback) {
        value := IniRead(this.Path, "Enabled", key, fallback)
        if value != "0" && value != "1"
            throw ValueError(label ": enabled must be 0 or 1.")
        return value = "1"
    }

    LoadShowOnStart() {
        return this.LoadInterfaceFlag("ShowOnStart", "1")
    }

    LoadSectionExpanded(name) {
        return this.LoadInterfaceFlag(name "Expanded", "1")
    }

    LoadInterfaceFlag(key, fallback) {
        value := FileExist(this.Path) ? IniRead(this.Path, "Interface", key, fallback) : fallback
        if value != "0" && value != "1"
            throw ValueError(key " must be 0 or 1.")
        return value = "1"
    }

    SetShowOnStart(enabled) {
        ; Read saved settings so a toolbar click cannot commit pending hotkey edits.
        settings := this.Load()
        this.Save(settings.Values, this.LoadMonitorDirection(), settings.Enabled, enabled)
    }

    SetSectionExpanded(name, expanded) {
        settings := this.Load()
        this.Save(settings.Values, this.LoadMonitorDirection(), settings.Enabled, , Map(name, expanded))
    }

    Save(values, monitorDirection := 1, enabled := 0, showOnStart := unset,
        sectionExpanded := unset, starterSettings := unset) {
        if monitorDirection != 1 && monitorDirection != -1
            throw ValueError("Monitor direction must be 1 (next) or -1 (previous).")
        if !IsObject(enabled)
            enabled := HotkeySpec.EnabledDefaults()
        if !IsSet(showOnStart)
            showOnStart := this.LoadShowOnStart()
        if showOnStart != 0 && showOnStart != 1
            throw ValueError("ShowOnStart must be 0 or 1.")
        if !IsSet(sectionExpanded)
            sectionExpanded := Map()
        starterSettings := IsSet(starterSettings)
            ? StartupGreeting.NormalizeSettings(starterSettings, this.StarterDefaults) : this.LoadStarterSettings()
        text := "[Hotkeys]`r`n"
        for action in HotkeySpec.BuiltInActions
            text .= action "=" values[action] "`r`n"
        text .= "`r`n[CustomMappings]`r`n"
        for action, isEnabled in enabled {
            if action is Integer
                text .= action "=" (isEnabled ? "1" : "0") "|" values[action]
                    . "|" values[HotkeySpec.MappingOutput(action)] "`r`n"
        }
        text .= "`r`n[Enabled]`r`n"
        for action in HotkeySpec.BuiltInActions
            text .= action "=" (enabled[action] ? "1" : "0") "`r`n"
        text .= "`r`n[Monitor]`r`nDirection=" (monitorDirection = 1 ? "Next" : "Previous") "`r`n"
        text .= "`r`n[Interface]`r`nShowOnStart=" (showOnStart ? "1" : "0") "`r`n"
        for name in ["Desktop", "Custom", "Tool"] {
            expanded := sectionExpanded.Has(name) ? sectionExpanded[name] : this.LoadSectionExpanded(name)
            if expanded != 0 && expanded != 1
                throw ValueError(name "Expanded must be 0 or 1.")
            text .= name "Expanded=" (expanded ? "1" : "0") "`r`n"
        }
        text .= "`r`n[Starter]`r`n"
        for key, value in starterSettings
            text .= key "=" (key = "StarterAuto" ? (value ? "true" : "false") : value) "`r`n"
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
