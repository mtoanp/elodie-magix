#Requires AutoHotkey v2.0

class StartupGreeting {
    __New(settings, repeatCallback := 0) {
        this.BackgroundPath := ResolveStarterBackground(settings, A_ScriptDir)
        this.ApplySettings(settings)
        this.Window := 0
        this.CloseWindow := 0
        this.CloseButton := 0
        this.RepeatCallback := repeatCallback
        this.CloseTimer := ObjBindMethod(this, "AutoClose")
    }

    static NormalizeSettings(settings, defaults := unset) {
        if !IsSet(defaults)
            defaults := Map("StarterAuto", true, "StarterLoop", 0,
                "StarterDuration", 8000, "StarterPosition", "center", "StarterSize", 600)
        values := defaults.Clone()
        values["StarterAuto"] := defaults.Get("StarterAuto", true)
        values["StarterLoop"] := defaults.Get("StarterLoop", 0)
        automatic := StrLower(StartupGreeting.SettingValue(settings, "StarterAuto"))
        if automatic = "true" || automatic = "1"
            values["StarterAuto"] := true
        else if automatic = "false" || automatic = "0"
            values["StarterAuto"] := false
        duration := StartupGreeting.SettingValue(settings, "StarterDuration")
        if RegExMatch(duration, "^\d{1,10}$") {
            duration := Integer(duration)
            if duration > 0 && duration <= 0xFFFFFFFF
                values["StarterDuration"] := duration
        }
        position := StrLower(StartupGreeting.SettingValue(settings, "StarterPosition"))
        if position = "tl"
            position := "topl"
        if position = "center" || position = "br" || position = "bl" || position = "topl" || position = "tr"
            values["StarterPosition"] := position
        size := StartupGreeting.SettingValue(settings, "StarterSize")
        if RegExMatch(size, "^[1-9]\d{0,8}$")
            values["StarterSize"] := Integer(size)
        delay := StartupGreeting.SettingValue(settings, "StarterLoop")
        if RegExMatch(delay, "^\d{1,10}$") {
            delay := Integer(delay)
            if delay <= 0xFFFFFFFF
                values["StarterLoop"] := delay
        }
        return values
    }

    static SettingValue(settings, key) {
        ; Starter values accept the inline comments used in app.ini.
        return Trim(RegExReplace(settings.Get(key, ""), ";.*$"))
    }

    ApplySettings(settings) {
        values := StartupGreeting.NormalizeSettings(settings)
        this.Auto := values["StarterAuto"]
        this.Duration := values["StarterDuration"]
        this.Position := values["StarterPosition"]
        this.Size := values["StarterSize"]
        this.LoopDelay := values["StarterLoop"]
    }

    Show(message) {
        this.Close()
        ; The layered, non-activating window leaves the settings bar clickable underneath it.
        window := Gui("+AlwaysOnTop +ToolWindow -Caption +E0x08080020", "Elodie Magix - Today msgs")
        this.Window := window
        module := token := source := stream := 0
        try {
            module := DllCall("LoadLibraryW", "Str", "gdiplus.dll", "Ptr")
            if !module
                throw OSError(A_LastError, "Loading GDI+")
            startup := Buffer(A_PtrSize = 8 ? 24 : 16, 0)
            NumPut("UInt", 1, startup)
            this.Check(DllCall("gdiplus\GdiplusStartup", "UPtr*", &token, "Ptr", startup, "Ptr", 0),
                "Starting GDI+")
            this.LoadImage(&source, &stream)
            this.Present(window.Hwnd, source, message)
            DllCall("ShowWindow", "Ptr", window.Hwnd, "Int", 4) ; SW_SHOWNOACTIVATE
            this.ShowCloseButton(window)
            SetTimer(this.CloseTimer, -this.Duration)
        } catch {
            this.Close()
            throw
        } finally {
            if source
                DllCall("gdiplus\GdipDisposeImage", "Ptr", source)
            if stream
                ObjRelease(stream)
            if token
                DllCall("gdiplus\GdiplusShutdown", "UPtr", token)
            if module
                DllCall("FreeLibrary", "Ptr", module)
        }
    }

    ShowCloseButton(window) {
        ; A separate non-activating control keeps the image itself click-through.
        closeWindow := Gui("+Owner" window.Hwnd " +AlwaysOnTop +ToolWindow -Caption +E0x08000000",
            "Close today's message")
        this.CloseWindow := closeWindow
        closeWindow.BackColor := "8B1026"
        closeWindow.SetFont("s24 bold c8B1026", "Segoe UI")
        this.CloseButton := closeWindow.AddText("x0 y0 w36 h36 Center +0x200 Background8B1026", Chr(0xD7))
        this.CloseButton.OnEvent("Click", ObjBindMethod(this, "Close"))
        closeWindow.Show("Hide w36 h36")
        WinGetPos(&x, &y, &width, , window.Hwnd)
        WinGetPos(, , &buttonWidth, &buttonHeight, closeWindow.Hwnd)
        this.ShapeCloseButton(closeWindow, buttonWidth, buttonHeight)
        gap := Round(6 * DllCall("GetDpiForWindow", "Ptr", window.Hwnd, "UInt") / 96)
        MonitorGetWorkArea(MonitorGetPrimary(), &left, &top, &right, &bottom)
        buttonX := Max(left, Min(right - buttonWidth, x + Max(0, width - buttonWidth - gap)))
        buttonY := Max(top, Min(bottom - buttonHeight, y + Min(gap, Max(0, width - buttonHeight))))
        DllCall("SetWindowPos", "Ptr", closeWindow.Hwnd, "Ptr", -1,
            "Int", buttonX, "Int", buttonY,
            "Int", 0, "Int", 0, "UInt", 0x51) ; NOSIZE | NOACTIVATE | SHOWWINDOW
    }

