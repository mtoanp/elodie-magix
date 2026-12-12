#Requires AutoHotkey v2.0

ReadBuildMetadata(iniPath, section := "Metadata") {
    return ReadIniSection(FileExist(iniPath) ? FileRead(iniPath, "UTF-8") : "", section)
}

ReadIniSection(contents, section) {
    entries := Map()
    entries.CaseSense := false

    inSection := false
    loop parse contents, "`n", "`r" {
        line := Trim(A_LoopField)
        if SubStr(line, 1, 1) = "["
            inSection := line = "[" section "]"
        else if inSection && RegExMatch(line, "^([A-Za-z0-9]+)\h*[:=]\h*(\S.*)$", &entry)
            entries[entry[1]] := entry[2]
    }
    return entries
}

ReadAppIni() {
    if !A_IsCompiled {
        path := A_ScriptDir "\app.ini"
        return FileExist(path) ? FileRead(path, "UTF-8") : ""
    }

    data := ReadAppResource("MAGIX_APP_INI")
    return LTrim(StrGet(data.Address, data.Size, "UTF-8"), Chr(0xFEFF))
}

ReadAppResource(name) {
    resource := DllCall("FindResourceW", "Ptr", 0, "Str", name, "Ptr", 10, "Ptr")
    if !resource
        throw OSError(A_LastError, "Finding " name)
    size := DllCall("SizeofResource", "Ptr", 0, "Ptr", resource, "UInt")
    data := DllCall("LoadResource", "Ptr", 0, "Ptr", resource, "Ptr")
    address := data ? DllCall("LockResource", "Ptr", data, "Ptr") : 0
    if !address || !size
        throw Error("Could not read " name ".")
    return {Address: address, Size: size}
}

ResolveAppPath(path, root) {
    return RegExMatch(path, "i)^(?:[a-z]:|[\\/])") ? path : root "\" path
}

ResolveStarterBackground(settings, root) {
    return ResolveAppPath(settings.Get("StarterBg", "assets\starter.png"), root)
}

MetadataVersion(release := unset) {
    fallback := "1.x.x"
    return IsSet(release) ? release.Get("Version", fallback) : fallback
}

MetadataReleaseApi(release := unset) {
    fallback := "https://api.github.com/repos/mtoanp/elodie-magix/releases/latest"
    return IsSet(release) ? release.Get("ReleaseApi", fallback) : fallback
}

GetAppVersion() {
    return GetAppMetadataValue("Version", MetadataVersion(), "ProductVersion", "Release")
}

GetAppReleaseApi() {
    return GetAppMetadataValue("ReleaseApi", MetadataReleaseApi(), "", "Release")
}

GetAppMetadataValue(key, fallback, resourceKey := "", section := "Metadata") {
    if !A_IsCompiled
        return ReadBuildMetadata(A_ScriptDir "\app.ini", section).Get(key, fallback)

    ; Compiled apps use the embedded text, without needing app.ini beside the EXE.
    if resourceKey = ""
        resourceKey := key
    size := DllCall("version\GetFileVersionInfoSizeW", "Str", A_ScriptFullPath, "UInt*", &handle := 0, "UInt")
    if size {
        info := Buffer(size)
        if DllCall("version\GetFileVersionInfoW", "Str", A_ScriptFullPath, "UInt", 0, "UInt", size, "Ptr", info)
        && DllCall("version\VerQueryValueW", "Ptr", info, "Str", "\StringFileInfo\040904b0\" resourceKey,
            "Ptr*", &value := 0, "UInt*", &length := 0) && length > 1
            return StrGet(value, length - 1, "UTF-16")
    }
    return fallback
}

;@Ahk2Exe-IgnoreBegin
LoadCompilerMetadata() {
    global U_Metadata, U_Metadata1, U_Metadata2, U_Metadata3, U_Metadata4, U_Metadata5, U_Metadata6, U_Metadata7
    global U_Metadata8, U_Metadata9, U_ReleaseApi
    SplitPath(A_LineFile, , &libDir)
    SplitPath(libDir, , &projectDir)
    DirCreate(projectDir "\app")
    metadata := ReadBuildMetadata(projectDir "\app.ini")
    release := ReadBuildMetadata(projectDir "\app.ini", "Release")

    icon := ResolveAppPath(metadata.Get("Icon", "assets\app.ico"), projectDir)
    U_Metadata := EscapeDirectiveValue(icon)
    U_Metadata1 := EscapeDirectiveValue(metadata.Get("Name", "Elodie Magix"))
    U_Metadata2 := EscapeDirectiveValue(metadata.Get("Description", "Virtual Desktop & monitor outils"))
    U_Metadata3 := EscapeDirectiveValue(metadata.Get("Company", "mtoanp"))
    U_Metadata4 := EscapeDirectiveValue(metadata.Get("Author", "mtoanp"))
    U_Metadata5 := EscapeDirectiveValue(metadata.Get("Copyright", "Copyright (c) 2026 mtoanp"))
    U_Metadata6 := EscapeDirectiveValue(metadata.Get("OriginalFilename", "Elodie Magix.exe"))
    U_Metadata7 := EscapeDirectiveValue(MetadataVersion(release))
    U_Metadata8 := EscapeDirectiveValue(metadata.Get("HeaderTitle", "For Elodie, my love"))
    U_Metadata9 := EscapeDirectiveValue(metadata.Get("HeaderSubtitle", "Keep up the good work baby !"))
    U_ReleaseApi := EscapeDirectiveValue(MetadataReleaseApi(release))
}

LoadCompilerStarterBackground() {
    global U_StarterBg
    SplitPath(A_LineFile, , &libDir)
    SplitPath(libDir, , &projectDir)
    settings := ReadBuildMetadata(projectDir "\app.ini", "Starter")
    path := ResolveStarterBackground(settings, projectDir)
    if !FileExist(path) || DirExist(path)
        path := projectDir "\assets\starter.png"
    U_StarterBg := EscapeDirectiveValue(path)
}

EscapeDirectiveValue(value) {
    return StrReplace(StrReplace(value, "``", "````"), ",", "``,")
}
;@Ahk2Exe-IgnoreEnd
