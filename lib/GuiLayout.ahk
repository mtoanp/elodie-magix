#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\GuiTheme.ahk

; Move sibling controls together, then repaint their old and new bounds once.
class GuiLayout {
    __New(window) {
        this.Window := window
        this.Scale := DllCall("GetDpiForWindow", "Ptr", window.Hwnd, "UInt") / 96
        this.Changes := Map()
        this.Visibility := Map()
        this.Rounded := []
        this.Dirty := Buffer(16, 0)
        this.HasDirty := false
    }

    Place(control, y, visible := unset, height := unset, radius := unset) {
        bounds := Buffer(16)
        DllCall("GetWindowRect", "Ptr", control.Hwnd, "Ptr", bounds)
        DllCall("MapWindowPoints", "Ptr", 0, "Ptr", this.Window.Hwnd, "Ptr", bounds, "UInt", 2)
        x := NumGet(bounds, 0, "Int")
        oldY := NumGet(bounds, 4, "Int")
        width := NumGet(bounds, 8, "Int") - x
        oldHeight := NumGet(bounds, 12, "Int") - oldY
        oldVisible := !!(DllCall("GetWindowLongW", "Ptr", control.Hwnd, "Int", -16, "UInt") & 0x10000000)
        newY := Round(y * this.Scale)
        newHeight := IsSet(height) ? Max(1, Round(height * this.Scale)) : oldHeight
        newVisible := IsSet(visible) ? !!visible : oldVisible
        if IsSet(visible) && control.Visible != newVisible
            this.Visibility[control.Hwnd] := {Control: control, Visible: newVisible}
        if IsSet(radius)
            this.Rounded.Push({Control: control, Radius: radius})
        if oldY = newY && oldHeight = newHeight && oldVisible = newVisible
            return
        if oldVisible
            this.Include(x, oldY, width, oldHeight)
        if newVisible
            this.Include(x, newY, width, newHeight)
        flags := 0x11C ; NOACTIVATE | NOZORDER | NOREDRAW | NOCOPYBITS
        if oldVisible != newVisible
            flags |= newVisible ? 0x40 : 0x80 ; SHOWWINDOW / HIDEWINDOW
        this.Changes[control.Hwnd] := {X: x, Y: newY, Width: width, Height: newHeight,
            Flags: flags, After: 0}
    }

    Lower(control) {
        if !this.Changes.Has(control.Hwnd) {
            ; Z-order changes do not change the pixels of non-overlapping cards.
            this.Changes[control.Hwnd] := {X: 0, Y: 0, Width: 0, Height: 0,
                Flags: 0x1B, After: 1} ; NOACTIVATE | NOREDRAW | NOMOVE | NOSIZE
        } else {
            this.Changes[control.Hwnd].Flags &= ~0x4
            this.Changes[control.Hwnd].After := 1 ; HWND_BOTTOM
        }
    }

    Include(x, y, width, height) {
        if !this.HasDirty {
            NumPut("Int", x, "Int", y, "Int", x + width, "Int", y + height, this.Dirty)
            this.HasDirty := true
            return
        }
        NumPut("Int", Min(x, NumGet(this.Dirty, 0, "Int")),
            "Int", Min(y, NumGet(this.Dirty, 4, "Int")),
            "Int", Max(x + width, NumGet(this.Dirty, 8, "Int")),
            "Int", Max(y + height, NumGet(this.Dirty, 12, "Int")), this.Dirty)
    }

    Invalidate(control) {
        bounds := Buffer(16)
        DllCall("GetWindowRect", "Ptr", control.Hwnd, "Ptr", bounds)
        DllCall("MapWindowPoints", "Ptr", 0, "Ptr", this.Window.Hwnd, "Ptr", bounds, "UInt", 2)
        this.Include(NumGet(bounds, 0, "Int"), NumGet(bounds, 4, "Int"),
            NumGet(bounds, 8, "Int") - NumGet(bounds, 0, "Int"),
            NumGet(bounds, 12, "Int") - NumGet(bounds, 4, "Int"))
    }