    ShapeCloseButton(window, width, height) {
        ; Clip the control to the X strokes, leaving all surrounding space transparent.
        points := [[6, 9], [9, 6], [18, 15], [27, 6], [30, 9], [21, 18],
            [30, 27], [27, 30], [18, 21], [9, 30], [6, 27], [15, 18]]
        polygon := Buffer(points.Length * 8)
        for index, point in points
            NumPut("Int", Round(point[1] * width / 36), "Int", Round(point[2] * height / 36),
                polygon, (index - 1) * 8)
        region := DllCall("gdi32\CreatePolygonRgn", "Ptr", polygon, "Int", points.Length, "Int", 2, "Ptr")
        if !region
            throw OSError(A_LastError, "Preparing the message close icon")
        if !DllCall("SetWindowRgn", "Ptr", window.Hwnd, "Ptr", region, "Int", true, "Int") {
            errorCode := A_LastError
            DllCall("gdi32\DeleteObject", "Ptr", region)
            throw OSError(errorCode, "Shaping the message close icon")
        }
        ; Windows owns the region once it has been applied.
    }

    AutoClose() {
        this.Close()
        if this.Auto && this.LoopDelay && IsObject(this.RepeatCallback)
            SetTimer(this.RepeatCallback, -this.LoopDelay)
    }

    Close(*) {
        SetTimer(this.CloseTimer, 0)
        if IsObject(this.RepeatCallback)
            SetTimer(this.RepeatCallback, 0)
        if this.CloseWindow {
            this.CloseWindow.Destroy()
            this.CloseWindow := 0
            this.CloseButton := 0
        }
        if this.Window {
            this.Window.Destroy()
            this.Window := 0
        }
    }

    LoadImage(&image, &stream) {
        path := this.BackgroundPath
        if FileExist(path) && !DirExist(path) {
            this.Check(DllCall("gdiplus\GdipLoadImageFromFile", "Str", path, "Ptr*", &image),
                "Loading " path)
        } else if A_IsCompiled {
            data := ReadAppResource("MAGIX_STARTER_BG")
            stream := DllCall("shlwapi\SHCreateMemStream", "Ptr", data.Address, "UInt", data.Size, "Ptr")
            if !stream
                throw Error("Could not open the bundled starter background.")
            this.Check(DllCall("gdiplus\GdipLoadImageFromStream", "Ptr", stream, "Ptr*", &image),
                "Loading the bundled starter background")
        } else {
            path := A_ScriptDir "\assets\starter.png"
            this.Check(DllCall("gdiplus\GdipLoadImageFromFile", "Str", path, "Ptr*", &image),
                "Loading " path)
        }
    }

