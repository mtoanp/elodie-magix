#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\GuiTheme.ahk
#Include %A_LineFile%\..\GuiTitleBar.ahk
#Include %A_LineFile%\..\ControlTooltips.ahk

; A rounded modal window that matches the main window. Add controls to Window,
; then call Show once the content height is known.
class GuiDialog {
    __New(owner, width, title, heading, onClose) {
        this.Owner := owner
        this.Width := width
        this.NativeCorners := false
        this.Window := Gui("+Owner" owner.Hwnd " -Caption +0x2000000", title) ; WS_CLIPCHILDREN
        this.Window.BackColor := "FFF8FB"
        this.Draw := GuiCustomDraw(this.Window)
        this.Tooltips := ControlTooltips(this.Window)
        this.Frame := this.Window.AddText("x0 y0 w" width " h1 +0x400000D")
        this.Draw.Add(this.Frame, (control, drawItem) => GuiTheme.DrawWindowFrame(drawItem, this.NativeCorners))
        this.TitleBar := GuiTitleBar(this.Window, this.Draw, this.Tooltips, width, heading, onClose)
        this.Window.OnEvent("Close", onClose)
        this.Window.OnEvent("Escape", onClose)
    }

    ; A rounded color block behind the controls added after it. Colors can change later.
    AddPanel(x, y, width, height, colors, radius := 9) {
        panel := this.Window.AddText("x" x " y" y " w" width " h" height " +0x400000D")
        panel.Colors := colors
        this.Draw.Add(panel, (control, drawItem) => this.DrawPanel(control, drawItem, radius))
        return panel
    }

    DrawPanel(panel, drawItem, radius) {
        dcOffset := A_PtrSize = 8 ? 32 : 24
        GuiTheme.PaintRoundedRect(NumGet(drawItem, dcOffset, "Ptr"), drawItem + dcOffset + A_PtrSize,
            panel.Colors.Fill, panel.Colors.Border, 0xFFF8FB, radius)
        return true
    }

    ; Native controls are inserted behind earlier siblings, so panels must be lowered afterwards.
    Lower(control) {
        DllCall("SetWindowPos", "Ptr", control.Hwnd, "Ptr", 1, "Int", 0, "Int", 0,
            "Int", 0, "Int", 0, "UInt", 0x13) ; HWND_BOTTOM
    }

    Show(height, focus) {
        this.Frame.Move(, , this.Width, height)
        this.Lower(this.Frame)
        this.Window.Show("Hide w" this.Width " h" height)
        this.NativeCorners := GuiTheme.RoundWindow(this.Window)
        if DllCall("IsWindowVisible", "Ptr", this.Owner.Hwnd)
            this.CenterOnOwner()
        this.Owner.Opt("+Disabled")
        focus.Focus() ; Before showing, so the first control never flashes as focused.
        this.Window.Show()
    }

    CenterOnOwner() {
        WinGetPos(&ownerX, &ownerY, &ownerWidth, &ownerHeight, this.Owner.Hwnd)
        WinGetPos(, , &width, &height, this.Window.Hwnd)
        info := Buffer(40, 0)
        NumPut("UInt", info.Size, info)
        monitor := DllCall("MonitorFromWindow", "Ptr", this.Owner.Hwnd, "UInt", 2, "Ptr")
        if !DllCall("GetMonitorInfoW", "Ptr", monitor, "Ptr", info)
            return ; Keep the default centered position.
        x := Min(ownerX + (ownerWidth - width) // 2, NumGet(info, 28, "Int") - width)
        y := Min(ownerY + (ownerHeight - height) // 2, NumGet(info, 32, "Int") - height)
        ; Physical screen coordinates; do not resize, reorder or activate yet.
        DllCall("SetWindowPos", "Ptr", this.Window.Hwnd, "Ptr", 0, "Int", Max(NumGet(info, 20, "Int"), x),
            "Int", Max(NumGet(info, 24, "Int"), y), "Int", 0, "Int", 0, "UInt", 0x15)
    }

    Destroy() {
        ; Enable the owner first so Windows returns focus to it, not to another app.
        this.Owner.Opt("-Disabled")
        this.TitleBar.Destroy()
        this.Tooltips.Destroy()
        this.Draw.Destroy()
        this.Window.Destroy()
    }
}
