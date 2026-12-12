#Requires AutoHotkey v2.0

class StartupGreeting {
    __New(settings) {
        this.BackgroundPath := ResolveStarterBackground(settings, A_ScriptDir)
        duration := settings.Get("StarterDuration", "5000")
        this.Duration := IsInteger(duration) && duration > 0 && duration <= 0xFFFFFFFF
            ? Integer(duration) : 5000
        this.Window := 0
        this.CloseTimer := ObjBindMethod(this, "Close")
    }

    Show(message) {
        this.Close()
        ; The layered, non-activating window leaves the settings bar clickable underneath it.
        window := Gui("+AlwaysOnTop +ToolWindow -Caption +E0x08080020", "Elodie Magix - Today msgs")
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
            this.Window := window
            SetTimer(this.CloseTimer, -this.Duration)
        } catch {
            window.Destroy()
            this.Window := 0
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

    Close() {
        SetTimer(this.CloseTimer, 0)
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
        this.Check(DllCall("gdiplus\GdipGetImageWidth", "Ptr", image, "UInt*", &imageWidth := 0),
            "Reading the background width")
        this.Check(DllCall("gdiplus\GdipGetImageHeight", "Ptr", image, "UInt*", &imageHeight := 0),
            "Reading the background height")
        MonitorGetWorkArea(MonitorGetPrimary(), &left, &top, &right, &bottom)
        scale := Min(440 * A_ScreenDPI / 96 / Max(imageWidth, imageHeight),
            (right - left) / imageWidth, (bottom - top) / imageHeight)
        width := Max(1, Round(imageWidth * scale))
        height := Max(1, Round(imageHeight * scale))
        position := Buffer(8)
        NumPut("Int", left + (right - left - width) // 2, "Int", top + (bottom - top - height) // 2, position)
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