    Apply(paint := true) {
        if this.Changes.Count {
            batch := DllCall("BeginDeferWindowPos", "Int", this.Changes.Count, "Ptr")
            if !batch
                throw OSError(A_LastError, "Starting a layout update")
            for hwnd, change in this.Changes {
                batch := DllCall("DeferWindowPos", "Ptr", batch, "Ptr", hwnd, "Ptr", change.After,
                    "Int", change.X, "Int", change.Y, "Int", change.Width, "Int", change.Height,
                    "UInt", change.Flags, "Ptr")
                if !batch
                    throw OSError(A_LastError, "Moving layout controls")
            }
            if !DllCall("EndDeferWindowPos", "Ptr", batch, "Int")
                throw OSError(A_LastError, "Completing a layout update")
        }
        ; Synchronize AHK's hidden-control state after the native visibility changes.
        ; ShowWindow does not repaint when the visibility already matches.
        for , entry in this.Visibility
            entry.Control.Visible := entry.Visible
        for entry in this.Rounded {
            if GuiTheme.RoundPanel(entry.Control, entry.Radius, false)
                this.Invalidate(entry.Control)
        }
        this.Changes.Clear()
        this.Visibility.Clear()
        this.Rounded := []
        if paint
            this.Paint()
    }

    Resize(width, height, workArea) {
        client := Buffer(16)
        DllCall("GetClientRect", "Ptr", this.Window.Hwnd, "Ptr", client)
        oldWidth := NumGet(client, 8, "Int")
        oldHeight := NumGet(client, 12, "Int")
        newWidth := Round(width * this.Scale)
        newHeight := Round(height * this.Scale)
        WinGetPos(&x, &y, &windowWidth, &windowHeight, this.Window.Hwnd)
        frameWidth := windowWidth - oldWidth
        frameHeight := windowHeight - oldHeight
        newY := Max(workArea.Top, Min(y, workArea.Bottom - newHeight - frameHeight))
        if oldWidth = newWidth && oldHeight = newHeight && y = newY
            return
        ; A top-level move must preserve/redraw its existing client pixels.
        ; NOREDRAW is only safe for the following size change at a fixed position.
        if y != newY {
            if !DllCall("SetWindowPos", "Ptr", this.Window.Hwnd, "Ptr", 0,
                "Int", x, "Int", newY, "Int", 0, "Int", 0, "UInt", 0x15, "Int")
                throw OSError(A_LastError, "Moving the settings window into the work area")
        }
        if oldWidth = newWidth && oldHeight = newHeight
            return
        ; Include the previous bottom corners when they become part of the client area.
        if oldWidth != newWidth
            this.Include(0, 0, Max(oldWidth, newWidth), Max(oldHeight, newHeight))
        else if oldHeight != newHeight {
            top := Max(0, Min(oldHeight, newHeight) - Round(28 * this.Scale))
            this.Include(0, top, newWidth, Max(oldHeight, newHeight) - top)
        }
        if !DllCall("SetWindowPos", "Ptr", this.Window.Hwnd, "Ptr", 0,
            "Int", 0, "Int", 0, "Int", newWidth + frameWidth, "Int", newHeight + frameHeight,
            "UInt", 0x1E, "Int") ; NOACTIVATE | NOZORDER | NOREDRAW | NOMOVE
            throw OSError(A_LastError, "Resizing the settings window")
        GuiTheme.RoundPanel(this.Window, 14, false)
    }

    Paint() {
        if this.HasDirty && DllCall("IsWindowVisible", "Ptr", this.Window.Hwnd, "Int") {
            ; INVALIDATE | ERASE | ALLCHILDREN | UPDATENOW, restricted to changed bounds.
            DllCall("RedrawWindow", "Ptr", this.Window.Hwnd, "Ptr", this.Dirty, "Ptr", 0, "UInt", 0x185)
        }
        this.HasDirty := false
    }
}
