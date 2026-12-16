#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\GuiTheme.ahk

class GuiTitleBar {
    static Height := 52
    static ButtonSize := 32

    __New(window, draw, tooltips, width, title, onClose, onPreview := unset, transparentTitle := false) {
        this.Window := window
        this.Buttons := []
        closeX := width - 18 - GuiTitleBar.ButtonSize
        titleRight := IsSet(onPreview) ? closeX - GuiTitleBar.ButtonSize - 6 : closeX
        ; A non-notifying label passes mouse hit tests through to the window's caption.
        background := transparentTitle ? "BackgroundTrans" : "Background" window.BackColor
        this.Title := window.AddText("x18 y10 w" (titleRight - 28) " h32 +0x200 " background, title)
        this.Title.SetFont("s13 cC25478", "Segoe Script")
        if transparentTitle
            draw.BackgroundTexts[this.Title.Hwnd] := true
        this.CloseButton := window.AddButton("x" closeX " y10 w32 h32", "Close")
        this.CloseButton.OnEvent("Click", onClose)
        draw.Add(this.CloseButton, (button, data) => GuiTheme.DrawCloseButton(button, data, draw.BackgroundBrush))
        tooltips.Add(this.CloseButton, "Close")
        this.Buttons.Push(this.CloseButton)
        if IsSet(onPreview) {
            this.PreviewButton := window.AddButton("x" titleRight " y10 w32 h32", Chr(0x25B6))
            this.PreviewButton.SetFont("s9", "Segoe UI Symbol")
            this.PreviewButton.OnEvent("Click", onPreview)
            draw.Add(this.PreviewButton, (button, data) => GuiTheme.DrawUtilityButton(button, data, true))
            tooltips.Add(this.PreviewButton, "Preview message")
            this.Buttons.Push(this.PreviewButton)
        }
        this.HitTestCallback := ObjBindMethod(this, "OnHitTest")
        OnMessage(0x0084, this.HitTestCallback) ; WM_NCHITTEST
    }

    OnHitTest(wParam, lParam, message, hwnd) {
        if hwnd != this.Window.Hwnd
            return
        ; Screen coordinates are signed, including on monitors left of the primary.
        x := (lParam << 48) >> 48
        y := (lParam << 32) >> 48
        point := Buffer(8)
        NumPut("Int", x, "Int", y, point)
        DllCall("ScreenToClient", "Ptr", hwnd, "Ptr", point)
        bounds := Buffer(16)
        DllCall("GetClientRect", "Ptr", hwnd, "Ptr", bounds)
        height := Round(GuiTitleBar.Height * DllCall("GetDpiForWindow", "Ptr", hwnd, "UInt") / 96)
        if NumGet(point, 0, "Int") < 0 || NumGet(point, 0, "Int") >= NumGet(bounds, 8, "Int")
            || NumGet(point, 4, "Int") < 0 || NumGet(point, 4, "Int") >= height
            return
        for button in this.Buttons {
            DllCall("GetWindowRect", "Ptr", button.Hwnd, "Ptr", bounds)
            if x >= NumGet(bounds, 0, "Int") && x < NumGet(bounds, 8, "Int")
                && y >= NumGet(bounds, 4, "Int") && y < NumGet(bounds, 12, "Int")
                return ; Buttons keep their native click and keyboard behavior.
        }
        return 2 ; HTCAPTION lets Windows move the window while the mouse is held.
    }

    Destroy() {
        OnMessage(0x0084, this.HitTestCallback, 0)
    }
}
