#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\GuiTheme.ahk

; A slim rounded progress bar with percentage and indeterminate modes.
class GuiProgressBar {
    static Colors := {Track: 0xEFE6F5, Fill: 0x8863B8}
    static CycleMs := 1500

    __New(window, draw, x, y, width, height := 6) {
        this.Control := window.AddText("x" x " y" y " w" width " h" height " +0x400000D")
        this.Percent := 0
        this.Busy := false
        this.RefreshCallback := ObjBindMethod(this, "Refresh")
        draw.Add(this.Control, ObjBindMethod(this, "Draw"))
    }

    Visible {
        get => this.Control.Visible
        set => this.Control.Visible := value
    }

    Start() {
        if this.Busy
            return
        this.Busy := true
        this.Started := A_TickCount
        SetTimer(this.RefreshCallback, 20)
    }

    Set(percent) {
        this.Stop()
        this.Percent := Min(100, Max(0, percent))
        this.Refresh()
    }

    Stop() {
        this.Busy := false
        SetTimer(this.RefreshCallback, 0)
    }

    Refresh(*) {
        DllCall("InvalidateRect", "Ptr", this.Control.Hwnd, "Ptr", 0, "Int", false)
    }

    Draw(control, drawItem) {
        dcOffset := A_PtrSize = 8 ? 32 : 24
        dc := NumGet(drawItem, dcOffset, "Ptr")
        bounds := Buffer(16)
        DllCall("GetClientRect", "Ptr", control.Hwnd, "Ptr", bounds)
        width := NumGet(bounds, 8, "Int")
        height := NumGet(bounds, 12, "Int")
        ; Compose off screen so the animation never shows a bare track.
        memoryDc := DllCall("gdi32\CreateCompatibleDC", "Ptr", dc, "Ptr")
        bitmap := DllCall("gdi32\CreateCompatibleBitmap", "Ptr", dc, "Int", width, "Int", height, "Ptr")
        previous := DllCall("gdi32\SelectObject", "Ptr", memoryDc, "Ptr", bitmap, "Ptr")
        try {
            colors := GuiProgressBar.Colors
            GuiTheme.PaintRoundedRect(memoryDc, bounds, colors.Track, colors.Track, 0xFFF8FB, height)
            if this.Busy {
                phase := Mod(A_TickCount - this.Started, GuiProgressBar.CycleMs) / GuiProgressBar.CycleMs
                phase := phase * phase * (3 - 2 * phase)
                length := width * 0.35
                left := Round((width + length) * phase - length)
                right := Min(width, Round(left + length))
                left := Max(0, left)
            } else {
                left := 0
                right := Round(width * this.Percent / 100)
            }
            if right > left && (this.Busy || this.Percent > 0) {
                ; Keep both rounded ends intact at the edges of the track.
                if right - left < height
                    left := Min(left, width - height), right := left + height
                NumPut("Int", left, "Int", 0, "Int", right, "Int", height, bounds)
                GuiTheme.PaintRoundedRect(memoryDc, bounds, colors.Fill, colors.Fill, , height)
            }
            DllCall("gdi32\BitBlt", "Ptr", dc, "Int", 0, "Int", 0, "Int", width, "Int", height,
                "Ptr", memoryDc, "Int", 0, "Int", 0, "UInt", 0x00CC0020) ; SRCCOPY
        } finally {
            DllCall("gdi32\SelectObject", "Ptr", memoryDc, "Ptr", previous, "Ptr")
            DllCall("gdi32\DeleteObject", "Ptr", bitmap)
            DllCall("gdi32\DeleteDC", "Ptr", memoryDc)
        }
        return true
    }
}
