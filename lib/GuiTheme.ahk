#Requires AutoHotkey v2.0

; Paint synchronously in the native notification instead of starting an OnNotify
; event thread, which AutoHotkey can skip during focus/capture changes.
class GuiCustomDraw {
    __New(window) {
        this.Hwnd := window.Hwnd
        this.Controls := Map()
        this.BackgroundBrush := 0
        this.BackgroundTexts := Map()
        this.Callback := CallbackCreate(ObjBindMethod(this, "WindowProc"), "Fast", 6)
        if !DllCall("comctl32\SetWindowSubclass", "Ptr", this.Hwnd,
            "Ptr", this.Callback, "UPtr", this.Callback, "UPtr", 0, "Int") {
            CallbackFree(this.Callback)
            this.Callback := 0
            throw Error("Could not initialize the settings theme.")
        }
    }

    Add(control, draw) {
        this.Controls[control.Hwnd] := {Control: control, Draw: draw}
    }

    SetBackground(path, width, canvasHeight, backdrop, cornerPath := "") {
        GuiTheme.StartGraphics()
        image := corner := bitmap := graphics := handle := 0
        try {
            scale := DllCall("GetDpiForWindow", "Ptr", this.Hwnd, "UInt") / 96
            width := Max(1, Round(width * scale))
            ; Pad to the largest section layout so the brush never tiles inside the window.
            canvasHeight := Max(1, Round(canvasHeight * scale))
            if path != "" {
                if DllCall("gdiplus\GdipLoadImageFromFile", "Str", path, "Ptr*", &image)
                    || DllCall("gdiplus\GdipGetImageWidth", "Ptr", image, "UInt*", &imageWidth := 0)
                    || DllCall("gdiplus\GdipGetImageHeight", "Ptr", image, "UInt*", &imageHeight := 0)
                    throw Error("Could not load the window background.")
                height := Max(1, Round(imageHeight * width / imageWidth))
                canvasHeight := Max(height, canvasHeight)
            }
            if cornerPath != "" {
                if DllCall("gdiplus\GdipLoadImageFromFile", "Str", cornerPath, "Ptr*", &corner)
                    || DllCall("gdiplus\GdipGetImageWidth", "Ptr", corner, "UInt*", &cornerWidth := 0)
                    || DllCall("gdiplus\GdipGetImageHeight", "Ptr", corner, "UInt*", &cornerHeight := 0)
                    throw Error("Could not load the corner image.")
                canvasHeight := Max(cornerHeight, canvasHeight)
            }
            if DllCall("gdiplus\GdipCreateBitmapFromScan0", "Int", width, "Int", canvasHeight,
                "Int", 0, "Int", 0x26200A, "Ptr", 0, "Ptr*", &bitmap)
                || DllCall("gdiplus\GdipGetImageGraphicsContext", "Ptr", bitmap, "Ptr*", &graphics)
                throw Error("Could not prepare the window background.")
            color := 0xFF000000 | Integer("0x" backdrop)
            DllCall("gdiplus\GdipGraphicsClear", "Ptr", graphics, "UInt", color)
            DllCall("gdiplus\GdipSetInterpolationMode", "Ptr", graphics, "Int", 7)
            DllCall("gdiplus\GdipSetPixelOffsetMode", "Ptr", graphics, "Int", 4)
            if image && DllCall("gdiplus\GdipDrawImageRectI", "Ptr", graphics, "Ptr", image,
                "Int", 0, "Int", 0, "Int", width, "Int", height)
                throw Error("Could not render the window background.")
            ; Composite at native pixel size after the background, below all UI controls.
            if corner && DllCall("gdiplus\GdipDrawImageRectI", "Ptr", graphics, "Ptr", corner,
                "Int", width - cornerWidth, "Int", 0, "Int", cornerWidth, "Int", cornerHeight)
                throw Error("Could not render the corner image.")
            if DllCall("gdiplus\GdipCreateHBITMAPFromBitmap", "Ptr", bitmap, "Ptr*", &handle, "UInt", color)
                throw Error("Could not cache the window background.")
            brush := DllCall("gdi32\CreatePatternBrush", "Ptr", handle, "Ptr")
            if !brush
                throw OSError(A_LastError, "Caching the window background")
            if this.BackgroundBrush
                DllCall("gdi32\DeleteObject", "Ptr", this.BackgroundBrush)
            this.BackgroundBrush := brush
        } finally {
            if graphics
                DllCall("gdiplus\GdipDeleteGraphics", "Ptr", graphics)
            if bitmap
                DllCall("gdiplus\GdipDisposeImage", "Ptr", bitmap)
            if image
                DllCall("gdiplus\GdipDisposeImage", "Ptr", image)
            if corner
                DllCall("gdiplus\GdipDisposeImage", "Ptr", corner)
            if handle
                DllCall("gdi32\DeleteObject", "Ptr", handle)
        }
    }

