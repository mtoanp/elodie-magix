#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\GuiTheme.ahk
#Include %A_LineFile%\..\ControlTooltips.ahk
#Include %A_LineFile%\..\GuiInputField.ahk

class StarterSettingsPopup {
    static Width := 328
    static Height := 388
    static PositionColors := Map(
        "topl", { Fill: 0xF8EDF3, Hover: 0xF2DAE6, Pressed: 0xEBC9DA, Border: 0xE6CEDC, Accent: 0xA34F74 },
        "tr", { Fill: 0xF1EFF9, Hover: 0xE5DFF3, Pressed: 0xD8CFEA, Border: 0xD9D0E8, Accent: 0x76569F },
        "center", { Fill: 0xF9E4EE, Hover: 0xF2CADC, Pressed: 0xE8B4CB, Border: 0xE7C3D4, Accent: 0xA54871 },
        "bl", { Fill: 0xEDF6F2, Hover: 0xDDEEE5, Pressed: 0xCCE4D7, Border: 0xCEE3D7, Accent: 0x3D765A },
        "br", { Fill: 0xEBEFF8, Hover: 0xDDE5F4, Pressed: 0xCBD7EC, Border: 0xD1DCED, Accent: 0x52699C })

    __New(app) {
        this.App := app
        this.Visible := false
        this.HoldsSuspension := false
        this.Displayed := Map()
        this.EditorKeys := Map()
        this.Settings := app.Store.LoadStarterSettings()
        this.Window := Gui("+Owner" app.Window.Hwnd " +AlwaysOnTop +ToolWindow -Caption +0x2000000",
            "Today's message settings")
        this.Window.BackColor := "FFF8FB"
        this.Draw := GuiCustomDraw(this.Window)
        this.Tooltips := ControlTooltips(this.Window)
        frame := this.Window.AddText("x0 y0 w" StarterSettingsPopup.Width " h" StarterSettingsPopup.Height " +0x400000D"
        )
        this.Draw.Add(frame, ObjBindMethod(this, "DrawFrame"))
        this.Window.SetFont("s13 cC25478", "Segoe Script")
        this.Window.AddText("x18 y14 w220 h30 BackgroundFFF8FB", "Today's message")
        this.PreviewButton := this.Window.AddButton("x248 y12 w28 h28", Chr(0x25B6))
        this.PreviewButton.SetFont("s9", "Segoe UI Symbol")
        this.PreviewButton.OnEvent("Click", ObjBindMethod(this, "Preview"))
        this.Draw.Add(this.PreviewButton, (button, data) => GuiTheme.DrawUtilityButton(button, data, true))
        this.Tooltips.Add(this.PreviewButton, "Preview message")
        this.CloseButton := this.Window.AddButton("x282 y12 w28 h28", Chr(0xD7))
        this.CloseButton.SetFont("s12", "Segoe UI")
        this.CloseButton.OnEvent("Click", ObjBindMethod(this, "Hide"))
        this.Draw.Add(this.CloseButton, (button, data) => GuiTheme.DrawUtilityButton(button, data, true))
        this.Tooltips.Add(this.CloseButton, "Close options")
        this.Window.SetFont("s9 c806A8A", "Segoe UI")
        this.Window.AddText("x18 y58 w292 h18 BackgroundFFF8FB", "Position")
        this.PositionButtons := Map()
        for option in [["topl", "Top left", 18, 82], ["tr", "Top right", 168, 82],
        ["center", "Center", 93, 118], ["bl", "Bottom left", 18, 154], ["br", "Bottom right", 168, 154]] {
            button := this.Window.AddButton("x" option[3] " y" option[4] " w142 h30", option[2])
            button.OnEvent("Click", ObjBindMethod(this, "SelectPosition", option[1]))
            this.Draw.Add(button, ObjBindMethod(this, "DrawPosition", option[1]))
            this.PositionButtons[option[1]] := button
        }
        this.Window.AddText("x18 y200 w292 h1 BackgroundEEDFE9")
        this.Steppers := Map()
        this.AddStepper("Size", "StarterSize", 212)
        this.AddStepper("Duration", "StarterDuration", 260)
        this.AddStepper("Loop every", "StarterLoop", 308)
        this.Note := this.Window.AddText("x18 y358 w292 h16 Center c8863B8 BackgroundFFF8FB",
            "Enter or leave a field to save")
        this.Note.SetFont("s8", "Segoe UI")
        this.Window.OnEvent("Close", ObjBindMethod(this, "Hide"))
        this.Window.OnEvent("Escape", ObjBindMethod(this, "Cancel"))
        this.ActivateCallback := ObjBindMethod(this, "OnActivate")
        OnMessage(0x0006, this.ActivateCallback)
        this.KeyCallback := ObjBindMethod(this, "OnKeyDown")
        OnMessage(0x0100, this.KeyCallback)
        ; Native controls are inserted behind earlier siblings; keep the card below them.
        DllCall("SetWindowPos", "Ptr", frame.Hwnd, "Ptr", 1, "Int", 0, "Int", 0,
            "Int", 0, "Int", 0, "UInt", 0x13)
        this.Refresh()
    }

