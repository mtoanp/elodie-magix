#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\main.ahk

; Run the app from the repository root so its normal metadata and assets are used.
SplitPath(A_LineFile, , &testDirectory)
SplitPath(testDirectory, , &project)
if A_ScriptDir != project {
    SetWorkingDir(project)
    worker := ComObject("WScript.Shell").Exec('"' A_AhkPath '" /ErrorStdOut *')
    worker.StdIn.WriteLine("#Include " A_ScriptFullPath)
    worker.StdIn.Close()
    FileAppend(worker.StdOut.ReadAll(), "*")
    FileAppend(worker.StdErr.ReadAll(), "**")
    ExitApp(worker.ExitCode)
}

path := A_Temp "\Magix-layout-" DllCall("GetCurrentProcessId", "UInt") "-" A_TickCount ".ini"
app := probe := 0
exitCode := 0
try {
    for background in [false, true] {
        app := HotkApp(path)
        app.Window.Opt("+AlwaysOnTop")
        saved := app.Store.Load()
        app.Store.Save(saved.Values, 1, saved.Enabled, true,
            Map("Desktop", false, "Custom", false, "Tool", false))
        for name, section in app.Sections {
            section.Expanded := app.Store.LoadSectionExpanded(name)
            section.RefreshToggle()
        }
        for trigger in ["F4", "F5", "F6"]
            HotkeySpec.AppendMapping(app.Pending, app.PendingEnabled, trigger, "^s")
        if background
            app.CustomDraw.SetBackground(project "\assets\background.png", app.WindowWidth,
                app.EmptyWindowHeight + 2 * app.MappingRowSpacing, app.Window.BackColor, project "\assets\heart.png")
        app.LayoutMappings()
        app.RefreshFields()
        app.Show()
        Sleep(50)
        ; Establish the collapsed window's first frame before testing expansion.
        DllCall("RedrawWindow", "Ptr", app.Window.Hwnd, "Ptr", 0, "Ptr", 0, "UInt", 0x185)
        workArea := app.GetMappingWorkArea()
        WinGetPos(&x, , , &height, app.Window.Hwnd)
        WinMove(x, workArea.Bottom - height, , , app.Window.Hwnd)
        SendMessage(0x00F5, 0, 0, app.Sections["Desktop"].ToggleButton.Hwnd)
        Sleep(20)
        AssertWindowClean(app, "first Desktop expansion from saved collapsed settings")
        FileAppend("PASS: first Desktop expansion paints the whole section (background=" background ").`n", "*")
        probe := LayoutPaintProbe(app)
        probe.Reset()
        app.LayoutMappings()
        Sleep(20)
        AssertLayout(probe.Paints = 0 && probe.Erases = 0, "An unchanged layout must not repaint.")

        loop 2 {
            for name in ["Custom", "Tool", "Desktop", "Custom", "Tool", "Desktop"] {
                probe.Reset()
                SendMessage(0x00F5, 0, 0, app.Sections[name].ToggleButton.Hwnd)
                Sleep(20)
                AssertLayout(probe.StablePaints = 0, "A section toggle repainted the title or toolbar.")
                AssertLayout(probe.FirstErase >= Round(app.SectionsTop * probe.Scale),
                    "A section toggle erased the unchanged top of the window.")
                AssertFooterClean(app, name " toggle")
            }
        }
        FileAppend("PASS: repeated section toggles preserve unchanged content and footer pixels (background=" background ").`n", "*")

        workArea := app.GetMappingWorkArea()
        WinGetPos(&x, , , &height, app.Window.Hwnd)
        WinMove(x, workArea.Bottom - height, , , app.Window.Hwnd)
        app.ToggleSection("Custom")
        app.ToggleSection("Custom")
        AssertFooterClean(app, "bottom-of-monitor resize")
        app.Sections["Custom"].Expanded := true
        app.LayoutMappings()
        app.PositionMappingRows(1)
        AssertLayout(app.MappingOffset = 1 && !app.Fields[1].Frame.Visible && app.Fields[2].Frame.Visible,
            "Scrolling must show the correct mapping rows.")
        AssertLayout(!app.Fields[1].Edit.Visible && !app.Fields[1].ClearButton.Visible
            && app.Fields[2].Edit.Visible && app.Fields[2].ClearButton.Visible && !app.Fields[2].Hint.Visible,
            "Scrolling must preserve edit, hint, and clear-button visibility.")
        app.PositionMappingRows(0)
        AssertFooterClean(app, "mapping scroll")
        app.AddMapping()
        AssertLayout(app.PendingEnabled.Count = HotkeySpec.BuiltInActions.Length + 4,
            "Adding a mapping must preserve the existing rows.")
        AssertFooterClean(app, "mapping added")
        app.RemoveMapping(2)
        AssertFooterClean(app, "mapping removed")
        app.Hide()
        app.Show()
        AssertFooterClean(app, "window reopened")
        FileAppend("PASS: monitor-edge resizing, scrolling, adding/removing mappings, and reopening stay correct.`n", "*")
        probe.Destroy()
        probe := 0
        app.OnExit()
        app.Window.Destroy()
        app := 0
    }
} catch as err {
    FileAppend("FAIL: " err.Message " (line " err.Line ")`n", "**")
    exitCode := 1
} finally {
    if IsObject(probe)
        probe.Destroy()
    if IsObject(app) {
        app.OnExit()
        app.Window.Destroy()
    }
    if FileExist(path)
        FileDelete(path)
}
ExitApp(exitCode)