    WindowProc(hwnd, message, wParam, lParam, subclassId, referenceData) {
        switch message {
            case 0x0014: ; WM_ERASEBKGND paints the cached image below native child windows.
                if this.BackgroundBrush {
                    bounds := Buffer(16)
                    DllCall("GetClientRect", "Ptr", hwnd, "Ptr", bounds)
                    DllCall("gdi32\SetBrushOrgEx", "Ptr", wParam, "Int", 0, "Int", 0, "Ptr", 0)
                    DllCall("FillRect", "Ptr", wParam, "Ptr", bounds, "Ptr", this.BackgroundBrush)
                    return 1
                }
            case 0x0138: ; WM_CTLCOLORSTATIC aligns transparent labels with the same background.
                if this.BackgroundBrush && this.BackgroundTexts.Has(lParam) {
                    DllCall("comctl32\DefSubclassProc", "Ptr", hwnd, "UInt", message,
                        "UPtr", wParam, "Ptr", lParam, "Ptr")
                    origin := Buffer(8, 0)
                    DllCall("MapWindowPoints", "Ptr", lParam, "Ptr", hwnd, "Ptr", origin, "UInt", 1)
                    DllCall("gdi32\SetBrushOrgEx", "Ptr", wParam,
                        "Int", -NumGet(origin, 0, "Int"), "Int", -NumGet(origin, 4, "Int"), "Ptr", 0)
                    return this.BackgroundBrush
                }
            case 0x002B: ; WM_DRAWITEM, for the input frames.
                controlHwnd := NumGet(lParam, A_PtrSize = 8 ? 24 : 20, "Ptr")
            case 0x004E: ; WM_NOTIFY
                if NumGet(lParam, 2 * A_PtrSize, "Int") = -12 ; NM_CUSTOMDRAW
                    controlHwnd := NumGet(lParam, 0, "Ptr")
        }
        if IsSet(controlHwnd) && this.Controls.Has(controlHwnd) {
            entry := this.Controls[controlHwnd]
            ; Message checks could otherwise repaint this control halfway through its own paint.
            ; A Fast callback shares the interrupted thread, so restore its setting afterwards.
            previous := Critical(-1)
            try return entry.Draw.Call(entry.Control, lParam)
            finally Critical(previous)
        }
        return DllCall("comctl32\DefSubclassProc", "Ptr", hwnd, "UInt", message,
            "UPtr", wParam, "Ptr", lParam, "Ptr")
    }

    Destroy() {
        if !this.Callback
            return
        if DllCall("IsWindow", "Ptr", this.Hwnd, "Int")
            DllCall("comctl32\RemoveWindowSubclass", "Ptr", this.Hwnd,
                "Ptr", this.Callback, "UPtr", this.Callback, "Int")
        CallbackFree(this.Callback)
        this.Callback := 0
        this.Controls.Clear()
        this.BackgroundTexts.Clear()
        if this.BackgroundBrush {
            DllCall("gdi32\DeleteObject", "Ptr", this.BackgroundBrush)
            this.BackgroundBrush := 0
        }
    }
}

class GuiTheme {
    static UtilityButtonColors := {Fill: 0xF4EFF8, Hover: 0xE9DFF2, Pressed: 0xD6C9E6,
        Border: 0xD9CBEA, Accent: 0x8054A8}
    static AddMappingButtonColors := {Hover: 0xD0EBD8, Pressed: 0xB8DFC7, Accent: 0x26724B}
    static RemoveMappingButtonColors := {Hover: 0xF8DDE4, Pressed: 0xF3C9D3, Accent: 0xB84259}
    static CloseButtonColors := {Hover: 0xF2CADC, Pressed: 0xE8B4CB,
        Border: 0xE7C3D4, Accent: 0xA54871}
    static TooltipStyle := {Fill: 0xF3E9FC, Text: 0x543076, Radius: 7, PaddingX: 10, PaddingY: 6}
    static StatusTextColors := Map("guide", 0x694395, "success", 0x226044, "error", 0xB42318)
    static ShortcutHintColors := [
        {Fill: 0xEBE1F7, Text: 0x694395},
        {Fill: 0xE7EAF7, Text: 0x475782}]
    static WindowBorderColor := 0xE3CFE4
    static GraphicsToken := 0