    AddStepper(label, key, y) {
        this.Window.SetFont("s10 c694395", "Segoe UI")
        this.Window.AddText("x18 y" y " w92 h32 +0x200 BackgroundFFF8FB", label)
        less := this.Window.AddButton("x116 y" y " w32 h32", Chr(0x2212))
        field := GuiInputField(this.Window, this.Draw, 154, y, 88, 32, "FFF8FB")
        field.Edit.Opt("Center")
        field.Edit.SetFont("s11 bold", "Segoe UI")
        unit := key = "StarterSize" ? "px" : key = "StarterLoop" ? "h" : "s"
        unitLabel := this.Window.AddText("x246 y" y " w24 h32 +0x200 BackgroundFFF8FB", unit)
        unitLabel.SetFont("s9 c8863B8", "Segoe UI")
        more := this.Window.AddButton("x278 y" y " w32 h32", "+")
        for button in [less, more] {
            button.SetFont("s14", "Segoe UI")
            this.Draw.Add(button, (control, data) => GuiTheme.DrawUtilityButton(control, data))
        }
        less.OnEvent("Click", ObjBindMethod(this, "Adjust", key, -1))
        more.OnEvent("Click", ObjBindMethod(this, "Adjust", key, 1))
        this.Steppers[key] := { Less: less, More: more, Value: field.Edit, Field: field, Unit: unitLabel }
        this.EditorKeys[field.Edit.Hwnd] := key
        field.Edit.OnCommand(0x200, ObjBindMethod(this, "Commit", key)) ; EN_KILLFOCUS
        field.Edit.OnEvent("Change", ObjBindMethod(this, "UpdateStepperButtons", key))
        help := key = "StarterLoop" ? "Hours: 1.5 = 1 hour 30 minutes. Use 0 for Off."
            : key = "StarterSize" ? "Square size in pixels." : "Duration in seconds."
        this.Tooltips.Add(field.Edit, help " Press Enter or leave the field to save.")
        if key = "StarterLoop" {
            this.Tooltips.Add(less, "Decrease loop delay by 1 hour")
            this.Tooltips.Add(more, "Increase loop delay by 1 hour")
        }
    }

    Show(anchor) {
        this.Refresh(false)
        this.Note.Text := "Enter or leave a field to save"
        this.Note.SetFont("c8863B8")
        this.Window.Show("Hide w" StarterSettingsPopup.Width " h" StarterSettingsPopup.Height)
        GuiTheme.RoundPanel(this.Window, 14)
        WinGetPos(, , &width, &height, this.Window.Hwnd)
        bounds := Buffer(16)
        if !DllCall("GetWindowRect", "Ptr", anchor.Hwnd, "Ptr", bounds)
            throw OSError(A_LastError, "Locating the heart button")
        monitor := DllCall("MonitorFromWindow", "Ptr", anchor.Hwnd, "UInt", 2, "Ptr")
        info := Buffer(40, 0)
        NumPut("UInt", info.Size, info)
        if !DllCall("GetMonitorInfoW", "Ptr", monitor, "Ptr", info)
            throw OSError(A_LastError, "Locating the message settings popup")
        left := NumGet(info, 20, "Int")
        top := NumGet(info, 24, "Int")
        right := NumGet(info, 28, "Int")
        bottom := NumGet(info, 32, "Int")
        gap := Round(6 * DllCall("GetDpiForWindow", "Ptr", anchor.Hwnd, "UInt") / 96)
        x := Max(left, Min(NumGet(bounds, 0, "Int"), right - width))
        y := NumGet(bounds, 12, "Int") + gap
        if y + height > bottom
            y := NumGet(bounds, 4, "Int") - height - gap
        y := Max(top, Min(y, bottom - height))
        DllCall("SetWindowPos", "Ptr", this.Window.Hwnd, "Ptr", -1, "Int", x, "Int", y,
            "Int", 0, "Int", 0, "UInt", 0x15) ; Keep physical screen coordinates; do not activate yet.
        this.Visible := true
        if !this.HoldsSuspension {
            this.PreviousSuspension := A_IsSuspended
            Suspend(true) ; Keep custom action shortcuts from consuming typed values.
            this.HoldsSuspension := true
        }
        this.Window.Show()
        this.PositionButtons[this.Settings["StarterPosition"]].Focus()
    }

