#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\GuiTheme.ahk

class ControlTooltips {
    __New(window, delayMs := 150) {
        commonControls := Buffer(8, 0)
        NumPut("UInt", 8, "UInt", 0xFF, commonControls)
        DllCall("comctl32\InitCommonControlsEx", "Ptr", commonControls)
        this.Owner := window.Hwnd
        this.Tools := Map()
        this.Hwnd := DllCall("CreateWindowExW", "UInt", 0x08000008,
            "Str", "tooltips_class32", "Ptr", 0, "UInt", 0x80000003,
            "Int", 0, "Int", 0, "Int", 0, "Int", 0,
            "Ptr", this.Owner, "Ptr", 0, "Ptr", 0, "Ptr", 0, "Ptr")
        if !this.Hwnd
            throw OSError(A_LastError, "Creating control tooltips")
        this.ApplyTheme()
        SendMessage(0x0403, 3, delayMs, this.Hwnd) ; TTM_SETDELAYTIME, TTDT_INITIAL
        SendMessage(0x0403, 1, delayMs, this.Hwnd) ; TTDT_RESHOW
        SendMessage(0x0403, 2, 6000, this.Hwnd) ; TTDT_AUTOPOP
        SendMessage(0x0418, 0, Round(260 * A_ScreenDPI / 96), this.Hwnd) ; max width
    }

    ApplyTheme() {
        theme := GuiTheme.TooltipStyle
        ; Disable the Windows visual style for this popup so its colors and margins take effect.
        DllCall("uxtheme\SetWindowTheme", "Ptr", this.Hwnd, "Str", "", "Str", "")
        SendMessage(0x0413, GuiTheme.ColorRef(theme.Fill), 0, this.Hwnd) ; TTM_SETTIPBKCOLOR
        SendMessage(0x0414, GuiTheme.ColorRef(theme.Text), 0, this.Hwnd) ; TTM_SETTIPTEXTCOLOR
        scale := DllCall("GetDpiForWindow", "Ptr", this.Hwnd, "UInt") / 96
        horizontal := Round(theme.PaddingX * scale)
        vertical := Round(theme.PaddingY * scale)
        margins := Buffer(16)
        NumPut("Int", horizontal, "Int", vertical, "Int", horizontal, "Int", vertical, margins)
        SendMessage(0x041A, 0, margins.Ptr, this.Hwnd) ; TTM_SETMARGIN

        this.Callback := CallbackCreate(ObjBindMethod(this, "WindowProc"), "Fast", 6)
        if !DllCall("comctl32\SetWindowSubclass", "Ptr", this.Hwnd,
            "Ptr", this.Callback, "UPtr", this.Callback, "UPtr", 0, "Int") {
            this.Destroy()
            throw Error("Could not apply the tooltip theme.")
        }
    }

    WindowProc(hwnd, message, wParam, lParam, subclassId, referenceData) {
        result := DllCall("comctl32\DefSubclassProc", "Ptr", hwnd, "UInt", message,
            "UPtr", wParam, "Ptr", lParam, "Ptr")
        ; On WM_WINDOWPOSCHANGED with SWP_SHOWWINDOW, round the final popup bounds.
        if message = 0x0047 && (NumGet(lParam, 2 * A_PtrSize + 16, "UInt") & 0x40)
            GuiTheme.RoundPanel(this, GuiTheme.TooltipStyle.Radius)
        return result
    }

    Add(control, text) {
        textBuffer := Buffer(StrPut(text, "UTF-16") * 2)
        StrPut(text, textBuffer, "UTF-16")
        info := Buffer(24 + 6 * A_PtrSize, 0) ; TOOLINFOW
        NumPut("UInt", info.Size, "UInt", 0x11, info) ; IDISHWND | SUBCLASS
        NumPut("Ptr", this.Owner, info, 8)
        NumPut("Ptr", control.Hwnd, info, 8 + A_PtrSize)
        NumPut("Ptr", textBuffer.Ptr, info, 24 + 3 * A_PtrSize)
        if !SendMessage(0x0432, 0, info.Ptr, this.Hwnd) ; TTM_ADDTOOLW
            throw Error("Could not attach a tooltip.")
        ; The native tooltip retains the string pointer while the tool is registered.
        this.Tools[control.Hwnd] := { Info: info, Text: textBuffer }
    }

    Remove(control) {
        if !this.Tools.Has(control.Hwnd)
            return
        entry := this.Tools[control.Hwnd]
        SendMessage(0x0433, 0, entry.Info.Ptr, this.Hwnd) ; TTM_DELTOOLW
        this.Tools.Delete(control.Hwnd)
    }

    Hide() {
        if this.Hwnd
            SendMessage(0x041C, 0, 0, this.Hwnd) ; TTM_POP
    }

    Destroy() {
        if this.Hwnd && DllCall("IsWindow", "Ptr", this.Hwnd, "Int")
            DllCall("DestroyWindow", "Ptr", this.Hwnd)
        this.Hwnd := 0
        if this.Callback
            CallbackFree(this.Callback)
        this.Callback := 0
        this.Tools.Clear()
    }
}
