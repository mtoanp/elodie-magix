#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\GuiTheme.ahk
#Include %A_LineFile%\..\GuiLayout.ahk

; A rounded frame around a native Edit, with room for an optional clear action.
class GuiInputField {
    static ShortcutHeight := 32
    static Colors := {
        Normal: {Border: "D9C6E5", Fill: "FFFCFE", Text: "40334E", Clear: "95647B"},
        Focused: {Border: "A37BC2", Fill: "F0E4FB", Text: "40334E", Clear: "8054A8"},
        Capturing: {Border: "8054A8", Fill: "F0E4FB", Text: "694395", Clear: "8054A8"},
        Disabled: {Border: "DCD3E2", Fill: "F1EDF3", Text: "74697C", Clear: "74697C"}
    }

    __New(window, draw, x, y, width, height, backdrop, layout := "single", placeholder := "",
        onClear := unset, tooltips := 0) {
        scrollable := layout = "scroll"
        padding := scrollable ? 12 : 8
        trailing := IsSet(onClear) ? 24 : padding
        editHeight := scrollable ? height - 2 * padding : 20
        this.EditTop := (height - editHeight) // 2
        this.Tooltips := tooltips
        this.Capturing := false
        this.ShowHint := false
        this.HasValue := false
        this.Shown := true
        this.PaintedStyle := ""
        this.ClearButton := 0
        this.Hint := 0
        this.Backdrop := Integer("0x" backdrop)
        this.ActiveColors := GuiInputField.Colors.Normal

        ; SS_OWNERDRAW paints the whole field behind the edit and clear button.
        this.Frame := window.AddText("x" x " y" y " w" width " h" height " +0x400000D")
        draw.Add(this.Frame, ObjBindMethod(this, "DrawFrame"))
        this.Frame.OnEvent("Click", ObjBindMethod(this, "Focus"))
        editOptions := scrollable ? " Multi VScroll" : " -Multi +0x80"
        editBounds := "x" (x + padding) " y" (y + this.EditTop) " w" (width - padding - trailing) " h" editHeight
        this.Edit := window.AddEdit(editBounds " -Border -E0x200 +0x4000000" editOptions)
        this.Edit.SetFont("s10", "Segoe UI")
        this.Targets := [this.Frame, this.Edit]
        if placeholder != "" {
            ; Keep the hint outside the Edit's value so native selection skips it.
            this.Hint := window.AddText(editBounds " +0x4000200 Hidden", placeholder)
            this.Hint.SetFont("s10", "Segoe UI")
            this.Hint.OnEvent("Click", ObjBindMethod(this, "Focus"))
            this.Targets.Push(this.Hint)
        }
        if IsSet(onClear) {
            this.ClearTop := (height - 22) // 2
            this.ClearButton := window.AddText("x" (x + width - 23) " y" (y + this.ClearTop)
                " w20 h22 Center +0x200 +0x4000000 Hidden", Chr(0xE711))
            this.ClearButton.SetFont("s8", "Segoe MDL2 Assets")
            this.ClearButton.OnEvent("Click", onClear)
            if this.Tooltips
                this.Tooltips.Add(this.ClearButton, "Clear shortcut")
        }

        ; AutoHotkey inserts native children behind existing siblings.
        for control in this.Targets
            this.Raise(control)
        if this.ClearButton
            this.Raise(this.ClearButton)
        refresh := ObjBindMethod(this, "Refresh")
        this.Edit.OnCommand(0x100, refresh) ; EN_SETFOCUS
        this.Edit.OnCommand(0x200, refresh) ; EN_KILLFOCUS
        this.Refresh()
    }

    DrawFrame(control, drawItem) {
        dcOffset := A_PtrSize = 8 ? 32 : 24
        dc := NumGet(drawItem, dcOffset, "Ptr")
        colors := this.ActiveColors
        GuiTheme.PaintRoundedRect(dc, drawItem + dcOffset + A_PtrSize,
            Integer("0x" colors.Fill), Integer("0x" colors.Border), this.Backdrop)
        return true
    }

    Raise(control) {
        DllCall("SetWindowPos", "Ptr", control.Hwnd, "Ptr", 0, "Int", 0, "Int", 0,
            "Int", 0, "Int", 0, "UInt", 0x13) ; NOSIZE | NOMOVE | NOACTIVATE
    }

    Focus(*) {
        if !this.Edit.Enabled
            return
        if this.Capturing {
            ; Give the edit focus directly so dialog navigation doesn't select the capture prompt.
            DllCall("SetFocus", "Ptr", this.Edit.Hwnd, "Ptr")
            SendMessage(0x00B1, -1, 0, this.Edit.Hwnd) ; EM_SETSEL
        } else
            this.Edit.Focus()
    }