    ; For dialogs that keep the native title bar instead of GuiTitleBar.
    static BlendTitleBar(window) {
        color := this.ColorRef(Integer("0x" window.BackColor))
        ; Match the native border and caption to the client background, including
        ; the area behind the close button. Windows 10 keeps its native colors
        ; when DWM rejects these Windows 11 attributes.
        for attribute in [34, 35] ; DWMWA_BORDER_COLOR, DWMWA_CAPTION_COLOR
            DllCall("dwmapi\DwmSetWindowAttribute", "Ptr", window.Hwnd, "UInt", attribute,
                "UInt*", &color, "UInt", 4, "Int")
        ; Caption text only; Windows controls the native close-button glyph.
        textColor := this.ColorRef(this.UtilityButtonColors.Accent)
        DllCall("dwmapi\DwmSetWindowAttribute", "Ptr", window.Hwnd, "UInt", 36, ; DWMWA_TEXT_COLOR
            "UInt*", &textColor, "UInt", 4, "Int")
    }

    ; Windows 11 composites antialiased corners; window regions have hard pixel edges.
    ; Returns true when Windows draws the corners and border.
    static RoundWindow(window, radius := 14, redraw := true) {
        static CornerPreference := 33, BorderColor := 34, RoundCorners := 2
        if !DllCall("dwmapi\DwmSetWindowAttribute", "Ptr", window.Hwnd, "UInt", CornerPreference,
            "Int*", RoundCorners, "UInt", 4, "Int") {
            DllCall("dwmapi\DwmSetWindowAttribute", "Ptr", window.Hwnd, "UInt", BorderColor,
                "UInt*", this.ColorRef(this.WindowBorderColor), "UInt", 4, "Int")
            return true
        }
        this.RoundPanel(window, radius, redraw) ; Windows 10
        return false
    }

    static RoundPanel(control, radius := 8, redraw := true) {
        bounds := Buffer(16)
        if !DllCall("GetClientRect", "Ptr", control.Hwnd, "Ptr", bounds, "Int")
            throw OSError(A_LastError, "Reading panel bounds")
        diameter := Round(radius * 2 * DllCall("GetDpiForWindow", "Ptr", control.Hwnd, "UInt") / 96)
        region := DllCall("gdi32\CreateRoundRectRgn", "Int", 0, "Int", 0,
            "Int", NumGet(bounds, 8, "Int") + 1, "Int", NumGet(bounds, 12, "Int") + 1,
            "Int", diameter, "Int", diameter, "Ptr")
        if !region
            throw OSError(A_LastError, "Rounding a panel")
        current := DllCall("gdi32\CreateRectRgn", "Int", 0, "Int", 0, "Int", 0, "Int", 0, "Ptr")
        same := current && DllCall("GetWindowRgn", "Ptr", control.Hwnd, "Ptr", current, "Int")
            && DllCall("gdi32\EqualRgn", "Ptr", region, "Ptr", current, "Int")
        if current
            DllCall("gdi32\DeleteObject", "Ptr", current)
        if same {
            DllCall("gdi32\DeleteObject", "Ptr", region)
            return false
        }
        if !DllCall("SetWindowRgn", "Ptr", control.Hwnd, "Ptr", region, "Int", redraw, "Int") {
            errorCode := A_LastError
            DllCall("gdi32\DeleteObject", "Ptr", region)
            throw OSError(errorCode, "Applying rounded panel corners")
        }
        ; Windows owns the region after SetWindowRgn succeeds.
        return true
    }

    static StartGraphics() {
        if this.GraphicsToken
            return
        module := DllCall("LoadLibraryW", "Str", "gdiplus.dll", "Ptr")
        if !module
            throw OSError(A_LastError, "Loading GDI+")
        startup := Buffer(A_PtrSize = 8 ? 24 : 16, 0)
        NumPut("UInt", 1, startup)
        if DllCall("gdiplus\GdiplusStartup", "UPtr*", &token := 0, "Ptr", startup, "Ptr", 0) {
            DllCall("FreeLibrary", "Ptr", module)
            throw Error("Could not start GDI+.")
        }
        this.GraphicsToken := token
        this.GraphicsModule := module
        OnExit(ObjBindMethod(this, "StopGraphics"))
    }

