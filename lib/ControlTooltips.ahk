#Requires AutoHotkey v2.0

class ControlTooltips {
    __New(window, delayMs := 1000) {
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
            throw OSError(A_LastError, "Creating toolbar tooltips")
        ; Initial hover and moving between icons both require a full second.
        SendMessage(0x0403, 3, delayMs, this.Hwnd) ; TTM_SETDELAYTIME, TTDT_INITIAL
        SendMessage(0x0403, 1, delayMs, this.Hwnd) ; TTDT_RESHOW
        SendMessage(0x0403, 2, 6000, this.Hwnd) ; TTDT_AUTOPOP
        SendMessage(0x0418, 0, Round(260 * A_ScreenDPI / 96), this.Hwnd) ; max width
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
            throw Error("Could not attach a toolbar tooltip.")
        ; The native tooltip retains the string pointer until the window is destroyed.
        this.Tools[control.Hwnd] := {Info: info, Text: textBuffer}
    }

    Hide() {
        if this.Hwnd
            SendMessage(0x041C, 0, 0, this.Hwnd) ; TTM_POP
    }

    Destroy() {
        if this.Hwnd && DllCall("IsWindow", "Ptr", this.Hwnd, "Int")
            DllCall("DestroyWindow", "Ptr", this.Hwnd)
        this.Hwnd := 0
        this.Tools.Clear()
    }
}