    Place(y, visible, layout := unset) {
        ownLayout := !IsSet(layout)
        if ownLayout
            layout := GuiLayout(this.Frame.Gui)
        layout.Place(this.Frame, y, visible)
        layout.Place(this.Edit, y + this.EditTop, visible)
        if this.Hint
            layout.Place(this.Hint, y + this.EditTop, visible && this.ShowHint)
        if this.ClearButton
            layout.Place(this.ClearButton, y + this.ClearTop, visible && this.HasValue)
        this.Shown := visible
        if ownLayout
            layout.Apply()
    }

    ; Set the display of a read-only shortcut field. Regular edits use Edit.Value.
    SetDisplay(value, enabled := true, capturing := false) {
        this.Edit.Enabled := enabled
        this.Capturing := capturing
        this.HasValue := value != ""
        this.ShowHint := !this.HasValue && !capturing
        if !this.HasOwnProp("FullText") || value != this.FullText {
            this.FullText := value
            this.FittedText := this.FitText(value)
            if this.Tooltips {
                for control in [this.Frame, this.Edit] {
                    this.Tooltips.Remove(control)
                    if this.FittedText != value
                        this.Tooltips.Add(control, value)
                }
            }
        }
        this.RefreshAccessories()
        this.Refresh()
    }

    RefreshAccessories() {
        if this.Hint
            this.Hint.Visible := this.Shown && this.ShowHint
        if this.ClearButton
            this.ClearButton.Visible := this.Shown && this.HasValue
    }

    Refresh(*) {
        focused := DllCall("GetFocus", "Ptr") = this.Edit.Hwnd
        state := !this.Edit.Enabled ? "Disabled" : this.Capturing ? "Capturing" : focused ? "Focused" : "Normal"
        if state != this.PaintedStyle {
            this.PaintedStyle := state
            colors := GuiInputField.Colors.%state%
            this.ActiveColors := colors
            this.Edit.Opt("Background" colors.Fill)
            this.Edit.SetFont("c" colors.Text)
            SendMessage(0x00D3, 3, 0, this.Edit.Hwnd) ; EM_SETMARGINS, with padding built into the frame.
            if this.Hint {
                this.Hint.Opt("Background" colors.Fill)
                this.Hint.SetFont("c" (state = "Disabled" ? colors.Text : "7F6B89"))
            }
            if this.ClearButton {
                this.ClearButton.Opt("Background" colors.Fill)
                this.ClearButton.SetFont("c" colors.Clear)
            }
            DllCall("InvalidateRect", "Ptr", this.Frame.Hwnd, "Ptr", 0, "Int", false)
        }
        if this.HasOwnProp("FullText") {
            ; Show the whole value on keyboard focus so it stays selectable.
            text := focused && !this.Capturing ? this.FullText : this.FittedText
            if this.Edit.Value != text
                this.Edit.Value := text
        }
    }

    FitText(text) {
        if text = ""
            return text
        hwnd := this.Edit.Hwnd
        bounds := Buffer(16)
        DllCall("GetClientRect", "Ptr", hwnd, "Ptr", bounds)
        width := NumGet(bounds, 8, "Int") - 1 ; Leave a pixel for the native caret.
        dc := DllCall("GetDC", "Ptr", hwnd, "Ptr")
        if !dc
            return text
        font := SendMessage(0x0031, 0, 0, hwnd) ; WM_GETFONT
        previousFont := DllCall("gdi32\SelectObject", "Ptr", dc, "Ptr", font, "Ptr")
        try {
            size := Buffer(8)
            length := StrLen(text)
            if !DllCall("gdi32\GetTextExtentExPointW", "Ptr", dc, "Str", text, "Int", length,
                "Int", width, "Int*", &fit := 0, "Ptr", 0, "Ptr", size, "Int") || fit = length
                return text
            ellipsis := Chr(0x2026)
            DllCall("gdi32\GetTextExtentPoint32W", "Ptr", dc, "Str", ellipsis, "Int", 1, "Ptr", size, "Int")
            widthWithEllipsis := Max(0, width - NumGet(size, 0, "Int"))
            DllCall("gdi32\GetTextExtentExPointW", "Ptr", dc, "Str", text, "Int", length,
                "Int", widthWithEllipsis, "Int*", &fit := 0, "Ptr", 0, "Ptr", size, "Int")
            return RTrim(SubStr(text, 1, fit)) ellipsis
        } finally {
            if previousFont
                DllCall("gdi32\SelectObject", "Ptr", dc, "Ptr", previousFont, "Ptr")
            DllCall("ReleaseDC", "Ptr", hwnd, "Ptr", dc)
        }
    }
}