    static StopGraphics(*) {
        DllCall("gdiplus\GdiplusShutdown", "UPtr", this.GraphicsToken)
        DllCall("FreeLibrary", "Ptr", this.GraphicsModule)
        this.GraphicsToken := 0
    }

    static PaintRoundedRect(dc, bounds, fill, border, backdrop := unset, radius := 9) {
        this.StartGraphics()
        x := NumGet(bounds, 0, "Int")
        y := NumGet(bounds, 4, "Int")
        width := NumGet(bounds, 8, "Int") - x
        height := NumGet(bounds, 12, "Int") - y
        scale := A_ScreenDPI / 96
        stroke := Max(1, scale)
        left := x + stroke / 2
        top := y + stroke / 2
        right := x + width - stroke / 2
        bottom := y + height - stroke / 2
        diameter := Min(radius * 2 * scale, right - left, bottom - top)
        graphics := brush := path := pen := 0
        try {
            if DllCall("gdiplus\GdipCreateFromHDC", "Ptr", dc, "Ptr*", &graphics)
                || DllCall("gdiplus\GdipCreateSolidFill", "UInt", 0xFF000000 | (IsSet(backdrop) ? backdrop : fill), "Ptr*", &brush)
                || DllCall("gdiplus\GdipCreatePath", "Int", 0, "Ptr*", &path)
                || DllCall("gdiplus\GdipCreatePen1", "UInt", 0xFF000000 | border,
                    "Float", stroke, "Int", 2, "Ptr*", &pen)
                throw Error("Could not prepare the rounded control.")

            if IsSet(backdrop)
                DllCall("gdiplus\GdipFillRectangleI", "Ptr", graphics, "Ptr", brush,
                    "Int", x, "Int", y, "Int", width, "Int", height)
            DllCall("gdiplus\GdipSetSmoothingMode", "Ptr", graphics, "Int", 4) ; AntiAlias
            DllCall("gdiplus\GdipSetPixelOffsetMode", "Ptr", graphics, "Int", 4) ; Half-pixel sampling
            corners := [[left, top, 180], [right - diameter, top, 270],
                [right - diameter, bottom - diameter, 0], [left, bottom - diameter, 90]]
            for corner in corners
                DllCall("gdiplus\GdipAddPathArc", "Ptr", path, "Float", corner[1], "Float", corner[2],
                    "Float", diameter, "Float", diameter, "Float", corner[3], "Float", 90)
            DllCall("gdiplus\GdipClosePathFigure", "Ptr", path)
            DllCall("gdiplus\GdipSetSolidFillColor", "Ptr", brush, "UInt", 0xFF000000 | fill)
            DllCall("gdiplus\GdipFillPath", "Ptr", graphics, "Ptr", brush, "Ptr", path)
            DllCall("gdiplus\GdipDrawPath", "Ptr", graphics, "Ptr", pen, "Ptr", path)
        } finally {
            if pen
                DllCall("gdiplus\GdipDeletePen", "Ptr", pen)
            if path
                DllCall("gdiplus\GdipDeletePath", "Ptr", path)
            if brush
                DllCall("gdiplus\GdipDeleteBrush", "Ptr", brush)
            if graphics
                DllCall("gdiplus\GdipDeleteGraphics", "Ptr", graphics)
        }
    }

