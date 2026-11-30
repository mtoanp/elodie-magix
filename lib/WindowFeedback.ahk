#Requires AutoHotkey v2.0

class WindowFeedback {
    __New() {
        this.Outline := 0
        this.Timer := ObjBindMethod(this, "Stop")
    }

    Flash(hwnd, color := "FF9F0A") {
        this.Stop()
        if !DllCall("IsWindow", "Ptr", hwnd, "Int")
            return false
        previousDpi := 0
        try {
            ; DWM frame bounds use physical pixels, including on mixed-DPI monitors.
            previousDpi := DllCall("SetThreadDpiAwarenessContext", "Ptr", -3, "Ptr")
            this.Target := hwnd
            ; A hollow, click-through overlay also works on maximized windows and
            ; apps that draw their own frame. NA / WS_EX_NOACTIVATE preserve focus.
            this.Outline := Gui("-Caption +ToolWindow +AlwaysOnTop -DPIScale"
                " +E0x08000020 +Owner" hwnd, "Magix action feedback")
            this.Outline.BackColor := color
            WinSetTransparent(255, this.Outline.Hwnd) ; Layered + transparent passes clicks through.
            this.ShowOutline()
            SetTimer(this.Timer, -150) ; One short flash, then remove the outline.
            return true
        } catch {
            ; Feedback must never turn a completed action into an error.
            this.Stop()
            return false
        } finally {
            if previousDpi
                DllCall("SetThreadDpiAwarenessContext", "Ptr", previousDpi, "Ptr")
        }
    }

    ShowOutline() {
        previousDpi := DllCall("SetThreadDpiAwarenessContext", "Ptr", -3, "Ptr")
        try this.PositionOutline()
        finally {
            if previousDpi
                DllCall("SetThreadDpiAwarenessContext", "Ptr", previousDpi, "Ptr")
        }
    }

    PositionOutline() {
        if !DllCall("IsWindowVisible", "Ptr", this.Target, "Int")
            throw Error("The target window is no longer visible.")
        bounds := Buffer(16)
        if DllCall("dwmapi\DwmGetWindowAttribute", "Ptr", this.Target, "UInt", 9,
            "Ptr", bounds, "UInt", bounds.Size, "Int") < 0
            if !DllCall("GetWindowRect", "Ptr", this.Target, "Ptr", bounds, "Int")
                throw OSError(A_LastError)
        x := NumGet(bounds, 0, "Int")
        y := NumGet(bounds, 4, "Int")
        width := NumGet(bounds, 8, "Int") - x
        height := NumGet(bounds, 12, "Int") - y
        scale := DllCall("GetDpiForWindow", "Ptr", this.Target, "UInt") / 96
        thickness := Max(3, Round(4 * scale))
        if width <= thickness * 2 || height <= thickness * 2
            throw Error("The target window is too small for an outline.")

        ; Match the normal/small Windows 11 corner preference. Maximized windows
        ; and windows that explicitly disable rounding keep square corners.
        preference := 0
        DllCall("dwmapi\DwmGetWindowAttribute", "Ptr", this.Target, "UInt", 33,
            "UInt*", &preference, "UInt", 4, "Int") ; DWMWA_WINDOW_CORNER_PREFERENCE
        radius := DllCall("IsZoomed", "Ptr", this.Target, "Int") || preference = 1
            ? 0 : Round((preference = 3 ? 4 : 8) * scale)
        outer := this.CreateRegion(0, 0, width, height, radius)
        inner := this.CreateRegion(thickness, thickness, width - thickness,
            height - thickness, Max(0, radius - thickness))
        try {
            if !outer || !inner || !DllCall("gdi32\CombineRgn", "Ptr", outer,
                "Ptr", outer, "Ptr", inner, "Int", 4, "Int") ; RGN_DIFF
                throw Error("Could not create the feedback outline.")
            if !DllCall("SetWindowRgn", "Ptr", this.Outline.Hwnd, "Ptr", outer, "Int", true, "Int")
                throw OSError(A_LastError)
            outer := 0 ; Windows owns the region after SetWindowRgn succeeds.
        } finally {
            if outer
                DllCall("gdi32\DeleteObject", "Ptr", outer)
            if inner
                DllCall("gdi32\DeleteObject", "Ptr", inner)
        }
        this.Outline.Show("NA x" x " y" y " w" width " h" height)
    }

    CreateRegion(left, top, right, bottom, radius) {
        if !radius
            return DllCall("gdi32\CreateRectRgn", "Int", left, "Int", top,
                "Int", right, "Int", bottom, "Ptr")
        ; GDI's rounded rectangle excludes its right/bottom endpoints.
        return DllCall("gdi32\CreateRoundRectRgn", "Int", left, "Int", top,
            "Int", right + 1, "Int", bottom + 1, "Int", radius * 2, "Int", radius * 2, "Ptr")
    }

    Stop() {
        SetTimer(this.Timer, 0)
        if IsObject(this.Outline)
            this.Outline.Destroy()
        this.Outline := 0
    }
}