AssertLayout(condition, message) {
    if !condition
        throw Error(message)
}

AssertWindowClean(app, transition) {
    windows := []
    for hwnd in WinGetControlsHwnd(app.Window.Hwnd) {
        if DllCall("IsWindowVisible", "Ptr", hwnd, "Int")
            windows.Push(hwnd)
    }
    windows.Push(app.Window.Hwnd)
    before := []
    for hwnd in windows
        before.Push(WindowSurface(hwnd))
    DllCall("RedrawWindow", "Ptr", app.Window.Hwnd, "Ptr", 0, "Ptr", 0, "UInt", 0x185)
    for index, hwnd in windows {
        after := WindowSurface(hwnd)
        AssertLayout(before[index].Size = after.Size
            && DllCall("ntdll\RtlCompareMemory", "Ptr", before[index], "Ptr", after,
                "UPtr", after.Size, "UPtr") = after.Size,
            "Incomplete window painting after " transition ": " (hwnd = app.Window.Hwnd ? "window background" : ControlGetText(hwnd)))
    }
}

WindowSurface(hwnd, spacing := 16, requireReadable := false) {
    bounds := Buffer(16)
    DllCall("GetClientRect", "Ptr", hwnd, "Ptr", bounds)
    columns := Max(0, Ceil((NumGet(bounds, 8, "Int") - 4) / spacing))
    rows := Max(0, Ceil((NumGet(bounds, 12, "Int") - 4) / spacing))
    pixels := Buffer(columns * rows * 4, 0)
    dc := DllCall("GetDC", "Ptr", hwnd, "Ptr")
    try {
        offset := 0
        loop rows {
            y := 2 + (A_Index - 1) * spacing
            loop columns {
                color := DllCall("gdi32\GetPixel", "Ptr", dc, "Int", 2 + (A_Index - 1) * spacing, "Int", y, "UInt")
                if requireReadable
                    AssertLayout(color != 0xFFFFFFFF, "Cannot read the control's drawing surface.")
                NumPut("UInt", color, pixels, offset)
                offset += 4
            }
        }
    } finally {
        DllCall("ReleaseDC", "Ptr", hwnd, "Ptr", dc)
    }
    return pixels
}

AssertFooterClean(app, transition) {
    controls := [app.CheckUpdatesButton, app.ResetButton, app.SaveButton]
    for label in app.FooterLabels
        controls.Push(label)
    before := []
    for control in controls
        before.Push(FooterPixels(control))
    ; A correct layout must already match a freshly rendered reference.
    DllCall("RedrawWindow", "Ptr", app.Window.Hwnd, "Ptr", 0, "Ptr", 0, "UInt", 0x185)
    for index, control in controls {
        after := FooterPixels(control)
        AssertLayout(DllCall("ntdll\RtlCompareMemory", "Ptr", before[index], "Ptr", after,
            "UPtr", after.Size, "UPtr") = after.Size, "Stale footer pixels after " transition ": " control.Text)
    }
}

FooterPixels(control) => WindowSurface(control.Hwnd, 8, true)

class LayoutPaintProbe {
    __New(app) {
        this.Window := app.Window.Hwnd
        this.Scale := DllCall("GetDpiForWindow", "Ptr", this.Window, "UInt") / 96
        this.Controls := [this.Window, app.TitleBar.Title.Hwnd, app.TaskViewButton.Hwnd,
            app.StartupGreetingButton.Hwnd]
        this.Reset()
        this.Callback := CallbackCreate(ObjBindMethod(this, "WindowProc"), "Fast", 6)
        for hwnd in this.Controls
            AssertLayout(DllCall("comctl32\SetWindowSubclass", "Ptr", hwnd, "Ptr", this.Callback,
                "UPtr", this.Callback, "UPtr", 0, "Int"), "Could not monitor repainting.")
    }

    Reset() {
        this.Paints := this.Erases := this.StablePaints := 0
        this.FirstErase := 0x7FFFFFFF
    }

    WindowProc(hwnd, message, wParam, lParam, subclassId, referenceData) {
        if message = 0x000F {
            this.Paints += 1
            if hwnd != this.Window
                this.StablePaints += 1
        }
        if message = 0x0014 && hwnd = this.Window {
            bounds := Buffer(16)
            DllCall("gdi32\GetClipBox", "Ptr", wParam, "Ptr", bounds)
            if NumGet(bounds, 8, "Int") > NumGet(bounds, 0, "Int")
                && NumGet(bounds, 12, "Int") > NumGet(bounds, 4, "Int") {
                this.Erases += 1
                this.FirstErase := Min(this.FirstErase, NumGet(bounds, 4, "Int"))
            }
        }
        return DllCall("comctl32\DefSubclassProc", "Ptr", hwnd, "UInt", message,
            "UPtr", wParam, "Ptr", lParam, "Ptr")
    }

    Destroy() {
        for hwnd in this.Controls
            DllCall("comctl32\RemoveWindowSubclass", "Ptr", hwnd,
                "Ptr", this.Callback, "UPtr", this.Callback, "Int")
        CallbackFree(this.Callback)
    }
}