    Present(hwnd, image, message) {
        MonitorGetWorkArea(MonitorGetPrimary(), &left, &top, &right, &bottom)
        ; The pixel size is a square side length, limited to the available work area.
        width := height := Max(1, Min(this.Size, right - left, bottom - top))
        x := left + (right - left - width) // 2
        y := top + (bottom - top - height) // 2
        switch this.Position {
            case "br":
                x := right - width
                y := bottom - height
            case "bl":
                x := left
                y := bottom - height
            case "topl", "tl":
                x := left
                y := top
            case "tr":
                x := right - width
                y := top
        }
        position := Buffer(8)
        NumPut("Int", x, "Int", y, position)
        size := Buffer(8)
        NumPut("Int", width, "Int", height, size)

        dc := DllCall("gdi32\CreateCompatibleDC", "Ptr", 0, "Ptr")
        if !dc
            throw OSError(A_LastError, "Creating the message drawing surface")
        dib := previous := bitmap := graphics := 0
        try {
            info := Buffer(40, 0) ; BITMAPINFOHEADER for a top-down 32-bit bitmap.
            NumPut("UInt", info.Size, "Int", width, "Int", -height, "UShort", 1, "UShort", 32, info)
            dib := DllCall("gdi32\CreateDIBSection", "Ptr", dc, "Ptr", info, "UInt", 0,
                "Ptr*", &pixels := 0, "Ptr", 0, "UInt", 0, "Ptr")
            if !dib
                throw OSError(A_LastError, "Allocating the message bitmap")
            previous := DllCall("gdi32\SelectObject", "Ptr", dc, "Ptr", dib, "Ptr")
            if !previous
                throw OSError(A_LastError, "Selecting the message bitmap")

            ; GDI+ writes premultiplied alpha directly into the bitmap shown by Windows.
            this.Check(DllCall("gdiplus\GdipCreateBitmapFromScan0", "Int", width, "Int", height,
                "Int", width * 4, "Int", 0xE200B, "Ptr", pixels, "Ptr*", &bitmap), "Preparing the message bitmap")
            this.Check(DllCall("gdiplus\GdipGetImageGraphicsContext", "Ptr", bitmap, "Ptr*", &graphics),
                "Preparing the message drawing surface")
            this.Check(DllCall("gdiplus\GdipGraphicsClear", "Ptr", graphics, "UInt", 0),
                "Clearing the message bitmap")
            DllCall("gdiplus\GdipSetInterpolationMode", "Ptr", graphics, "Int", 7) ; HighQualityBicubic
            DllCall("gdiplus\GdipSetPixelOffsetMode", "Ptr", graphics, "Int", 4) ; Half-pixel sampling
            this.Check(DllCall("gdiplus\GdipDrawImageRectI", "Ptr", graphics, "Ptr", image,
                "Int", 0, "Int", 0, "Int", width, "Int", height), "Drawing the starter background")
            this.DrawMessage(graphics, message, width, height)
            DllCall("gdiplus\GdipFlush", "Ptr", graphics, "Int", 1)

            blend := 0x01FF0000 ; Full opacity with per-pixel alpha.
            if !DllCall("UpdateLayeredWindow", "Ptr", hwnd, "Ptr", 0, "Ptr", position, "Ptr", size,
                "Ptr", dc, "Int64*", 0, "UInt", 0, "UInt*", &blend, "UInt", 2, "Int")
                throw OSError(A_LastError, "Showing today's message")
        } finally {
            if graphics
                DllCall("gdiplus\GdipDeleteGraphics", "Ptr", graphics)
            if bitmap
                DllCall("gdiplus\GdipDisposeImage", "Ptr", bitmap)
            if previous
                DllCall("gdi32\SelectObject", "Ptr", dc, "Ptr", previous)
            if dib
                DllCall("gdi32\DeleteObject", "Ptr", dib)
            DllCall("gdi32\DeleteDC", "Ptr", dc)
        }
    }

    DrawMessage(graphics, message, width, height) {
        family := font := format := ink := glow := 0
        try {
            this.Check(DllCall("gdiplus\GdipCreateFontFamilyFromName", "Str", "Segoe Script", "Ptr", 0,
                "Ptr*", &family), "Loading the message font")
            fontSize := Min(width * 0.058, height * 0.085)
            this.Check(DllCall("gdiplus\GdipCreateFont", "Ptr", family, "Float", fontSize, "Int", 1,
                "Int", 2, "Ptr*", &font), "Sizing the message font")
            this.Check(DllCall("gdiplus\GdipCreateStringFormat", "Int", 0, "UInt", 0, "Ptr*", &format),
                "Preparing the message layout")
            DllCall("gdiplus\GdipSetStringFormatAlign", "Ptr", format, "Int", 1)
            DllCall("gdiplus\GdipSetStringFormatLineAlign", "Ptr", format, "Int", 1)
            DllCall("gdiplus\GdipSetStringFormatTrimming", "Ptr", format, "Int", 4) ; Ellipsis at a word boundary
            DllCall("gdiplus\GdipSetTextRenderingHint", "Ptr", graphics, "Int", 3) ; Antialias with grid fitting
            this.Check(DllCall("gdiplus\GdipCreateSolidFill", "UInt", 0xA6FFF8FB, "Ptr*", &glow),
                "Preparing the message highlight")
            this.Check(DllCall("gdiplus\GdipCreateSolidFill", "UInt", 0xFF651338, "Ptr*", &ink),
                "Preparing the message color")
            bounds := Buffer(16)
            NumPut("Float", width * 0.16, "Float", height * 0.26 + 1,
                "Float", width * 0.68, "Float", height * 0.42, bounds)
            this.Check(DllCall("gdiplus\GdipDrawString", "Ptr", graphics, "Str", message, "Int", -1,
                "Ptr", font, "Ptr", bounds, "Ptr", format, "Ptr", glow), "Drawing the message highlight")
            NumPut("Float", height * 0.26, bounds, 4)
            this.Check(DllCall("gdiplus\GdipDrawString", "Ptr", graphics, "Str", message, "Int", -1,
                "Ptr", font, "Ptr", bounds, "Ptr", format, "Ptr", ink), "Drawing today's message")
        } finally {
            if glow
                DllCall("gdiplus\GdipDeleteBrush", "Ptr", glow)
            if ink
                DllCall("gdiplus\GdipDeleteBrush", "Ptr", ink)
            if format
                DllCall("gdiplus\GdipDeleteStringFormat", "Ptr", format)
            if font
                DllCall("gdiplus\GdipDeleteFont", "Ptr", font)
            if family
                DllCall("gdiplus\GdipDeleteFontFamily", "Ptr", family)
        }
    }

    Check(status, operation) {
        if status
            throw Error(operation " failed (GDI+ status " status ").")
    }
}
