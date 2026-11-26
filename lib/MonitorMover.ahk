#Requires AutoHotkey v2.0

class MonitorMover {
    static MoveToNext(hwnd := 0, direction := 1) {
        if direction != 1 && direction != -1
            throw ValueError("Monitor direction must be 1 (next) or -1 (previous).")
        hwnd := this.ActiveWindow(hwnd)
        if !hwnd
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
            currentHandle := this.WindowMonitor(hwnd)
            targetHandle := this.NextHandle(handles, currentHandle, direction)
            source := this.ReadMonitor(currentHandle)
            target := this.ReadMonitor(targetHandle)
            this.ApplyMove(this.PrepareMove(hwnd, source, target))
            return true
        } finally {
            if previousDpi
                DllCall("SetThreadDpiAwarenessContext", "Ptr", previousDpi, "Ptr")
            Critical(previousCritical)
        }
    }

    static SwapWithNext(hwnd := 0) {
        previousCritical := A_IsCritical
        Critical(true)
        previousDpi := 0
        try {
            hwnd := this.ActiveWindow(hwnd)
            if !hwnd
                return false
            previousDpi := DllCall("SetThreadDpiAwarenessContext", "Ptr", -3, "Ptr")
            if !previousDpi
                throw OSError(A_LastError, "Changing display DPI context")
            handles := this.Enumerate()
            if handles.Length < 2
                return false
            sourceHandle := this.WindowMonitor(hwnd)
            targetHandle := this.NextHandle(handles, sourceHandle)
            source := this.ReadMonitor(sourceHandle)
            target := this.ReadMonitor(targetHandle)
            moves := []
            ; Capture both groups and their placements before moving anything. A
            ; moved window must never become a candidate for the opposite group.
            for window in this.ListWindows() {
                try {
                    handle := this.WindowMonitor(window)
                    if handle != sourceHandle && handle != targetHandle
                        continue
                    if !this.IsSwapCandidate(window)
                        continue
                    if handle = sourceHandle
                        moves.Push(this.PrepareMove(window, source, target))
                    else if handle = targetHandle
                        moves.Push(this.PrepareMove(window, target, source))
                }
            }
            moved := false
            try {
                ; WinGetList returns topmost first. Move from the bottom upwards
                ; so maximized windows keep their relative stacking order.
                Loop moves.Length {
                    move := moves[moves.Length - A_Index + 1]
                    if this.TryApplySwapMove(move)
                        moved := true
                }
            } finally {
                ; Maximizing another application's window can change focus.
                DllCall("SetForegroundWindow", "Ptr", hwnd, "Int")
            }
            return moved
        } catch {
            ; Display changes and inaccessible windows are normal best-effort skips.
            return false
        } finally {
            if previousDpi
                DllCall("SetThreadDpiAwarenessContext", "Ptr", previousDpi, "Ptr")
            Critical(previousCritical)
        }
    }

    static ActiveWindow(hwnd := 0) {
        if !hwnd
            hwnd := DllCall("GetForegroundWindow", "Ptr")
        if !hwnd || !DllCall("IsWindow", "Ptr", hwnd, "Int")
            return 0
        hwnd := DllCall("GetAncestor", "Ptr", hwnd, "UInt", 2, "Ptr") ; GA_ROOT
        if RegExMatch(WinGetClass("ahk_id " hwnd),
            "^(Progman|WorkerW|Shell_TrayWnd|Shell_SecondaryTrayWnd)$")
            return 0
        return hwnd
    }

    static WindowMonitor(hwnd) {
        return DllCall("MonitorFromWindow", "Ptr", hwnd, "UInt", 2, "Ptr")
    }

    static NextHandle(handles, current, direction := 1) {
        for index, handle in handles {
            if handle = current
                return handles[Mod(index - 1 + direction + handles.Length, handles.Length) + 1]
        }
        throw Error("The display layout changed. Try the shortcut again.")
    }

    static ListWindows() {
        return WinGetList()
    }

    static IsSwapCandidate(hwnd) {
        if !DllCall("IsWindowVisible", "Ptr", hwnd, "Int")
            return false
        if RegExMatch(WinGetClass("ahk_id " hwnd),
            "^(Progman|WorkerW|Shell_TrayWnd|Shell_SecondaryTrayWnd|NotifyIconOverflowWindow|tooltips_class32|#32768)$")
            return false
        ; Skip transient shell overlays and windows cloaked by another virtual
        ; desktop. Owned dialogs and ordinary floating tool windows still move.
        if WinGetExStyle("ahk_id " hwnd) & 0x08000000 ; WS_EX_NOACTIVATE
            return false
        cloaked := 0
        if DllCall("dwmapi\DwmGetWindowAttribute", "Ptr", hwnd, "UInt", 14,
            "UInt*", &cloaked, "UInt", 4, "Int") = 0 && cloaked ; DWMWA_CLOAKED
            return false
        ; Some shell/helper windows are visible but have no area to move.
        bounds := Buffer(16, 0)
        if !DllCall("GetWindowRect", "Ptr", hwnd, "Ptr", bounds, "Int")
            throw OSError(A_LastError, "Reading window bounds")
        return NumGet(bounds, 8, "Int") > NumGet(bounds, 0, "Int")
            && NumGet(bounds, 12, "Int") > NumGet(bounds, 4, "Int")
    }

    static PrepareMove(hwnd, source, target) {
        placement := this.GetPlacement(hwnd)
        original := Buffer(placement.Size)
        DllCall("RtlMoveMemory", "Ptr", original, "Ptr", placement, "UPtr", placement.Size)
        toolWindow := WinGetExStyle("ahk_id " hwnd) & 0x80 ; WS_EX_TOOLWINDOW
        windowRect := Buffer(16, 0)
        if !DllCall("GetWindowRect", "Ptr", hwnd, "Ptr", windowRect, "Int")
            throw OSError(A_LastError, "Reading window bounds")
        rect := this.PlacementToScreen(placement, source, toolWindow)
        ; Some applications provide unusable restored bounds. Use their current
        ; bounds when visible, without guessing a minimized window's restore size.
        if (rect.Right <= rect.Left || rect.Bottom <= rect.Top)
            && NumGet(placement, 8, "UInt") != 2
            rect := this.ReadRect(windowRect)
        mapped := this.ProjectRect(rect, source.Work, target.Work)

        ; Borderless fullscreen windows should continue to fill the display.
        if !(WinGetStyle("ahk_id " hwnd) & 0x00C00000)
            && this.MatchesBounds(windowRect, source.Bounds)
            mapped := target.Bounds

        this.ScreenToPlacement(placement, mapped, target, toolWindow)
        ; Recalculate minimized/maximized positions on the destination monitor,
        ; preserving WPF_RESTORETOMAXIMIZED and the original window state.
        NumPut("UInt", NumGet(placement, 4, "UInt") & ~1, placement, 4)
        NumPut("Int", -1, "Int", -1, "Int", -1, "Int", -1, placement, 12)
        return {Hwnd: hwnd, Placement: placement, Original: original, Bounds: mapped}
    }

    static TryApplySwapMove(move) {
        try {
            if !DllCall("IsWindow", "Ptr", move.Hwnd, "Int")
                return false
            try {
                this.ApplyMove(move, false)
                return true
            }
            ; Try direct screen coordinates if placement was rejected. Leave
            ; minimized/maximized windows in their original state on failure.
            if NumGet(move.Original, 8, "UInt") != 1
                return false
            rect := move.Bounds
            return DllCall("SetWindowPos", "Ptr", move.Hwnd, "Ptr", 0,
                "Int", rect.Left, "Int", rect.Top,
                "Int", rect.Right - rect.Left, "Int", rect.Bottom - rect.Top,
                "UInt", 0x4214, "Int") != 0 ; ASYNCWINDOWPOS | NOOWNERZORDER | NOACTIVATE | NOZORDER
        } catch {
            return false
        }
    }

    static ApplyMove(move, activate := true) {
        placement := move.Placement
        try {
            if !activate
                NumPut("UInt", NumGet(placement, 4, "UInt") | 4, placement, 4) ; WPF_ASYNCWINDOWPLACEMENT
            showCommand := NumGet(placement, 8, "UInt")
            if showCommand = 3 {
                ; rcNormalPosition alone cannot relocate a maximized window.
                NumPut("UInt", 4, placement, 8) ; SW_SHOWNOACTIVATE
                this.SetPlacement(move.Hwnd, placement)
                NumPut("UInt", 3, placement, 8) ; SW_SHOWMAXIMIZED
            } else if !activate {
                NumPut("UInt", showCommand = 2 ? 7 : 4, placement, 8)
                ; SW_SHOWMINNOACTIVE / SW_SHOWNOACTIVATE preserve window state.
            }
            this.SetPlacement(move.Hwnd, placement)
        } catch as err {
            if !activate
                NumPut("UInt", NumGet(move.Original, 4, "UInt") | 4, move.Original, 4)
            DllCall("SetWindowPlacement", "Ptr", move.Hwnd, "Ptr", move.Original, "Int")
            throw err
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
            throw OSError(A_LastError, "Moving a window")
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
