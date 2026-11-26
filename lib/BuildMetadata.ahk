#Requires AutoHotkey v2.0

ReadBuildMetadata(iniPath) {
    metadata := Map()
    metadata.CaseSense := false
    if !FileExist(iniPath)
        return metadata

    inMetadataSection := false
    Loop Parse FileRead(iniPath, "UTF-8"), "`n", "`r" {
        line := Trim(A_LoopField)
        if SubStr(line, 1, 1) = "["
            inMetadataSection := line = "[Metadata]"
        else if inMetadataSection && RegExMatch(line, "^([A-Za-z]+)\h*[:=]\h*(\S.*)$", &entry)
            metadata[entry[1]] := entry[2]
    }
    return metadata
}

MetadataVersion(metadata := unset) {
    fallback := "1.x.x"
    return IsSet(metadata) ? metadata.Get("Version", fallback) : fallback
}

GetAppVersion() {
    if !A_IsCompiled
        return MetadataVersion(ReadBuildMetadata(A_ScriptDir "\metadata.ini"))

    ; Read Ahk2Exe's version text so placeholders and the original formatting survive.
    size := DllCall("version\GetFileVersionInfoSizeW", "Str", A_ScriptFullPath, "UInt*", &handle := 0, "UInt")
    if size {
        info := Buffer(size)
        if DllCall("version\GetFileVersionInfoW", "Str", A_ScriptFullPath, "UInt", 0, "UInt", size, "Ptr", info)
            && DllCall("version\VerQueryValueW", "Ptr", info, "Str", "\StringFileInfo\040904b0\ProductVersion",
                "Ptr*", &value := 0, "UInt*", &length := 0) && length > 1
            return StrGet(value, length - 1, "UTF-16")
    }
    return MetadataVersion()
}

;@Ahk2Exe-IgnoreBegin
LoadCompilerMetadata() {
    global U_Metadata, U_Metadata1, U_Metadata2, U_Metadata3, U_Metadata4, U_Metadata5, U_Metadata6, U_Metadata7
    SplitPath(A_LineFile, , &libDir)
    SplitPath(libDir, , &projectDir)
    DirCreate(projectDir "\app")
    metadata := ReadBuildMetadata(projectDir "\metadata.ini")

    icon := metadata.Get("Icon", "assets\app.ico")
    if !RegExMatch(icon, "i)^(?:[a-z]:|[\\/])")
        icon := projectDir "\" icon

    U_Metadata := EscapeDirectiveValue(icon)
    U_Metadata1 := EscapeDirectiveValue(metadata.Get("Name", "Elodie's Magix"))
    U_Metadata2 := EscapeDirectiveValue(metadata.Get("Description", "Virtual Desktop & monitor outils"))
    U_Metadata3 := EscapeDirectiveValue(metadata.Get("Company", "mtoanp"))
    U_Metadata4 := EscapeDirectiveValue(metadata.Get("Author", "mtoanp"))
    U_Metadata5 := EscapeDirectiveValue(metadata.Get("Copyright", "Copyright (c) 2026 mtoanp"))
    U_Metadata6 := EscapeDirectiveValue(metadata.Get("OriginalFilename", "Elodie's Magix.exe"))
    U_Metadata7 := EscapeDirectiveValue(MetadataVersion(metadata))
}

EscapeDirectiveValue(value) {
    return StrReplace(StrReplace(value, "``", "````"), ",", "``,")
}
;@Ahk2Exe-IgnoreEnd