    ; Custom-paint a native push button so its colors also work with Windows
    ; visual styles. The control retains its normal keyboard/default-button behavior.
    static DrawSaveButton(button, notification, needsSave := false) {
        stageOffset := A_PtrSize = 8 ? 24 : 12
        if NumGet(notification, stageOffset, "UInt") != 1 ; CDDS_PREPAINT
            return 0
        dc := NumGet(notification, A_PtrSize = 8 ? 32 : 16, "Ptr")
        rectOffset := A_PtrSize = 8 ? 40 : 20
        paintState := NumGet(notification, A_PtrSize = 8 ? 64 : 40, "UInt")
        bounds := Buffer(16)
        DllCall("RtlMoveMemory", "Ptr", bounds, "Ptr", notification + rectOffset, "UPtr", 16)
        savedDc := DllCall("gdi32\SaveDC", "Ptr", dc, "Int")
        try {
            background := !button.Enabled ? 0xEDF2ED
                : needsSave ? ((paintState & 1) ? 0x124E35
                    : (paintState & 0x40) ? 0x218354 : 0x176B45)
                : (paintState & 1) ? 0xCBDDCE : (paintState & 0x40) ? 0xD8EEDC : 0xE4F4E6
            border := needsSave ? 0x10452D : (paintState & 0x10) ? 0xC25478 : 0xB9D7C0
            this.PaintRoundedRect(dc, bounds, background, border, 0xFFF8FB)
            fontHandle := SendMessage(0x0031, 0, 0, button.Hwnd) ; WM_GETFONT
            if fontHandle
                DllCall("gdi32\SelectObject", "Ptr", dc, "Ptr", fontHandle, "Ptr")
            DllCall("gdi32\SetBkMode", "Ptr", dc, "Int", 1) ; TRANSPARENT
            DllCall("gdi32\SetTextColor", "Ptr", dc,
                "UInt", this.ColorRef(!button.Enabled ? 0xA8989D : needsSave ? 0xFFFFFF : 0xC25478))
            this.DrawIconLabel(dc, bounds, button.Text, Chr(0x2665), "Segoe UI Symbol", fontHandle)
        } finally {
            if savedDc
                DllCall("gdi32\RestoreDC", "Ptr", dc, "Int", savedDc)
        }
        return 4 ; CDRF_SKIPDEFAULT
    }

    static DrawUtilityButton(button, notification, circular := false, mappingColors := unset, backdrop := "FFF8FB") {
        stageOffset := A_PtrSize = 8 ? 24 : 12
        if NumGet(notification, stageOffset, "UInt") != 1
            return 0
        dc := NumGet(notification, A_PtrSize = 8 ? 32 : 16, "Ptr")
        rectOffset := A_PtrSize = 8 ? 40 : 20
        paintState := NumGet(notification, A_PtrSize = 8 ? 64 : 40, "UInt")
        bounds := Buffer(16)
        DllCall("RtlMoveMemory", "Ptr", bounds, "Ptr", notification + rectOffset, "UPtr", 16)
        left := NumGet(bounds, 0, "Int")
        top := NumGet(bounds, 4, "Int")
        right := NumGet(bounds, 8, "Int")
        bottom := NumGet(bounds, 12, "Int")
        savedDc := DllCall("gdi32\SaveDC", "Ptr", dc, "Int")
        try {
            backdrop := Integer("0x" backdrop)
            if circular || IsSet(mappingColors) {
                brush := DllCall("gdi32\GetStockObject", "Int", 18, "Ptr")
                DllCall("gdi32\SelectObject", "Ptr", dc, "Ptr", brush, "Ptr")
                DllCall("gdi32\SetDCBrushColor", "Ptr", dc, "UInt", this.ColorRef(backdrop))
                DllCall("FillRect", "Ptr", dc, "Ptr", bounds, "Ptr", brush)
            }
            if IsSet(mappingColors) {
                this.DrawMappingGlyph(button, dc, left, top, right, bottom, paintState, mappingColors)
                return 4
            }

            colors := this.UtilityButtonColors
            background := !button.Enabled ? 0xF1EEF5
                : (paintState & 1) ? colors.Pressed
                : (paintState & 0x40) ? colors.Hover : colors.Fill
            border := ((paintState & 0x10) || (circular && (paintState & 0x40)))
                ? colors.Accent : colors.Border
            if circular {
                pen := DllCall("gdi32\GetStockObject", "Int", 19, "Ptr")
                DllCall("gdi32\SelectObject", "Ptr", dc, "Ptr", pen, "Ptr")
                DllCall("gdi32\SetDCBrushColor", "Ptr", dc, "UInt", this.ColorRef(background))
                DllCall("gdi32\SetDCPenColor", "Ptr", dc, "UInt", this.ColorRef(border))
                this.DrawCircle(dc, left, top, right, bottom)
            } else
                this.PaintRoundedRect(dc, bounds, background, border, backdrop)
            fontHandle := SendMessage(0x0031, 0, 0, button.Hwnd)
            if fontHandle
                DllCall("gdi32\SelectObject", "Ptr", dc, "Ptr", fontHandle, "Ptr")
            DllCall("gdi32\SetBkMode", "Ptr", dc, "Int", 1)
            DllCall("gdi32\SetTextColor", "Ptr", dc,
                "UInt", this.ColorRef(button.Enabled ? colors.Accent : 0xA8989D))
            DllCall("DrawTextW", "Ptr", dc, "Str", button.Text,
                "Int", -1, "Ptr", bounds, "UInt", 0x825)
        } finally {
            if savedDc
                DllCall("gdi32\RestoreDC", "Ptr", dc, "Int", savedDc)
        }
        return 4
    }

