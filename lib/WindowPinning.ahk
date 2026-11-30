#Requires AutoHotkey v2.0

class WindowPinning {
    ; These shell interfaces implement Task View's "Show this window on all
    ; desktops". They are undocumented and may change with Windows updates.
    ; Interface definitions: https://github.com/Ciantic/VirtualDesktopAccessor/blob/rust/src/interfaces.rs
    static Toggle(hwnd := 0) {
        if !hwnd
            hwnd := DllCall("GetForegroundWindow", "Ptr")
        if !hwnd || !DllCall("IsWindow", "Ptr", hwnd, "Int")
            return false
        hwnd := DllCall("GetAncestor", "Ptr", hwnd, "UInt", 2, "Ptr") ; GA_ROOT
        if RegExMatch(WinGetClass("ahk_id " hwnd),
            "^(Progman|WorkerW|Shell_TrayWnd|Shell_SecondaryTrayWnd)$")
            return false

        previousCritical := A_IsCritical
        Critical(true)
        view := 0
        try {
            ; Reconnect each time so restarting Explorer leaves no stale pointers.
            shell := this.ConnectShell()
            views := ComObjQuery(shell, "{1841C6D7-4F9D-42C0-AF41-8747538F10E5}",
                "{1841C6D7-4F9D-42C0-AF41-8747538F10E5}") ; IApplicationViewCollection
            pins := ComObjQuery(shell, "{B5A399E7-1C87-46B8-88E9-FC5747B171BD}",
                "{4CE81583-1E4C-4632-A621-07A53543148F}") ; IVirtualDesktopPinnedApps
            ComCall(6, views, "Ptr", hwnd, "Ptr*", &view) ; GetViewForHwnd
            if !view
                throw Error("Windows could not find this window in Task View.")
            pinned := 0
            ComCall(6, pins, "Ptr", view, "Int*", &pinned) ; IsViewPinned
            ComCall(pinned ? 8 : 7, pins, "Ptr", view) ; UnpinView / PinView
            return !pinned
        } finally {
            if view
                ObjRelease(view)
            Critical(previousCritical)
        }
    }

    static ConnectShell() {
        clsid := Buffer(16)
        iid := Buffer(16)
        DllCall("ole32\CLSIDFromString", "WStr", "{C2F03A33-21F5-47FA-B4BB-156362A2F239}",
            "Ptr", clsid, "HRESULT")
        DllCall("ole32\CLSIDFromString", "WStr", "{6D5140C1-7436-11CE-8034-00AA006009FA}",
            "Ptr", iid, "HRESULT") ; IServiceProvider
        shell := 0
        ; Explicitly request Explorer's local-server instance (CLSCTX_LOCAL_SERVER).
        DllCall("ole32\CoCreateInstance", "Ptr", clsid, "Ptr", 0, "UInt", 4,
            "Ptr", iid, "Ptr*", &shell, "HRESULT")
        return ComValue(13, shell, 1) ; VT_UNKNOWN, owns the returned reference.
    }
}
