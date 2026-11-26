#Requires AutoHotkey v2.0

class StartupManager {
    __New(entryPoint := A_ScriptFullPath, compiled := A_IsCompiled,
        interpreter := A_AhkPath, folder := A_Startup) {
        this.EntryPoint := entryPoint
        this.Compiled := compiled
        this.Interpreter := interpreter
        this.Folder := folder
        this.LinkPath := folder "\Elodie's Magix.lnk"
    }

    IsEnabled() {
        return this.FindShortcuts().Length > 0
    }

    FindShortcuts() {
        shortcuts := []
        if !DirExist(this.Folder)
            return shortcuts
        loop files this.Folder "\*.lnk", "F" {
            try FileGetShortcut(A_LoopFileFullPath, &target, , &arguments)
            catch
                continue
            if this.Matches(target, arguments)
                shortcuts.Push(A_LoopFileFullPath)
        }
        return shortcuts
    }

    Matches(target, arguments) {
        ; Recognize manually named shortcuts as well as .ahk file associations.
        if target = this.EntryPoint
            return true
        if this.Compiled || !RegExMatch(target, "i)(^|\\)AutoHotkey[^\\]*\.exe$")
            return false
        ; Match the script being launched, rather than a path passed as data to a
        ; different script. Windows parses quoted paths and spaces for us.
        count := 0
        argv := DllCall("shell32\CommandLineToArgvW", "Str", "AutoHotkey.exe " arguments,
            "Int*", &count, "Ptr")
        if !argv
            return false
        try {
            loop count - 1 {
                argument := StrGet(NumGet(argv, A_Index * A_PtrSize, "Ptr"))
                if SubStr(argument, 1, 1) = "/"
                    continue
                return argument = this.EntryPoint
            }
        } finally {
            DllCall("LocalFree", "Ptr", argv, "Ptr")
        }
        return false
    }

    SetEnabled(enabled) {
        existing := this.FindShortcuts()
        if !enabled {
            for path in existing
                FileDelete(path)
            return
        }
        if existing.Length
            return
        if FileExist(this.LinkPath)
            throw Error("A different program already uses the startup shortcut name: " this.LinkPath)
        if !FileExist(this.EntryPoint)
            throw Error("The app must be saved to disk before enabling Windows startup.")
        target := this.Compiled ? this.EntryPoint : this.Interpreter
        if !FileExist(target)
            throw Error("The AutoHotkey interpreter could not be found.")
        if !DirExist(this.Folder)
            DirCreate(this.Folder)
        SplitPath(this.EntryPoint, , &workingDirectory)
        arguments := this.Compiled ? "" : Chr(34) this.EntryPoint Chr(34)
        FileCreateShortcut(target, this.LinkPath, workingDirectory, arguments,
            "Start Elodie's Magix when signing in to Windows")
    }
}