    static DrawCloseButton(button, notification, backgroundBrush := 0) {
        if NumGet(notification, A_PtrSize = 8 ? 24 : 12, "UInt") != 1
            return 0
        dc := NumGet(notification, A_PtrSize = 8 ? 32 : 16, "Ptr")
        bounds := notification + (A_PtrSize = 8 ? 40 : 20)
        state := NumGet(notification, A_PtrSize = 8 ? 64 : 40, "UInt")
        colors := this.CloseButtonColors
        fill := (state & 1) ? colors.Pressed : (state & 0x40) ? colors.Hover : 0xFFF8FB
        border := (state & 0x41) ? ((state & 0x10) ? colors.Accent : colors.Border) : 0xFFF8FB
        if backgroundBrush {
            ; Continue the window image beneath the button, including its rounded corners.
            origin := Buffer(8, 0)
            parent := DllCall("GetParent", "Ptr", button.Hwnd, "Ptr")
            DllCall("MapWindowPoints", "Ptr", button.Hwnd, "Ptr", parent, "Ptr", origin, "UInt", 1)
            previousOrigin := Buffer(8)
            DllCall("gdi32\SetBrushOrgEx", "Ptr", dc,
                "Int", -NumGet(origin, 0, "Int"), "Int", -NumGet(origin, 4, "Int"), "Ptr", previousOrigin)
            DllCall("FillRect", "Ptr", dc, "Ptr", bounds, "Ptr", backgroundBrush)
            DllCall("gdi32\SetBrushOrgEx", "Ptr", dc,
                "Int", NumGet(previousOrigin, 0, "Int"), "Int", NumGet(previousOrigin, 4, "Int"), "Ptr", 0)
            if state & 0x41
                this.PaintRoundedRect(dc, bounds, fill, border, , 10)
        } else
            this.PaintRoundedRect(dc, bounds, fill, border, 0xFFF8FB, 10)
        scale := DllCall("GetDpiForWindow", "Ptr", button.Hwnd, "UInt") / 96
        centerX := (NumGet(bounds, 0, "Int") + NumGet(bounds, 8, "Int")) / 2
        centerY := (NumGet(bounds, 4, "Int") + NumGet(bounds, 12, "Int")) / 2
        half := 5 * scale
        graphics := pen := 0
        try {
            if DllCall("gdiplus\GdipCreateFromHDC", "Ptr", dc, "Ptr*", &graphics)
                || DllCall("gdiplus\GdipCreatePen1", "UInt", 0xFF000000 | colors.Accent,
                    "Float", 1.8 * scale, "Int", 2, "Ptr*", &pen)
                throw Error("Could not draw the close button.")
            DllCall("gdiplus\GdipSetSmoothingMode", "Ptr", graphics, "Int", 4)
            DllCall("gdiplus\GdipSetPixelOffsetMode", "Ptr", graphics, "Int", 4)
            DllCall("gdiplus\GdipSetPenLineCap197819", "Ptr", pen, "Int", 2, "Int", 2, "Int", 0)
            DllCall("gdiplus\GdipDrawLine", "Ptr", graphics, "Ptr", pen,
                "Float", centerX - half, "Float", centerY - half, "Float", centerX + half, "Float", centerY + half)
            DllCall("gdiplus\GdipDrawLine", "Ptr", graphics, "Ptr", pen,
                "Float", centerX + half, "Float", centerY - half, "Float", centerX - half, "Float", centerY + half)
        } finally {
            if pen
                DllCall("gdiplus\GdipDeletePen", "Ptr", pen)
            if graphics
                DllCall("gdiplus\GdipDeleteGraphics", "Ptr", graphics)
        }
        return 4
    }

    static DrawCircle(dc, left, top, right, bottom) {
        diameter := Min(right - left, bottom - top)
        left += (right - left - diameter) // 2
        top += (bottom - top - diameter) // 2
        DllCall("gdi32\Ellipse", "Ptr", dc, "Int", left, "Int", top,
            "Int", left + diameter, "Int", top + diameter)
    }

