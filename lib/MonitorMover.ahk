#Requires AutoHotkey v2.0

class MonitorMover {
    static MoveToNext(hwnd := 0, direction := 1) {
        if direction != 1 && direction != -1
            throw ValueError("Monitor direction must be 1 (next) or -1 (previous).")
        if !hwnd
            hwnd := DllCall("GetForegroundWindow", "Ptr")
        if !hwnd || !DllCall("IsWindow", "Ptr", hwnd, "Int")
            return false
        hwnd := DllCall("GetAncestor", "Ptr", hwnd, "UInt", 2, "Ptr") ; GA_ROOT
        if RegExMatch(WinGetClass("ahk_id " hwnd),
            "^(Progman|WorkerW|Shell_TrayWnd|Shell_SecondaryTrayWnd)$")
            return false

        ; Keep all coordinates in physical pixels on mixed-DPI displays. Restore the
        ; thread context before the settings GUI processes any more messages.
        previousCritical := A_IsCritical
        Critical(true)
        previousDpi := 0
        try {
            previousDpi := DllCall("SetThreadDpiAwarenessContext", "Ptr", -3, "Ptr")
            if !previousDpi
                throw OSError(A_LastError, "Changing display DPI context")
            handles := this.Enumerate()
            if handles.Length < 2
                return false
            currentHandle := DllCall("MonitorFromWindow", "Ptr", hwnd, "UInt", 2, "Ptr")
            currentIndex := 0
            for index, handle in handles {
                if handle = currentHandle {
                    currentIndex := index
                    break
                }
            }
            if !currentIndex
                throw Error("The display layout changed. Try the shortcut again.")

            source := this.ReadMonitor(currentHandle)
            targetIndex := Mod(currentIndex - 1 + direction + handles.Length, handles.Length) + 1
            target := this.ReadMonitor(handles[targetIndex])
            placement := this.GetPlacement(hwnd)
            original := Buffer(placement.Size)
            DllCall("RtlMoveMemory", "Ptr", original, "Ptr", placement, "UPtr", placement.Size)
            toolWindow := WinGetExStyle("ahk_id " hwnd) & 0x80 ; WS_EX_TOOLWINDOW
            rect := this.PlacementToScreen(placement, source, toolWindow)
            mapped := this.ProjectRect(rect, source.Work, target.Work)

            ; Borderless fullscreen windows should continue to fill the display.
            windowRect := Buffer(16, 0)
            if !DllCall("GetWindowRect", "Ptr", hwnd, "Ptr", windowRect, "Int")
                throw OSError(A_LastError, "Reading the active window")
            if !(WinGetStyle("ahk_id " hwnd) & 0x00C00000)
                && this.MatchesBounds(windowRect, source.Bounds) {
                mapped := target.Bounds
            }

            this.ScreenToPlacement(placement, mapped, target, toolWindow)
            ; Let Windows calculate default minimized/maximized positions on the new
            ; monitor. Keep showCmd and WPF_RESTORETOMAXIMIZED exactly as captured.
            NumPut("UInt", NumGet(placement, 4, "UInt") & ~1, placement, 4)
            NumPut("Int", -1, "Int", -1, "Int", -1, "Int", -1, placement, 12)
            try {
                if NumGet(placement, 8, "UInt") = 3 {
                    ; Windows does not relocate an already-maximized window just
                    ; because rcNormalPosition changes. Restore without activating
                    ; on the destination, then reapply its original maximized state.
                    NumPut("UInt", 4, placement, 8) ; SW_SHOWNOACTIVATE
                    this.SetPlacement(hwnd, placement)
                    NumPut("UInt", 3, placement, 8) ; SW_SHOWMAXIMIZED
                }
                this.SetPlacement(hwnd, placement)
            } catch as err {
                DllCall("SetWindowPlacement", "Ptr", hwnd, "Ptr", original, "Int")
                throw err
            }
            return true
        } finally {
            if previousDpi
                DllCall("SetThreadDpiAwarenessContext", "Ptr", previousDpi, "Ptr")
            Critical(previousCritical)
        }
    }