    Refresh(preserveEdits := true) {
        this.Settings := this.App.Store.LoadStarterSettings()
        for key, row in this.Steppers {
            pending := this.Displayed.Has(key) && row.Value.Value != this.Displayed[key]
            if !preserveEdits || !pending
                this.SetInput(key, this.Settings[key])
            this.UpdateStepperButtons(key)
        }
        for , button in this.PositionButtons
            DllCall("RedrawWindow", "Ptr", button.Hwnd, "Ptr", 0, "Ptr", 0, "UInt", 0x101)
    }

    SetInput(key, value) {
        text := key = "StarterSize" ? String(value) : key = "StarterLoop"
            ? RTrim(RTrim(Format("{:.9f}", value / 3600000), "0"), ".") : this.App.FormatStarterDuration(value)
        this.Displayed[key] := text
        this.Steppers[key].Value.Value := text
    }

    TryParse(key, text, &value) {
        text := StrReplace(Trim(text), ",", ".")
        if key = "StarterSize" {
            if !RegExMatch(text, "^\d{1,9}$")
                return false
            value := Integer(text)
            return value > 0
        }
        if !RegExMatch(text, "^\d{1,10}(?:\.\d{1,9})?$")
            return false
        number := Float(text)
        value := Round(number * (key = "StarterLoop" ? 3600000 : 1000))
        return value <= 0xFFFFFFFF && (value > 0 || (key = "StarterLoop" && number = 0))
    }

    UpdateStepperButtons(key, *) {
        row := this.Steppers[key]
        valid := this.TryParse(key, row.Value.Value, &value)
        minimum := key = "StarterLoop" ? 0 : key = "StarterSize" ? 100 : 1000
        maximum := key = "StarterSize" ? 999999999 : 0xFFFFFFFF
        row.Less.Enabled := valid && value > minimum
        row.More.Enabled := valid && value < maximum
    }

    Commit(key, *) {
        row := this.Steppers[key]
        text := row.Value.Value
        if this.Displayed.Has(key) && text = this.Displayed[key]
            return true
        if !this.TryParse(key, text, &value) {
            this.Note.Text := key = "StarterSize" ? "Enter a positive whole number of pixels."
                : key = "StarterLoop" ? "Enter hours, for example 1.5 (0 = Off)." :
                    "Enter a positive duration in seconds."
            this.Note.SetFont("cB42318")
            return false
        }
        try {
            if value = this.App.Store.LoadStarterSettings()[key] {
                this.SetInput(key, value)
                return true
            }
            previous := this.Displayed.Get(key, "")
            this.Displayed[key] := text
            if this.Save(key, value)
                return true
            this.Displayed[key] := previous
        } catch as err {
            this.App.SetStatus("Today msgs update failed", true, err.Message)
            this.ShowSaveError()
        }
        return false
    }

    CommitInputs() {
        for key in this.Steppers {
            if !this.Commit(key)
                return false
        }
        return true
    }

    OnKeyDown(wParam, lParam, message, hwnd) {
        if this.EditorKeys.Has(hwnd) {
            if wParam = 13 {
                this.Commit(this.EditorKeys[hwnd])
                return 0
            }
            if wParam = 27 {
                this.Cancel()
                return 0
            }
        }
    }

    SelectPosition(position, *) {
        if this.CommitInputs()
            this.Save("StarterPosition", position)
    }