    static DrawMappingGlyph(button, dc, left, top, right, bottom, paintState, colors) {
        if button.Enabled && (paintState & 0x41) { ; CDIS_SELECTED | CDIS_HOT
            pen := DllCall("gdi32\GetStockObject", "Int", 8, "Ptr") ; NULL_PEN
            DllCall("gdi32\SelectObject", "Ptr", dc, "Ptr", pen, "Ptr")
            fill := (paintState & 1) ? colors.Pressed : colors.Hover
            DllCall("gdi32\SetDCBrushColor", "Ptr", dc, "UInt", this.ColorRef(fill))
            this.DrawCircle(dc, left, top, right, bottom)
        }

        accent := button.Enabled ? colors.Accent : 0xA8989D
        DllCall("gdi32\SetDCBrushColor", "Ptr", dc, "UInt", this.ColorRef(accent))
        length := Round(8 * A_ScreenDPI / 96)
        stroke := Max(1, Round(2 * A_ScreenDPI / 96))
        centerX := (left + right) // 2
        centerY := (top + bottom) // 2
        DllCall("gdi32\PatBlt", "Ptr", dc, "Int", centerX - length // 2, "Int", centerY - stroke // 2,
            "Int", length, "Int", stroke, "UInt", 0x00F00021) ; PATCOPY
        if button.Text = "+"
            DllCall("gdi32\PatBlt", "Ptr", dc, "Int", centerX - stroke // 2, "Int", centerY - length // 2,
                "Int", stroke, "Int", length, "UInt", 0x00F00021)
    }