    static Enumerate() {
        handles := []
        callback := CallbackCreate(Collect, "Fast")
        try {
            if !DllCall("EnumDisplayMonitors", "Ptr", 0, "Ptr", 0,
                "Ptr", callback, "Ptr", 0, "Int")
                throw OSError(A_LastError, "Enumerating monitors")
        } finally {
            CallbackFree(callback)
        }
        return handles

        Collect(monitor, hdc, rect, data) {
            handles.Push(monitor)
            return 1 ; EnumDisplayMonitors requires TRUE to continue enumeration.
        }
    }

    static ReadMonitor(handle) {
        info := Buffer(40, 0) ; MONITORINFO
        NumPut("UInt", info.Size, info)
        if !DllCall("GetMonitorInfoW", "Ptr", handle, "Ptr", info, "Int")
            throw OSError(A_LastError, "Reading monitor information")
        return {Bounds: this.ReadRect(info, 4), Work: this.ReadRect(info, 20)}
    }

    static GetPlacement(hwnd) {
        placement := Buffer(44, 0) ; WINDOWPLACEMENT: DWORDs, POINTs and RECT
        NumPut("UInt", placement.Size, placement)
        if !DllCall("GetWindowPlacement", "Ptr", hwnd, "Ptr", placement, "Int")
            throw OSError(A_LastError, "Reading window placement")
        return placement
    }

    static SetPlacement(hwnd, placement) {
        if !DllCall("SetWindowPlacement", "Ptr", hwnd, "Ptr", placement, "Int")
            throw OSError(A_LastError, "Moving the active window")
    }

    static ReadRect(buffer, offset := 0) {
        return {Left: NumGet(buffer, offset, "Int"), Top: NumGet(buffer, offset + 4, "Int"),
            Right: NumGet(buffer, offset + 8, "Int"), Bottom: NumGet(buffer, offset + 12, "Int")}
    }

    ; Ordinary top-level windows use workspace coordinates; tool windows use screen
    ; coordinates. Account for taskbars docked to the top or left of either display.
    static PlacementToScreen(placement, monitor, toolWindow := false) {
        rect := this.ReadRect(placement, 28)
        dx := toolWindow ? 0 : monitor.Work.Left - monitor.Bounds.Left
        dy := toolWindow ? 0 : monitor.Work.Top - monitor.Bounds.Top
        return {Left: rect.Left + dx, Top: rect.Top + dy,
            Right: rect.Right + dx, Bottom: rect.Bottom + dy}
    }

    static ScreenToPlacement(placement, rect, monitor, toolWindow := false) {
        dx := toolWindow ? 0 : monitor.Work.Left - monitor.Bounds.Left
        dy := toolWindow ? 0 : monitor.Work.Top - monitor.Bounds.Top
        NumPut("Int", rect.Left - dx, "Int", rect.Top - dy,
            "Int", rect.Right - dx, "Int", rect.Bottom - dy, placement, 28)
    }

    static ProjectRect(rect, source, target) {
        width := Min(rect.Right - rect.Left, target.Right - target.Left)
        height := Min(rect.Bottom - rect.Top, target.Bottom - target.Top)
        if width <= 0 || height <= 0
            throw Error("The window or monitor has an invalid size.")
        ; Preserve relative position within the available travel distance, as well
        ; as pixel size, fitting oversized restored windows into the target work area.
        sourceX := Max(1, source.Right - source.Left - (rect.Right - rect.Left))
        sourceY := Max(1, source.Bottom - source.Top - (rect.Bottom - rect.Top))
        ratioX := Max(0, Min(1, (rect.Left - source.Left) / sourceX))
        ratioY := Max(0, Min(1, (rect.Top - source.Top) / sourceY))
        left := target.Left + Round(ratioX * (target.Right - target.Left - width))
        top := target.Top + Round(ratioY * (target.Bottom - target.Top - height))
        return {Left: left, Top: top, Right: left + width, Bottom: top + height}
    }

    static MatchesBounds(buffer, bounds) {
        rect := this.ReadRect(buffer)
        return Abs(rect.Left - bounds.Left) <= 1 && Abs(rect.Top - bounds.Top) <= 1
            && Abs(rect.Right - bounds.Right) <= 1 && Abs(rect.Bottom - bounds.Bottom) <= 1
    }
}
