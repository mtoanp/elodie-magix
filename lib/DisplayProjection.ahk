#Requires AutoHotkey v2.0

class DisplayProjection {
    static Toggle() {
        ; Read the live configuration so Win+P changes and unplugging a display
        ; are respected. Active paths count physical displays, including clones.
        enabled := this.ActiveDisplayCount() < 2
        this.ApplyTopology(enabled ? 0x4 : 0x1) ; EXTEND / INTERNAL (PC screen only)
        return enabled
    }

    static ActiveDisplayCount() {
        flags := 0x2 ; QDC_ONLY_ACTIVE_PATHS
        Loop 3 {
            pathCount := 0
            modeCount := 0
            result := DllCall("GetDisplayConfigBufferSizes", "UInt", flags,
                "UInt*", &pathCount, "UInt*", &modeCount, "Int")
            if result
                throw OSError(result, "Reading display configuration sizes")
            paths := Buffer(Max(1, pathCount) * 72, 0) ; DISPLAYCONFIG_PATH_INFO
            modes := Buffer(Max(1, modeCount) * 64, 0) ; DISPLAYCONFIG_MODE_INFO
            result := DllCall("QueryDisplayConfig", "UInt", flags,
                "UInt*", &pathCount, "Ptr", paths, "UInt*", &modeCount,
                "Ptr", modes, "Ptr", 0, "Int")
            if result = 122 ; ERROR_INSUFFICIENT_BUFFER: layout changed; retry.
                continue
            if result
                throw OSError(result, "Reading active displays")
            return pathCount
        }
        throw Error("The display layout is changing. Try the shortcut again.")
    }

    static ApplyTopology(topology) {
        ; Ask Windows to restore its saved layout for this projection mode.
        ; https://learn.microsoft.com/en-us/windows/win32/api/winuser/nf-winuser-setdisplayconfig
        result := DllCall("SetDisplayConfig", "UInt", 0, "Ptr", 0,
            "UInt", 0, "Ptr", 0, "UInt", 0x80 | topology, "Int") ; SDC_APPLY
        if result
            throw OSError(result, "Changing display projection")
    }
}
