#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\GuiTheme.ahk
#Include %A_LineFile%\..\GuiLayout.ahk

; A collapsible card whose body keeps its positions relative to the header.
class GuiSection {
    static HeaderHeight := 33

    __New(window, draw, tooltips, title, color, x, y, width, contentLeft, rightEdge, glyph, onToggle) {
        this.Title := title
        this.Color := color
        this.Top := y
        this.HeaderHeight := GuiSection.HeaderHeight
        this.BodyHeight := 0
        this.Expanded := true
        this.Controls := []
        this.Fields := []
        this.HeaderControls := []
        this.Tooltips := tooltips
        this.Background := window.AddText("x" x " y" y " w" width " h" this.HeaderHeight
            " +0x100 +0x4000000 Background" color, "")
        this.Background.OnEvent("Click", onToggle)
        icon := window.AddText("x" contentLeft " y" (y + 8) " w14 h16 Center +0x100 +0x200 Background" color, glyph)
        icon.SetFont("s9 c806A8A", "Segoe MDL2 Assets")
        icon.OnEvent("Click", onToggle)
        label := window.AddText("x" (contentLeft + 18) " y" (y + 8) " h16 +0x300 Background" color, title)
        label.SetFont("s9 c806A8A", "Segoe UI")
        label.OnEvent("Click", onToggle)
        this.ToggleButton := window.AddButton("x" (rightEdge - 24) " y" (y + 7) " w20 h20", "")
        this.ToggleButton.SetFont("s9", "Segoe MDL2 Assets")
        this.ToggleButton.OnEvent("Click", onToggle)
        draw.Add(this.ToggleButton, ObjBindMethod(this, "DrawToggle"))
        this.AddHeaderControl(icon)
        this.AddHeaderControl(label)
        this.AddHeaderControl(this.ToggleButton)
        this.RefreshToggle()
    }

    AddHeaderControl(control) {
        control.GetPos(, &y)
        this.HeaderControls.Push({Control: control, Offset: y - this.Top})
    }

    AddControl(control) {
        control.GetPos(, &y)
        this.Controls.Push({Control: control, Offset: y - this.Top})
    }

    AddField(field) {
        field.Frame.GetPos(, &y)
        this.Fields.Push({Field: field, Offset: y - this.Top})
    }

    Place(top, layout := unset) {
        ownLayout := !IsSet(layout)
        if ownLayout
            layout := GuiLayout(this.Background.Gui)
        this.Top := top
        this.Height := this.HeaderHeight + (this.Expanded ? this.BodyHeight : 0)
        layout.Place(this.Background, top, , this.Height, 8)
        for entry in this.HeaderControls
            layout.Place(entry.Control, top + entry.Offset)
        for entry in this.Controls
            layout.Place(entry.Control, top + entry.Offset, this.Expanded)
        for entry in this.Fields
            entry.Field.Place(top + entry.Offset, this.Expanded, layout)
        ; Keep nested cards and their controls above the outer background.
        layout.Lower(this.Background)
        if ownLayout
            layout.Apply()
    }

    RefreshToggle() {
        this.ToggleButton.Text := Chr(this.Expanded ? 0xE70E : 0xE70D)
        this.Tooltips.Remove(this.ToggleButton)
        this.Tooltips.Add(this.ToggleButton, (this.Expanded ? "Collapse " : "Expand ") this.Title)
    }

    DrawToggle(button, notification) {
        return GuiTheme.DrawUtilityButton(button, notification, true, , this.Color)
    }
}