    Adjust(key, direction, *) {
        try {
            if !this.CommitInputs()
                return
            current := this.App.Store.LoadStarterSettings()[key]
            step := key = "StarterSize" ? 100 : key = "StarterLoop" ? 3600000 : 1000
            minimum := key = "StarterLoop" ? 0 : step
            maximum := key = "StarterSize" ? 999999999 : 0xFFFFFFFF
            if (direction < 0 && current <= minimum) || (direction > 0 && current >= maximum)
                return
            this.Save(key, Max(minimum, Min(maximum, current + direction * step)))
        } catch as err {
            this.App.SetStatus("Today msgs update failed", true, err.Message)
            this.ShowSaveError()
        }
    }

    Preview(*) {
        this.Tooltips.Hide()
        if this.CommitInputs()
            this.App.ShowTodayMessage()
    }

    Save(key, value, *) {
        if !this.App.SaveStarterSetting(key, value) {
            this.ShowSaveError()
            return false
        }
        this.Refresh()
        this.Note.Text := "Saved automatically"
        this.Note.SetFont("c358A5B")
        this.Raise()
        return true
    }

    Raise() {
        ; The click-through message is topmost too; keep these controls above its preview.
        if this.Visible
            DllCall("SetWindowPos", "Ptr", this.Window.Hwnd, "Ptr", -1, "Int", 0, "Int", 0,
                "Int", 0, "Int", 0, "UInt", 0x13)
    }

    ShowSaveError() {
        this.Note.Text := "Could not save changes. Try again."
        this.Note.SetFont("cB42318")
    }

    Hide(*) {
        this.CommitInputs()
        this.Visible := false
        this.Tooltips.Hide()
        this.Window.Hide()
        this.RestoreSuspension()
    }

    Cancel(*) {
        this.Refresh(false)
        this.Hide()
    }

    RestoreSuspension() {
        if this.HoldsSuspension {
            Suspend(this.PreviousSuspension)
            this.HoldsSuspension := false
        }
    }

    OnActivate(wParam, lParam, message, hwnd) {
        if this.Visible && hwnd = this.Window.Hwnd && (wParam & 0xFFFF) = 0
            this.Hide()
    }

    DrawFrame(control, drawItem) {
        dcOffset := A_PtrSize = 8 ? 32 : 24
        dc := NumGet(drawItem, dcOffset, "Ptr")
        GuiTheme.PaintRoundedRect(dc, drawItem + dcOffset + A_PtrSize, 0xFFF8FB, 0xE3CFE4, 0xFFF8FB, 14)
        return true
    }

    DrawPosition(position, button, notification) {
        if NumGet(notification, A_PtrSize = 8 ? 24 : 12, "UInt") != 1
            return 0
        dc := NumGet(notification, A_PtrSize = 8 ? 32 : 16, "Ptr")
        bounds := notification + (A_PtrSize = 8 ? 40 : 20)
        state := NumGet(notification, A_PtrSize = 8 ? 64 : 40, "UInt")
        selected := this.Settings["StarterPosition"] = position
        colors := StarterSettingsPopup.PositionColors[position]
        fill := selected ? ((state & 1) ? 0x9F3F60 : (state & 0x40) ? 0xB64A6E : 0xC25478)
            : (state & 1) ? colors.Pressed : (state & 0x40) ? colors.Hover : colors.Fill
        border := selected ? 0xA53F62 : (state & 0x10) ? colors.Accent : colors.Border
        savedDc := DllCall("gdi32\SaveDC", "Ptr", dc, "Int")
        try {
            GuiTheme.PaintRoundedRect(dc, bounds, fill, border, 0xFFF8FB, 8)
            font := SendMessage(0x0031, 0, 0, button.Hwnd)
            if font
                DllCall("gdi32\SelectObject", "Ptr", dc, "Ptr", font, "Ptr")
            DllCall("gdi32\SetBkMode", "Ptr", dc, "Int", 1)
            DllCall("gdi32\SetTextColor", "Ptr", dc, "UInt", GuiTheme.ColorRef(selected ? 0xFFFFFF : colors.Accent))
            DllCall("DrawTextW", "Ptr", dc, "Str", button.Text, "Int", -1, "Ptr", bounds, "UInt", 0x825)
        } finally {
            if savedDc
                DllCall("gdi32\RestoreDC", "Ptr", dc, "Int", savedDc)
        }
        return 4
    }

    Destroy() {
        OnMessage(0x0006, this.ActivateCallback, 0)
        OnMessage(0x0100, this.KeyCallback, 0)
        this.RestoreSuspension()
        this.Tooltips.Destroy()
        this.Draw.Destroy()
        this.Window.Destroy()
        this.Visible := false
    }
}