    static DrawIconLabel(dc, bounds, text, glyph, iconFontName, textFont) {
        iconFont := DllCall("gdi32\CreateFontW", "Int", -Round(12 * A_ScreenDPI / 72),
            "Int", 0, "Int", 0, "Int", 0, "Int", 400, "UInt", 0, "UInt", 0,
            "UInt", 0, "UInt", 1, "UInt", 0, "UInt", 0, "UInt", 5, "UInt", 0,
            "Str", iconFontName, "Ptr")
        if !iconFont
            throw OSError(A_LastError, "Creating a button icon font")
        previousFont := 0
        try {
            textSize := Buffer(8)
            DllCall("gdi32\GetTextExtentPoint32W", "Ptr", dc, "Str", text,
                "Int", StrLen(text), "Ptr", textSize)
            textWidth := NumGet(textSize, 0, "Int")
            previousFont := DllCall("gdi32\SelectObject", "Ptr", dc, "Ptr", iconFont, "Ptr")
            iconSize := Buffer(8)
            DllCall("gdi32\GetTextExtentPoint32W", "Ptr", dc, "Str", glyph, "Int", 1, "Ptr", iconSize)
            iconWidth := NumGet(iconSize, 0, "Int")
            if textFont
                DllCall("gdi32\SelectObject", "Ptr", dc, "Ptr", textFont, "Ptr")
            gap := Round(6 * A_ScreenDPI / 96)
            left := NumGet(bounds, 0, "Int")
            right := NumGet(bounds, 8, "Int")
            iconLeft := left + ((right - left - iconWidth - gap - textWidth) // 2)
            iconBounds := Buffer(16)
            DllCall("RtlMoveMemory", "Ptr", iconBounds, "Ptr", bounds, "UPtr", 16)
            NumPut("Int", iconLeft, iconBounds, 0)
            textBounds := Buffer(16)
            DllCall("RtlMoveMemory", "Ptr", textBounds, "Ptr", bounds, "UPtr", 16)
            NumPut("Int", iconLeft + iconWidth + gap, textBounds, 0)
            DllCall("gdi32\SelectObject", "Ptr", dc, "Ptr", iconFont, "Ptr")
            DllCall("DrawTextW", "Ptr", dc, "Str", glyph, "Int", -1, "Ptr", iconBounds, "UInt", 0x824)
            if textFont
                DllCall("gdi32\SelectObject", "Ptr", dc, "Ptr", textFont, "Ptr")
            DllCall("DrawTextW", "Ptr", dc, "Str", text, "Int", -1, "Ptr", textBounds, "UInt", 0x824)
        } finally {
            if previousFont
                DllCall("gdi32\SelectObject", "Ptr", dc, "Ptr", previousFont, "Ptr")
            DllCall("gdi32\DeleteObject", "Ptr", iconFont)
        }
    }

    static DrawStatus(button, notification, tone := "idle", background := "FFF8FB", hints := unset) {
        stageOffset := A_PtrSize = 8 ? 24 : 12
        if NumGet(notification, stageOffset, "UInt") != 1
            return 0
        dc := NumGet(notification, A_PtrSize = 8 ? 32 : 16, "Ptr")
        rectOffset := A_PtrSize = 8 ? 40 : 20
        bounds := Buffer(16)
        DllCall("RtlMoveMemory", "Ptr", bounds, "Ptr", notification + rectOffset, "UPtr", 16)
        text := button.Text
        savedDc := DllCall("gdi32\SaveDC", "Ptr", dc, "Int")
        try {
            brush := DllCall("gdi32\GetStockObject", "Int", 18, "Ptr")
            DllCall("gdi32\SelectObject", "Ptr", dc, "Ptr", brush, "Ptr")
            DllCall("gdi32\SetDCBrushColor", "Ptr", dc, "UInt", this.ColorRef(Integer("0x" background)))
            DllCall("FillRect", "Ptr", dc, "Ptr", bounds, "Ptr", brush)
            fontHandle := SendMessage(0x0031, 0, 0, button.Hwnd)
            if fontHandle
                DllCall("gdi32\SelectObject", "Ptr", dc, "Ptr", fontHandle, "Ptr")
            DllCall("gdi32\SetBkMode", "Ptr", dc, "Int", 1)
            if tone = "idle" && text != "" && IsSet(hints) {
                this.DrawShortcutHints(dc, bounds, hints)
            } else {
                textRight := NumGet(bounds, 8, "Int") - Round(8 * A_ScreenDPI / 96)
                NumPut("Int", textRight, bounds, 8)
                color := this.StatusTextColors.Get(tone, 0x667085)
                DllCall("gdi32\SetTextColor", "Ptr", dc, "UInt", this.ColorRef(color))
                DllCall("DrawTextW", "Ptr", dc, "Str", text, "Int", -1, "Ptr", bounds, "UInt", 0x8826)
            }
        } finally {
            if savedDc
                DllCall("gdi32\RestoreDC", "Ptr", dc, "Int", savedDc)
        }
        return 4
    }

    static DrawShortcutHints(dc, bounds, hints) {
        scale := A_ScreenDPI / 96
        padding := Round(4 * scale)
        inset := Round(3 * scale)
        diameter := Round(8 * scale)
        minLeft := NumGet(bounds, 0, "Int")
        top := NumGet(bounds, 4, "Int") + inset
        right := NumGet(bounds, 8, "Int") - padding
        bottom := NumGet(bounds, 12, "Int") - inset
        textSize := Buffer(8, 0)
        textBounds := Buffer(16)
        pen := DllCall("gdi32\GetStockObject", "Int", 8, "Ptr") ; NULL_PEN
        DllCall("gdi32\SelectObject", "Ptr", dc, "Ptr", pen, "Ptr")
        ; Measure from the right so both shortcuts follow the toolbar alignment.
        Loop hints.Length {
            index := hints.Length - A_Index + 1
            text := hints[index]
            colors := this.ShortcutHintColors[index]
            DllCall("gdi32\GetTextExtentPoint32W", "Ptr", dc, "Str", text, "Int", StrLen(text), "Ptr", textSize)
            left := Max(minLeft, right - NumGet(textSize, 0, "Int") - 2 * padding - 1)
            DllCall("gdi32\SetDCBrushColor", "Ptr", dc, "UInt", this.ColorRef(colors.Fill))
            DllCall("gdi32\RoundRect", "Ptr", dc, "Int", left, "Int", top,
                "Int", right, "Int", bottom, "Int", diameter, "Int", diameter)
            NumPut("Int", left + padding, "Int", top, "Int", right - padding, "Int", bottom, textBounds)
            DllCall("gdi32\SetTextColor", "Ptr", dc, "UInt", this.ColorRef(colors.Text))
            DllCall("DrawTextW", "Ptr", dc, "Str", text, "Int", -1, "Ptr", textBounds, "UInt", 0x8825)
            right := left - padding
        }
    }

    static ColorRef(rgb) {
        return ((rgb & 0xFF) << 16) | (rgb & 0xFF00) | ((rgb >> 16) & 0xFF)
    }
}
