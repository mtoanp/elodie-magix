#Requires AutoHotkey v2.0
#SingleInstance Force

; Author: mtoanp
; These directives also apply when compiling with AHK++.
; Read app.ini and its defaults at compile time.
;@Ahk2Exe-Obey U_Metadata, #Include %A_ScriptDir%\lib\BuildMetadata.ahk`nLoadCompilerMetadata(), 9
; Obey supports at most nine extra results; capture the API URL separately.
;@Ahk2Exe-Obey U_ReleaseApi, #Include %A_ScriptDir%\lib\BuildMetadata.ahk`nLoadCompilerMetadata()
;@Ahk2Exe-Obey U_StarterBg, #Include %A_ScriptDir%\lib\BuildMetadata.ahk`nLoadCompilerStarterBackground()
;@Ahk2Exe-ExeName %A_ScriptDir%\app\Elodie Magix.exe
;@Ahk2Exe-SetMainIcon %U_Metadata%
;@Ahk2Exe-SetName %U_Metadata1%
;@Ahk2Exe-SetDescription %U_Metadata2%
;@Ahk2Exe-SetCompanyName %U_Metadata3%
;@Ahk2Exe-Set Author, %U_Metadata4%
;@Ahk2Exe-SetCopyright %U_Metadata5%
;@Ahk2Exe-SetOrigFilename %U_Metadata6%
;@Ahk2Exe-SetVersion %U_Metadata7%
;@Ahk2Exe-Set HeaderTitle, %U_Metadata8%
;@Ahk2Exe-Set HeaderSubtitle, %U_Metadata9%
;@Ahk2Exe-Set ReleaseApi, %U_ReleaseApi%
;@Ahk2Exe-AddResource app.ini, MAGIX_APP_INI
;@Ahk2Exe-AddResource *10 %U_StarterBg%, MAGIX_STARTER_BG

#Include %A_LineFile%\..\lib\Hotkeys.ahk
#Include %A_LineFile%\..\lib\MonitorMover.ahk
#Include %A_LineFile%\..\lib\DisplayProjection.ahk
#Include %A_LineFile%\..\lib\SnippingTool.ahk
#Include %A_LineFile%\..\lib\DesktopCycler.ahk
#Include %A_LineFile%\..\lib\WindowPinning.ahk
#Include %A_LineFile%\..\lib\WindowFeedback.ahk
#Include %A_LineFile%\..\lib\GuiTheme.ahk
#Include %A_LineFile%\..\lib\GuiLayout.ahk
#Include %A_LineFile%\..\lib\GuiTitleBar.ahk
#Include %A_LineFile%\..\lib\GuiInputField.ahk
#Include %A_LineFile%\..\lib\GuiSection.ahk
#Include %A_LineFile%\..\lib\StartupManager.ahk
#Include %A_LineFile%\..\lib\StartupGreeting.ahk
#Include %A_LineFile%\..\lib\StarterSettingsPopup.ahk
#Include %A_LineFile%\..\lib\ControlTooltips.ahk
#Include %A_LineFile%\..\lib\BuildMetadata.ahk
#Include %A_LineFile%\..\lib\AppUpdater.ahk

AppVersion := GetAppVersion()

; The guard also allows the test runner to include these classes without starting
; a background instance. Compiled scripts use an embedded A_LineFile resource.
if A_IsCompiled || A_LineFile = A_ScriptFullPath {
    global RuntimeApp := HotkApp()
    RuntimeApp.Start()
}

class HotkApp {
    __New(configPath := A_ScriptDir "\config.ini") {
        appIni := ReadAppIni()
        this.BackgroundImage := ReadIniSection(appIni, "Interface").Get("BackgroundImage", "true") = "true"
        this.DefaultKeys := HotkeySpec.Defaults(ReadIniSection(appIni, "DefaultKey"))
        starterDefaults := ReadIniSection(appIni, "Starter")
        this.Starter := StartupGreeting(starterDefaults, ObjBindMethod(this, "ShowTodayMessage", true))
        this.StarterMenu := 0
        this.StartupMessages := []
        for , message in ReadIniSection(appIni, "Message")
            this.StartupMessages.Push(message)
        this.Store := ConfigStore(configPath, this.DefaultKeys, starterDefaults)
        this.Startup := StartupManager()
        this.Desktops := DesktopCycler()
        this.Feedback := WindowFeedback()
        this.Bindings := HotkeyBindings(Map(
            "NextDesktop", ObjBindMethod(this, "SwitchDesktop", "Right"),
            "PreviousDesktop", ObjBindMethod(this, "SwitchDesktop", "Left"),
            "NextMonitor", ObjBindMethod(this, "MoveMonitor"),
            "SwapMonitors", ObjBindMethod(this, "SwapMonitors"),
            "ToggleAllDesktops", ObjBindMethod(this, "ToggleAllDesktops"),
            "ToggleSecondScreen", ObjBindMethod(this, "ToggleSecondScreen"),
            "RestartSnippingTool", ObjBindMethod(this, "RestartSnippingTool")))
        this.Pending := this.DefaultKeys.Clone()
        this.PendingEnabled := HotkeySpec.EnabledDefaults()
        this.MonitorDirection := 1
        this.PendingMonitorDirection := 1
        this.Saved := this.Pending.Clone()
        this.SavedEnabled := this.PendingEnabled.Clone()
        this.SavedMonitorDirection := this.MonitorDirection
        this.ShowOnStart := true
        this.Capturing := false
        this.Hook := 0
        this.CaptureTimer := ObjBindMethod(this, "FinishCapture")
        this.Visible := false
        this.ShortcutHints := ["Alt + " Chr(0xB2) ": show/hide", "Alt + Esc: quit"]
        this.CaptureMouseKeys := ["~*LButton", "~*RButton", "~*MButton", "~*XButton1", "~*XButton2"]
        this.MouseMessages := [0x0201, 0x0204, 0x0207, 0x020B, 0x00A1, 0x00A4, 0x00A7, 0x00AB]
        this.CaptureClickCallback := ObjBindMethod(this, "OnCaptureMouseClick")
        this.BuildGui()
        release := ReadIniSection(appIni, "Release")
        this.Updater := AppUpdater(this, release.Get("VerifyPublisherSignature", "true") != "false")
    }

    Start() {
        global AppVersion
        Persistent(true)
        InstallKeybdHook()
        A_IconTip := this.Window.Title " " AppVersion
        A_TrayMenu.Delete()
        A_TrayMenu.Add("Configure hotkeys", ObjBindMethod(this, "Show"))
        A_TrayMenu.Default := "Configure hotkeys"
        A_TrayMenu.ClickCount := 2
        A_TrayMenu.Add()
        A_TrayMenu.Add("Exit", (*) => ExitApp())
        ; SC029 is the physical key below Esc / to the left of 1 on French AZERTY.
        ; S keeps the toggle available while action hotkeys are suspended for capture.
        Hotkey("$!sc029", ObjBindMethod(this, "Toggle"), "On S T1")
        Hotkey("$!Escape", (*) => ExitApp(), "On S")
        OnMessage(0x0006, ObjBindMethod(this, "OnActivate"))
        OnMessage(0x0115, ObjBindMethod(this, "OnMappingScroll")) ; WM_VSCROLL
        for message in this.MouseMessages
            OnMessage(message, this.FieldClickCallback)
        OnExit(ObjBindMethod(this, "OnExit"))
        this.LoadConfiguration()
        if this.Starter.Auto
            this.ShowTodayMessage()
    }

    LoadConfiguration() {
        try {
            this.Starter.ApplySettings(this.Store.LoadStarterSettings())
            this.ShowOnStart := this.Store.LoadShowOnStart()
            for name, section in this.Sections {
                section.Expanded := this.Store.LoadSectionExpanded(name)
                section.RefreshToggle()
            }
            settings := this.Store.Load()
            this.Pending := settings.Values
            this.PendingEnabled := settings.Enabled
            this.PendingMonitorDirection := this.Store.LoadMonitorDirection()
            settings := HotkeySpec.CompleteSettings(this.Pending, this.PendingEnabled)
            values := HotkeySpec.Validate(settings.Values, settings.Enabled)
            active := HotkeySpec.ActiveValues(values, settings.Enabled)
            HotkeySpec.CheckAvailability(active)
            this.Bindings.Replace(active)
            this.MonitorDirection := this.PendingMonitorDirection
            for key, value in values
                this.Pending[key] := value
            if !this.Store.HasStarterSettings()
                this.Store.Save(values, this.MonitorDirection, settings.Enabled)
            this.Saved := values
            this.SavedEnabled := settings.Enabled
            this.SavedMonitorDirection := this.MonitorDirection
            this.SetStatus("")
        } catch as err {
            this.SetStatus("Settings error", true, err.Message)
        }
        this.LayoutMappings()
        this.RefreshFields()
        this.RefreshMonitorDirection()
        this.RefreshShowOnStartButton()
        this.RefreshStartupGreetingButton()
        if (this.ShowOnStart || this.StatusIsError) && !this.Visible
            this.Show()
    }

    BuildGui() {
        global AppVersion
        panelLeft := 16
        panelPadding := 12
        contentWidth := 344
        contentLeft := panelLeft + panelPadding
        contentRight := contentLeft + contentWidth
        this.PanelLeft := panelLeft
        this.ContentLeft := contentLeft
        this.RightControlEdge := contentRight + 8
        this.ShortcutRight := this.RightControlEdge - 36
        this.PanelRight := contentRight + panelPadding
        this.WindowWidth := panelLeft + this.PanelRight
        centerX := this.WindowWidth // 2
        panelOptions := "x" panelLeft " w" (this.PanelRight - panelLeft)

        headerHeight := GuiTitleBar.Height
        this.Window := Gui("-Caption -MaximizeBox -MinimizeBox",
            GetAppMetadataValue("Name", "Elodie Magix", "ProductName"))
        this.Window.BackColor := "FFF8FB"
        ; Clip child controls and present each layout repaint through one shared buffer.
        this.Window.Opt("+0x2000000 +E0x02000000") ; WS_CLIPCHILDREN | WS_EX_COMPOSITED
        this.CustomDraw := GuiCustomDraw(this.Window)
        this.Tooltips := ControlTooltips(this.Window)
        this.TitleBar := GuiTitleBar(this.Window, this.CustomDraw, this.Tooltips, this.WindowWidth,
            this.Window.Title, ObjBindMethod(this, "Hide"), , true)
        this.Window.SetFont("s18 cC25478", "Segoe Script")
        heading := this.Window.AddText("x" contentLeft " y" (headerHeight + 20) " h44 BackgroundTrans",
        GetAppMetadataValue("HeaderTitle", "For Elodie, my love"))
        this.Window.SetFont("s10 c344054", "Segoe UI")
        subtitle := this.Window.AddText("x" contentLeft " y" (headerHeight + 64) " w" contentWidth " h28 +0x200 c8863B8 BackgroundTrans",
        GetAppMetadataValue("HeaderSubtitle", "Keep up the good work baby !"))
        subtitle.SetFont("s11", "Segoe Script")
        for control in [heading, subtitle]
            this.CustomDraw.BackgroundTexts[control.Hwnd] := true
        this.ToolbarColor := "F6EFF7"
        toolbarBackground := this.Window.AddText(panelOptions " y" (headerHeight + 100) " h42 +0x4000000 Background"
        this.ToolbarColor, "")
        this.TaskViewButton := this.Window.AddText("x" contentLeft " y" (headerHeight + 110) " w24 h24 Center +0x200 c667085 Background"
        this.ToolbarColor, Chr(0xE80F))
        this.TaskViewButton.SetFont("s14 cC25478", "Segoe MDL2 Assets")
        this.TaskViewButton.OnEvent("Click", ObjBindMethod(this, "ShowTaskView"))
        this.StartupButton := this.Window.AddText("x" (contentLeft + 30) " y" (headerHeight + 110) " w24 h24 Center +0x200 Background"
        this.ToolbarColor, Chr(0xE7E8))
        this.StartupButton.OnEvent("Click", ObjBindMethod(this, "ToggleStartup"))
        this.ShowOnStartButton := this.Window.AddText("x" (contentLeft + 60) " y" (headerHeight + 110) " w24 h24 Center +0x200 Background"
        this.ToolbarColor, Chr(0xE890))
        this.ShowOnStartButton.OnEvent("Click", ObjBindMethod(this, "ToggleShowOnStart"))
        this.StartupGreetingButton := this.Window.AddText("x" (contentLeft + 90) " y" (headerHeight + 110) " w24 h24 Center +0x200 Background"
        this.ToolbarColor, Chr(0x2665))
        this.StartupGreetingButton.OnEvent("Click", ObjBindMethod(this, "ToggleStartupGreeting"))
        ; SS_NOTIFY allows hover tracking; this label deliberately has no click action.
        this.ShortcutInfo := this.Window.AddText("x" (contentLeft + 120) " y" (headerHeight + 110) " w24 h24 Center +0x300 c8863B8 Background"
        this.ToolbarColor, "!")
        this.ShortcutInfo.SetFont("s14 bold", "Segoe UI")
        statusX := contentLeft + 154
        this.Status := this.Window.AddButton("x" statusX " y" (headerHeight + 108) " w" (this.RightControlEdge -
            statusX) " h26 -Tabstop",
        "")
        this.Status.SetFont("s9", "Segoe UI")
        this.Status.OnEvent("Click", ObjBindMethod(this, "ShowStatusDetails"))
        this.StatusIsError := false
        this.StatusDetails := ""
        this.StatusTone := "idle"
        GuiTheme.RoundPanel(toolbarBackground)
        DllCall("SetWindowPos", "Ptr", toolbarBackground.Hwnd, "Ptr", 1,
            "Int", 0, "Int", 0, "Int", 0, "Int", 0, "UInt", 0x13) ; HWND_BOTTOM
        this.Fields := Map()
        this.FieldKeys := Map()
        this.EnableButtons := Map()
        this.RowBackgrounds := Map()
        this.Sections := Map()
        this.SectionsTop := headerHeight + 148
        this.SectionGap := 4
        desktop := this.AddSection("Desktop", "F6EFF7", this.SectionsTop, Chr(0xE7F4))
        actionHelp := Map(
            "PreviousDesktop", "Switch to previous virtual desktop",
            "NextDesktop", "Switch to next virtual desktop",
            "NextMonitor", "Move the active window to other monitor",
            "SwapMonitors", "Swap active monitor and the next monitor",
            "ToggleAllDesktops", "Pin or unpin the active window across all virtual desktops",
            "ToggleSecondScreen", "Switch between Extend and PC screen only")
        groupColors := ["F8EDF3", "F1EFF9", "EDF6F2"]
        fieldHeight := GuiInputField.ShortcutHeight
        rowSpacing := fieldHeight + 6
        groupGap := 14
        firstRowY := desktop.Top + desktop.HeaderHeight + 8
        fieldX := contentLeft + 120
        for index, action in HotkeySpec.BuiltInActions {
            if action = "RestartSnippingTool" ; This action has its own card below.
                continue
            groupIndex := (index - 1) // 2 + 1
            groupColor := groupColors[groupIndex]
            y := firstRowY + (index - 1) * rowSpacing + (groupIndex - 1) * groupGap
            ; Place the background before the controls in each group.
            if Mod(index, 2) {
                groupBackground := this.Window.AddText("x" (panelLeft + 4) " y" (y - 8)
                " w" (this.PanelRight - panelLeft - 8) " h1 +0x4000000 Background" groupColor, "")
                desktop.AddControl(groupBackground)
            }
            desktop.AddField(this.AddCaptureField(action, fieldX, y, this.ShortcutRight - fieldX, groupColor))
            if Mod(index, 2) {
                groupBackground.Move(, , , rowSpacing + fieldHeight + 16)
                GuiTheme.RoundPanel(groupBackground)
            }
            description := actionHelp.Get(action, "")
            labelWidth := action = "NextMonitor" ? 94 : 112
            ; SS_NOTIFY makes labels with tooltips receive hover messages.
            labelStyle := description = "" ? " +0x200" : " +0x300"
            label := this.Window.AddText("x" contentLeft " y" y " w" labelWidth " h" fieldHeight
                labelStyle " Background" groupColor, HotkeySpec.Labels[action])
            desktop.AddControl(label)
            if description != ""
                this.Tooltips.Add(label, description)
            desktop.AddControl(this.AddEnableButton(action, y, fieldHeight, groupColor))
            if action = "NextMonitor" {
                this.MonitorDirectionButton := this.Window.AddText("x" (contentLeft + 96) " y" y
                " w20 h" fieldHeight " Center +0x200 c8863B8 Background" groupColor, "")
                this.MonitorDirectionButton.SetFont("s14", "Segoe UI Symbol")
                this.MonitorDirectionButton.OnEvent("Click", ObjBindMethod(this, "ToggleMonitorDirection"))
                desktop.AddControl(this.MonitorDirectionButton)
            }
            ; Native child controls are added behind existing siblings.
            if !Mod(index, 2)
                DllCall("SetWindowPos", "Ptr", groupBackground.Hwnd, "Ptr", 1,
                    "Int", 0, "Int", 0, "Int", 0, "Int", 0, "UInt", 0x13) ; HWND_BOTTOM
        }
        groupBackground.GetPos(, &lastGroupTop, , &lastGroupHeight)
        desktop.BodyHeight := lastGroupTop + lastGroupHeight + 8 - desktop.Top - desktop.HeaderHeight
        desktop.Place(desktop.Top)
        this.MappingTop := desktop.Top + desktop.Height + this.SectionGap
        this.MappingRowSpacing := rowSpacing
        this.MappingColor := "F5EFF8"
        this.MappingRows := []
        this.MappingOffset := 0
        this.MappingScrollState := ""
        custom := this.AddSection("Custom", this.MappingColor, this.MappingTop, Chr(0xE713))
        this.MappingHeaderHeight := custom.HeaderHeight
        this.MappingBackground := custom.Background
        this.AddMappingButton := this.Window.AddButton("x" (this.RightControlEdge - 48) " y"
        (this.MappingTop + 7) " w20 h20", "+")
        this.AddMappingButton.OnEvent("Click", ObjBindMethod(this, "AddMapping"))
        custom.AddHeaderControl(this.AddMappingButton)
        custom.Place(custom.Top)
        this.MappingScrollBar := this.Window.AddCustom("ClassScrollBar x" (this.PanelRight + 1) " y"
        (this.MappingTop + this.MappingHeaderHeight) " w14 h1 Hidden +Tabstop +0x1")

        snippingTop := custom.Top + custom.Height + this.SectionGap
        this.SnippingToolColor := "EFF3FA"
        snippingHeight := fieldHeight + 10
        tool := this.AddSection("Tool", this.SnippingToolColor, snippingTop, Chr(0xE90F))
        tool.BodyHeight := snippingHeight
        this.SnippingToolBackground := tool.Background
        snippingY := snippingTop + tool.HeaderHeight + (snippingHeight - fieldHeight) // 2
        snippingFieldX := contentLeft + 172
        this.SnippingToolButton := this.Window.AddButton("x" contentLeft " y" (snippingY + (fieldHeight - 30) // 2)
        " w164 h30", "Restart Snipping Tool")
        this.SnippingToolButton.OnEvent("Click", (*) => this.RestartSnippingTool())
        tool.AddControl(this.SnippingToolButton)
        tool.AddField(this.AddCaptureField("RestartSnippingTool", snippingFieldX, snippingY,
            this.ShortcutRight - snippingFieldX, this.SnippingToolColor))
        tool.AddControl(this.AddEnableButton("RestartSnippingTool", snippingY, fieldHeight, this.SnippingToolColor))
        tool.Place(tool.Top)

        this.FooterGap := 14
        footerY := tool.Top + tool.Height + this.FooterGap
        footerButtonHeight := 38
        resetButtonSize := 28
        footerButtonY := footerY + 30
        this.ResetButtonOffset := 30 + (footerButtonHeight - resetButtonSize) // 2
        this.FooterHeight := 30 + footerButtonHeight + 24
        this.EmptyWindowHeight := footerY + this.FooterHeight
        this.WindowHeight := this.EmptyWindowHeight
        frame := Buffer(16, 0)
        style := DllCall("GetWindowLongW", "Ptr", this.Window.Hwnd, "Int", -16, "UInt")
        exStyle := DllCall("GetWindowLongW", "Ptr", this.Window.Hwnd, "Int", -20, "UInt")
        DllCall("AdjustWindowRectEx", "Ptr", frame, "UInt", style, "Int", false, "UInt", exStyle, "Int")
        this.WindowFrameHeight := NumGet(frame, 12, "Int") - NumGet(frame, 4, "Int")
        version := this.Window.AddText("x" contentLeft " y" footerY " w106 h26 Center +0x200", "Version " AppVersion)
        version.SetFont("s9 italic c8054A8", "Segoe UI")
        this.CheckUpdatesButton := this.Window.AddButton("x" contentLeft " y" footerButtonY
            " w106 h" footerButtonHeight " +0x4000", Chr(0xE896) " Update")
        this.CheckUpdatesButton.SetFont("s12", "Segoe MDL2 Assets")
        this.CheckUpdatesButton.OnEvent("Click", ObjBindMethod(this, "CheckForUpdates"))
        signature := this.Window.AddText("x" (contentRight - 128) " y" footerY " w128 h26 Center cB85C7A", "Toan")
        signature.SetFont("s14", "Segoe Script")
        copyright := this.Window.AddText("x" (centerX - 44) " y" footerY " w88 h26 Center +0x200 BackgroundTrans",
        "@2026")
        copyright.SetFont("s7 cE8B200", "Segoe Script")
        this.CustomDraw.BackgroundTexts[copyright.Hwnd] := true
        this.FooterLabels := [version, signature, copyright]
        this.ResetButton := this.Window.AddButton("x" (centerX - resetButtonSize // 2)
        " y" (footerY + this.ResetButtonOffset) " w" resetButtonSize " h" resetButtonSize " Center", Chr(0x21BA))
        this.ResetButton.SetFont("s12", "Segoe UI Symbol")
        this.ResetButton.OnEvent("Click", ObjBindMethod(this, "UseDefaults"))
        this.SaveButton := this.Window.AddButton("x" (contentRight - 106) " y" footerButtonY
        " w106 h" footerButtonHeight " Default", "Save")
        this.SaveButton.SetFont("s12", "Segoe UI")
        this.SaveButton.OnEvent("Click", ObjBindMethod(this, "Apply"))
        this.CustomDraw.Add(this.Status, ObjBindMethod(this, "DrawStatus"))
        this.CustomDraw.Add(this.CheckUpdatesButton, ObjBindMethod(this, "DrawUtilityButton"))
        this.CustomDraw.Add(this.SnippingToolButton, ObjBindMethod(this, "DrawSnippingToolButton"))
        this.CustomDraw.Add(this.ResetButton, ObjBindMethod(this, "DrawUpdateButton"))
        this.CustomDraw.Add(this.AddMappingButton,
            ObjBindMethod(this, "DrawMappingButton", GuiTheme.AddMappingButtonColors))
        this.CustomDraw.Add(this.SaveButton, ObjBindMethod(this, "DrawSaveButton"))
        this.Window.OnEvent("Close", ObjBindMethod(this, "Hide"))
        this.Window.OnEvent("Escape", ObjBindMethod(this, "Hide"))
        this.Window.OnEvent("ContextMenu", ObjBindMethod(this, "ShowStartupMenu"))
        this.Window.OnEvent("ContextMenu", ObjBindMethod(this, "ShowStarterMenu"))
        this.FieldClickCallback := ObjBindMethod(this, "OnFieldClick")
        this.RefreshFields()
        this.RefreshMonitorDirection()
        this.RefreshStartupButton()
        this.RefreshShowOnStartButton()
        this.RefreshStartupGreetingButton()
        this.Tooltips.Add(this.TaskViewButton, "Open Task View (Win + Tab)")
        this.Tooltips.Add(this.StartupButton, "Start Magix with Windows`nRight-click to open startup folders")
        this.Tooltips.Add(this.ShowOnStartButton, "Show settings when Magix starts")
        this.Tooltips.Add(this.StartupGreetingButton,
            "Show today's message when Magix starts`nRight-click to customize position, size, duration, and loop delay"
        )
        this.Tooltips.Add(this.CheckUpdatesButton, "Check for updates")
        this.Tooltips.Add(this.SnippingToolButton, "Reset screen snipping, then use Win + Shift + S")
        this.Tooltips.Add(this.AddMappingButton, "Add custom mapping")
        this.Tooltips.Add(this.ResetButton, "Reset all shortcuts to defaults")
        this.Tooltips.Add(this.ShortcutInfo, this.ShortcutHints[1] "`n" this.ShortcutHints[2])
        backgroundPath := ""
        if this.BackgroundImage {
            backgroundPath := A_ScriptDir "\assets\background.png"
            if A_IsCompiled {
                backgroundPath := A_Temp "\Elodie Magix-background.png"
                FileInstall("assets\background.png", backgroundPath, true)
            }
        }
        heartPath := A_ScriptDir "\assets\heart.png"
        if A_IsCompiled {
            heartPath := A_Temp "\Elodie Magix-heart.png"
            FileInstall("assets\heart.png", heartPath, true)
        }
        this.CustomDraw.SetBackground(backgroundPath, this.WindowWidth,
            this.EmptyWindowHeight + 2 * this.MappingRowSpacing, this.Window.BackColor, heartPath)
    }

    AddSection(name, color, top, glyph) {
        section := GuiSection(this.Window, this.CustomDraw, this.Tooltips, name, color,
            this.PanelLeft, top, this.PanelRight - this.PanelLeft, this.ContentLeft, this.RightControlEdge,
            glyph, ObjBindMethod(this, "ToggleSection", name))
        this.Sections[name] := section
        return section
    }

    ToggleSection(name, *) {
        if this.Capturing {
            this.StopCapture()
            this.HideStatus()
        }
        section := this.Sections[name]
        if !this.SetSectionExpanded(name, !section.Expanded)
            return
        section.ToggleButton.Focus()
        this.Tooltips.Hide()
        this.LayoutMappings()
    }

    SetSectionExpanded(name, expanded) {
        section := this.Sections[name]
        if section.Expanded = expanded
            return true
        try this.Store.SetSectionExpanded(name, expanded)
        catch as err {
            this.SetStatus("Section save failed", true, err.Message)
            return false
        }
        section.Expanded := expanded
        section.RefreshToggle()
        return true
    }

    AddCaptureField(key, x, y, width, backdrop, placeholder := "Set shortcut") {
        field := GuiInputField(this.Window, this.CustomDraw, x, y, width, GuiInputField.ShortcutHeight,
            backdrop, "single", placeholder, ObjBindMethod(this, "Clear", key), this.Tooltips)
        field.Edit.Opt("+ReadOnly")
        this.Fields[key] := field
        for control in field.Targets
            this.FieldKeys[control.Hwnd] := key
        return field
    }

    AddEnableButton(action, y, height, color) {
        ; Separate sibling controls stay clickable even when the input is locked.
        icon := this.Window.AddText("x" (this.RightControlEdge - 28) " y" y " w28 h" height
        " Center +0x200 Background" color, "")
        icon.SetFont("s13", "Segoe MDL2 Assets")
        icon.OnEvent("Click", ObjBindMethod(this, "ToggleActionEnabled", action))
        this.EnableButtons[action] := icon
        this.RowBackgrounds[action] := color
        return icon
    }

    CreateMappingRow(action, y) {
        output := HotkeySpec.MappingOutput(action)
        height := GuiInputField.ShortcutHeight
        triggerX := this.ContentLeft + 16
        arrowWidth := 20
        fieldWidth := (this.ShortcutRight - triggerX - arrowWidth) // 2
        arrowX := triggerX + fieldWidth
        triggerField := this.AddCaptureField(action, triggerX, y, fieldWidth, this.MappingColor, "Trigger shortcut")
        outputField := this.AddCaptureField(output, arrowX + arrowWidth, y, fieldWidth, this.MappingColor,
            "Action shortcut")
        arrow := this.Window.AddText("x" arrowX " y" y " w" arrowWidth " h" height
            " Center +0x200 c8863B8 Background" this.MappingColor, Chr(0x2192))
        arrow.SetFont("s14", "Segoe UI Symbol")
        remove := this.Window.AddButton("x" (this.ContentLeft - 6) " y" y " w18 h" height, Chr(0x2212))
        remove.OnEvent("Click", ObjBindMethod(this, "RemoveMapping", action))
        this.Tooltips.Add(remove, "Remove custom mapping")
        this.CustomDraw.Add(remove, ObjBindMethod(this, "DrawMappingButton", GuiTheme.RemoveMappingButtonColors))
        enable := this.AddEnableButton(action, y, height, this.MappingColor)
        return { Controls: [remove, arrow, enable], Fields: [triggerField, outputField] }
    }

    LayoutMappings(revealLast := false, show := false) {
        layout := GuiLayout(this.Window)
        desktop := this.Sections["Desktop"]
        desktop.Place(this.SectionsTop, layout)
        custom := this.Sections["Custom"]
        tool := this.Sections["Tool"]
        toolHeight := tool.HeaderHeight + (tool.Expanded ? tool.BodyHeight : 0)
        this.MappingTop := desktop.Top + desktop.Height + this.SectionGap
        this.EmptyWindowHeight := this.MappingTop + this.MappingHeaderHeight + this.SectionGap
            + toolHeight + this.FooterGap + this.FooterHeight
        count := this.PendingEnabled.Count - HotkeySpec.BuiltInActions.Length
        workArea := this.GetMappingWorkArea()
        availableHeight := (workArea.Bottom - workArea.Top - this.WindowFrameHeight) * 96 / A_ScreenDPI
        maxRows := Floor((availableHeight - this.EmptyWindowHeight) / this.MappingRowSpacing)
        this.MappingPageSize := custom.Expanded ? Min(count, 2, Max(1, maxRows)) : 0
        rowTop := this.MappingTop + this.MappingHeaderHeight
        ; Reuse hidden controls when a row is added after a removal or reset.
        while this.MappingRows.Length < count {
            action := this.MappingRows.Length + 1
            y := rowTop + (action - 1) * this.MappingRowSpacing
            this.MappingRows.Push(this.CreateMappingRow(action, y))
        }
        layout.Place(this.MappingScrollBar, rowTop, custom.Expanded && this.MappingPageSize < count,
            Max(1, this.MappingPageSize * this.MappingRowSpacing - 4))
        this.PositionMappingRows(revealLast ? count : this.MappingOffset, layout)

        custom.BodyHeight := this.MappingPageSize * this.MappingRowSpacing
        custom.Place(this.MappingTop, layout)
        tool.Place(custom.Top + custom.Height + this.SectionGap, layout)

        footerY := tool.Top + tool.Height + this.FooterGap
        for label in this.FooterLabels
            layout.Place(label, footerY)
        for button in [this.CheckUpdatesButton, this.SaveButton]
            layout.Place(button, footerY + 30)
        layout.Place(this.ResetButton, footerY + this.ResetButtonOffset)
        this.WindowHeight := footerY + this.FooterHeight
        if this.Visible || show {
            if !this.Visible {
                this.Window.Show("Hide w" this.WindowWidth " h" this.WindowHeight)
                GuiTheme.RoundPanel(this.Window, 14, false)
            }
            ; Grow the parent and its drawing region before revealing clipped children.
            layout.Resize(this.WindowWidth, this.WindowHeight, workArea)
        }
        layout.Apply(false)
        if this.Visible || show {
            if show
                this.Window.Show()
            layout.Paint()
        }
    }

    GetMappingWorkArea() {
        monitor := DllCall("MonitorFromWindow", "Ptr", this.Window.Hwnd, "UInt", 2, "Ptr")
        info := Buffer(40)
        NumPut("UInt", info.Size, info)
        if DllCall("GetMonitorInfoW", "Ptr", monitor, "Ptr", info, "Int")
            return { Top: NumGet(info, 24, "Int"), Bottom: NumGet(info, 32, "Int") }
        MonitorGetWorkArea(, , &top, , &bottom)
        return { Top: top, Bottom: bottom }
    }

    PositionMappingRows(offset, layout := unset) {
        ownLayout := !IsSet(layout)
        if ownLayout
            layout := GuiLayout(this.Window)
        count := this.PendingEnabled.Count - HotkeySpec.BuiltInActions.Length
        page := this.MappingPageSize
        this.MappingOffset := Min(Max(0, offset), count - page)
        for action, row in this.MappingRows {
            index := action - this.MappingOffset
            visible := index >= 1 && index <= page
            y := this.MappingTop + this.MappingHeaderHeight + (index - 1) * this.MappingRowSpacing
            for control in row.Controls
                layout.Place(control, y, visible)
            for field in row.Fields
                field.Place(y, visible, layout)
        }
        if page > 0 && page < count {
            state := count ":" page ":" this.MappingOffset
            if state != this.MappingScrollState {
                info := Buffer(28) ; SCROLLINFO with SIF_RANGE | SIF_PAGE | SIF_POS.
                NumPut("UInt", info.Size, "UInt", 7, "Int", 0, "Int", count - 1,
                    "UInt", page, "Int", this.MappingOffset, info)
                DllCall("SetScrollInfo", "Ptr", this.MappingScrollBar.Hwnd, "Int", 2, "Ptr", info, "Int", false, "Int")
                layout.Invalidate(this.MappingScrollBar)
                this.MappingScrollState := state
            }
        }
        if ownLayout
            layout.Apply()
    }

    OnMappingScroll(wParam, lParam, *) {
        if lParam != this.MappingScrollBar.Hwnd
            return
        offset := this.MappingOffset
        switch wParam & 0xFFFF {
            case 0: offset -= 1         ; SB_LINEUP
            case 1: offset += 1         ; SB_LINEDOWN
            case 2: offset -= this.MappingPageSize
            case 3: offset += this.MappingPageSize
            case 4, 5: offset := wParam >> 16
            case 6: offset := 0
            case 7: offset := this.MappingRows.Length
            default: return
        }
        if this.Capturing {
            this.StopCapture()
            this.HideStatus()
        }
        this.PositionMappingRows(offset)
    }

    AddMapping(*) {
        if this.Capturing
            return
        settings := HotkeySpec.CompleteSettings(this.Pending, this.PendingEnabled)
        if settings.Enabled.Count != this.PendingEnabled.Count
            return
        if !this.SetSectionExpanded("Custom", true)
            return
        HotkeySpec.AppendMapping(this.Pending, this.PendingEnabled)
        this.LayoutMappings(true)
        this.RefreshFields()
        this.SetStatus("Set both shortcuts")
    }

    RemoveMapping(action, *) {
        if this.Capturing
            this.StopCapture()
        if !this.PendingEnabled.Has(action)
            return
        ; Compact the row indexes so the existing controls can be reused.
        while this.PendingEnabled.Has(action + 1) {
            next := action + 1
            this.Pending[action] := this.Pending[next]
            this.Pending[HotkeySpec.MappingOutput(action)] := this.Pending[HotkeySpec.MappingOutput(next)]
            this.PendingEnabled[action] := this.PendingEnabled[next]
            action := next
        }
        this.Pending.Delete(action)
        this.Pending.Delete(HotkeySpec.MappingOutput(action))
        this.PendingEnabled.Delete(action)
        this.LayoutMappings()
        this.RefreshFields()
        this.SetSuccess("Mapping removed")
    }

    Show(*) {
        this.RefreshStartupButton()
        if !this.Capturing && !this.StatusIsError
            this.SetStatus("")
        this.LayoutMappings(, true)
        this.Visible := true
        if this.SaveButton.Enabled
            this.SaveButton.Focus()
    }

    Hide(*) {
        this.Tooltips.Hide()
        if IsObject(this.StarterMenu)
            this.StarterMenu.Hide()
        if this.Capturing {
            this.StopCapture()
            this.SetStatus("Capture cancelled")
        }
        this.Window.Hide()
        this.Visible := false
    }

    Toggle(*) {
        if this.Visible
            this.Hide()
        else
            this.Show()
        KeyWait("sc029") ; Prevent key auto-repeat from toggling repeatedly.
    }

    ShowTaskView(*) {
        if this.Capturing
            this.StopCapture()
        SendInput("#{Tab}")
    }

    CheckForUpdates(*) {
        if this.Capturing
            this.StopCapture()
        this.Updater.Check()
    }

    RestartSnippingTool(hotkeyName := "", *) {
        if this.Capturing
            this.StopCapture()
        ; Disabling a focused button can select the previous shortcut field.
        if this.SnippingToolButton.Focused
            DllCall("SetFocus", "Ptr", this.ShortcutInfo.Hwnd, "Ptr")
        this.SnippingToolButton.Enabled := false
        try {
            SnippingTool.Restart()
            this.SetSuccess("Snipping Tool reset")
        } catch as err {
            this.SetStatus("Snipping reset failed", true, err.Message)
        } finally {
            this.SnippingToolButton.Enabled := true
        }
        if hotkeyName != ""
            KeyWait(RegExReplace(hotkeyName, "^[\$\^!+#]+"))
    }

    RefreshStartupButton() {
        try enabled := this.Startup.IsEnabled()
        catch
            enabled := false
        this.StartupButton.SetFont("s13 c" (enabled ? "358A5B" : "98A2B3"), "Segoe MDL2 Assets")
        DllCall("RedrawWindow", "Ptr", this.StartupButton.Hwnd, "Ptr", 0, "Ptr", 0, "UInt", 0x101)
    }

    ToggleStartup(*) {
        if this.Capturing
            this.StopCapture()
        try {
            enabled := !this.Startup.IsEnabled()
            this.Startup.SetEnabled(enabled)
            this.RefreshStartupButton()
            this.SetSuccess(enabled ? "Starts with Windows" : "Windows startup off")
        } catch as err {
            this.RefreshStartupButton()
            this.SetStatus("Startup update failed", true, err.Message)
        }
    }

    ShowStartupMenu(window, control, *) {
        if !IsObject(control) || control.Hwnd != this.StartupButton.Hwnd
            return
        if this.Capturing
            this.StopCapture()
        this.Tooltips.Hide()
        startupMenu := Menu()
        startupMenu.Add("Startup folder (current user)", ObjBindMethod(this, "OpenStartupFolder", "shell:startup"))
        startupMenu.Add("Startup folder (all users)", ObjBindMethod(this, "OpenStartupFolder", "shell:common startup"))
        startupMenu.Show()
    }

    OpenStartupFolder(folder, *) {
        try Run('explorer.exe "' folder '"')
        catch as err
            this.SetStatus("Could not open startup folder", true, err.Message)
    }

    RefreshShowOnStartButton() {
        this.ShowOnStartButton.SetFont("s13 c" (this.ShowOnStart ? "358A5B" : "98A2B3"), "Segoe MDL2 Assets")
        DllCall("RedrawWindow", "Ptr", this.ShowOnStartButton.Hwnd, "Ptr", 0, "Ptr", 0, "UInt", 0x101)
    }

    ToggleShowOnStart(*) {
        if this.Capturing
            this.StopCapture()
        previousCritical := A_IsCritical
        Critical(true)
        try {
            enabled := !this.ShowOnStart
            this.Store.SetShowOnStart(enabled)
            this.ShowOnStart := enabled
            this.RefreshShowOnStartButton()
            this.SetSuccess(enabled ? "Show UI on launch" : "Start in background")
        } catch as err {
            this.SetStatus("UI startup update failed", true, err.Message)
        } finally {
            Critical(previousCritical)
        }
    }

    RefreshStartupGreetingButton() {
        this.StartupGreetingButton.SetFont("s15 c" (this.Starter.Auto ? "C25478" : "98A2B3"),
        "Segoe UI Symbol")
        ; Repaint the visible glyph when only its color changes.
        DllCall("RedrawWindow", "Ptr", this.StartupGreetingButton.Hwnd, "Ptr", 0, "Ptr", 0, "UInt", 0x101)
    }

    ShowStarterMenu(window, control, *) {
        if !IsObject(control) || control.Hwnd != this.StartupGreetingButton.Hwnd
            return
        if this.Capturing
            this.StopCapture()
        this.Tooltips.Hide()
        try this.BuildStarterMenu().Show(this.StartupGreetingButton)
        catch as err
            this.SetStatus("Today msgs settings failed", true, err.Message)
    }

    BuildStarterMenu() {
        if !IsObject(this.StarterMenu)
            this.StarterMenu := StarterSettingsPopup(this)
        return this.StarterMenu
    }

    FormatStarterDuration(duration) {
        return RTrim(RTrim(Format("{:.3f}", duration / 1000), "0"), ".")
    }

    SaveStarterSetting(key, value, *) {
        previousCritical := A_IsCritical
        Critical(true)
        try {
            settings := this.Store.SetStarterSettings(Map(key, value))
            this.Starter.ApplySettings(settings)
            this.RefreshStartupGreetingButton()
            this.SetSuccess("Today msgs saved")
            if (key = "StarterLoop" && !settings["StarterLoop"]) || (key = "StarterAuto" && !settings["StarterAuto"])
                this.Starter.Close()
            return true
        } catch as err {
            this.SetStatus("Today msgs update failed", true, err.Message)
            return false
        } finally {
            Critical(previousCritical)
        }
    }

    ToggleStartupGreeting(*) {
        if this.Capturing
            this.StopCapture()
        previousCritical := A_IsCritical
        Critical(true)
        try {
            enabled := !this.Store.LoadStarterSettings()["StarterAuto"]
            if !this.SaveStarterSetting("StarterAuto", enabled)
                return
            this.SetSuccess(enabled ? "Today msgs on" : "Today msgs off")
            if enabled
                this.ShowTodayMessage()
        } catch as err {
            this.SetStatus("Today msgs toggle failed", true, err.Message)
        } finally {
            Critical(previousCritical)
        }
    }

    ShowTodayMessage(repeating := false) {
        if !this.StartupMessages.Length
            return
        try {
            this.Starter.ApplySettings(this.Store.LoadStarterSettings())
            this.RefreshStartupGreetingButton()
            if repeating && (!this.Starter.Auto || !this.Starter.LoopDelay)
                return
            this.Starter.Show(this.StartupMessages[Random(1, this.StartupMessages.Length)])
            if IsObject(this.StarterMenu)
                this.StarterMenu.Raise()
        } catch as err
            this.SetStatus("Today msgs display failed", true, err.Message)
    }

    RefreshFields() {
        for action, enabled in this.PendingEnabled {
            output := HotkeySpec.MappingOutput(action)
            this.RefreshField(action, enabled, output != "")
            if output != ""
                this.RefreshField(output, enabled, true)
            enableIcon := this.EnableButtons[action]
            enableIcon.Text := Chr(0xE73E) ; Check mark in the built-in Windows icon font.
            enableIcon.SetFont("s13 bold c" (enabled ? "358A5B" : "98A2B3"), "Segoe MDL2 Assets")
            enableIcon.Opt("Background" this.RowBackgrounds[action])
        }
    }

    RefreshField(key, enabled, compact) {
        text := HotkeySpec.Display(this.Pending[key], compact ? "+" : " + ")
        this.Fields[key].SetDisplay(text, enabled)
    }

    ToggleActionEnabled(action, *) {
        if this.Capturing
            this.StopCapture()
        enabled := this.PendingEnabled.Clone()
        enabled[action] := !enabled[action]
        if enabled[action] {
            try HotkeySpec.Validate(this.Pending, enabled)
            catch as err {
                this.SetStatus("Shortcut conflict", true, err.Message)
                return
            }
        }
        this.PendingEnabled := enabled
        this.RefreshFields()
        this.SetSuccess(enabled[action] ? "Enabled" : "Disabled")
    }

    RefreshMonitorDirection() {
        this.MonitorDirectionButton.Text := Chr(this.PendingMonitorDirection = 1 ? 0x2193 : 0x2191)
    }

    ToggleMonitorDirection(*) {
        if this.Capturing
            this.StopCapture()
        this.PendingMonitorDirection := -this.PendingMonitorDirection
        this.RefreshMonitorDirection()
        this.SetSuccess((this.PendingMonitorDirection = 1 ? "Next" : "Prev") " monitor")
    }

    SetStatus(message, isError := false, details := "", tone := "guide") {
        this.StatusTone := isError ? "error" : (message = "" ? "idle" : tone)
        if message = ""
            message := this.ShortcutHints[1] " | " this.ShortcutHints[2]
        this.StatusIsError := isError
        this.StatusDetails := details
        this.Status.Text := message . (isError && details != "" ? " " Chr(0x24D8) : "")
        this.Status.Visible := this.Status.Text != ""
        DllCall("RedrawWindow", "Ptr", this.Status.Hwnd, "Ptr", 0, "Ptr", 0, "UInt", 0x101)
        this.RefreshSettingsButtons()
    }

    SetSuccess(message) {
        this.SetStatus(message, , , "success")
    }

    HideStatus() {
        this.StatusIsError := false
        this.StatusDetails := ""
        this.StatusTone := "idle"
        this.Status.Text := ""
        this.Status.Visible := false
        DllCall("RedrawWindow", "Ptr", this.Status.Hwnd, "Ptr", 0, "Ptr", 0, "UInt", 0x101)
        this.RefreshSettingsButtons()
    }

    HasUnsavedChanges(settings := unset) {
        if !IsSet(settings)
            settings := HotkeySpec.CompleteSettings(this.Pending, this.PendingEnabled)
        if this.PendingMonitorDirection != this.SavedMonitorDirection || settings.Values.Count != this.Saved.Count
            return true
        for key, value in settings.Values {
            if !this.Saved.Has(key) || value != this.Saved[key]
                return true
        }
        for action, enabled in settings.Enabled {
            if enabled != this.SavedEnabled[action]
                return true
        }
        return false
    }

    DrawSaveButton(button, notification) {
        return GuiTheme.DrawSaveButton(button, notification, this.HasUnsavedChanges())
    }

    DrawUtilityButton(button, notification) {
        return GuiTheme.DrawUtilityButton(button, notification)
    }

    DrawSnippingToolButton(button, notification) {
        return GuiTheme.DrawUtilityButton(button, notification, false, , this.SnippingToolColor)
    }

    DrawUpdateButton(button, notification) {
        return GuiTheme.DrawUtilityButton(button, notification, true)
    }

    DrawMappingButton(colors, button, notification) {
        return GuiTheme.DrawUtilityButton(button, notification, true, colors, this.MappingColor)
    }

    DrawStatus(button, notification) {
        return GuiTheme.DrawStatus(button, notification, this.StatusTone, this.ToolbarColor, this.ShortcutHints)
    }

    RefreshSettingsButtons() {
        settings := HotkeySpec.CompleteSettings(this.Pending, this.PendingEnabled)
        unfinished := settings.Enabled.Count != this.PendingEnabled.Count
        this.AddMappingButton.Enabled := !this.Capturing && !unfinished
        this.SaveButton.Enabled := !this.Capturing && (!unfinished || this.HasUnsavedChanges(settings))
        DllCall("RedrawWindow", "Ptr", this.SaveButton.Hwnd, "Ptr", 0, "Ptr", 0, "UInt", 0x101)
    }

    ShowStatusDetails(*) {
        if this.StatusIsError && this.StatusDetails != ""
            MsgBox(this.StatusDetails, this.Window.Title, 16)
    }

    Clear(fieldKey, *) {
        if this.Capturing
            this.StopCapture()
        this.Pending[fieldKey] := ""
        this.RefreshFields()
        this.SetSuccess("Cleared")
    }

    UseDefaults(*) {
        try values := HotkeySpec.Validate(this.DefaultKeys)
        catch as err {
            this.SetStatus("Invalid default shortcuts", true, err.Message)
            return
        }
        enabled := HotkeySpec.EnabledDefaults()
        for action, isEnabled in this.PendingEnabled {
            if !(action is Integer)
                continue
            output := HotkeySpec.MappingOutput(action)
            values[action] := this.Pending.Get(action, "")
            values[output] := this.Pending.Get(output, "")
            enabled[action] := isEnabled
        }
        this.Pending := values
        this.PendingEnabled := enabled
        this.PendingMonitorDirection := 1
        this.LayoutMappings()
        this.RefreshFields()
        this.RefreshMonitorDirection()
        this.SetSuccess("Defaults selected")
    }

    Apply(*) {
        previousCritical := A_IsCritical
        Critical(true)
        try {
            settings := HotkeySpec.CompleteSettings(this.Pending, this.PendingEnabled)
            values := HotkeySpec.Validate(settings.Values, settings.Enabled)
            active := HotkeySpec.ActiveValues(values, settings.Enabled)
            HotkeySpec.CheckAvailability(active)
            previous := this.Bindings.Current.Clone()
            this.Bindings.Replace(active)
            try this.Store.Save(values, this.PendingMonitorDirection, settings.Enabled)
            catch as err {
                this.Bindings.Replace(previous)
                throw err
            }
            for key, value in values
                this.Pending[key] := value
            this.Saved := values
            this.SavedEnabled := settings.Enabled
            this.MonitorDirection := this.PendingMonitorDirection
            this.SavedMonitorDirection := this.MonitorDirection
            this.RefreshFields()
            this.SetSuccess(settings.Enabled.Count = this.PendingEnabled.Count ? "Saved" : "Saved complete settings")
            return true
        } catch as err {
            this.SetStatus("Save failed", true, err.Message)
            return false
        } finally {
            Critical(previousCritical)
        }
    }

    BeginCapture(fieldKey, *) {
        field := this.Fields[fieldKey]
        if !field.Edit.Enabled
            return
        if this.Capturing {
            if this.CaptureField = fieldKey
                return
            this.StopCapture()
        }
        this.Bindings.CancelChord()
        this.Capturing := true
        this.CaptureField := fieldKey
        this.CaptureSequence := fieldKey is Integer || !this.PendingEnabled.Has(fieldKey)
        this.CaptureFirst := ""
        this.CaptureStrokeKey := ""
        this.CaptureResult := ""
        this.CaptureCancelled := false
        this.Pressed := Map()
        for name in ["LControl", "RControl", "LAlt", "RAlt", "LShift", "RShift", "LWin", "RWin"] {
            if GetKeyState(name, "P")
                this.Pressed[Format("sc{:03X}", GetKeySC(name))] := GetKeyVK(name)
        }
        field.SetDisplay("Press keys...", true, true)
        if this.Visible
            field.Focus()
        this.ResetButton.Enabled := false
        this.SetStatus("Press keys; Esc cancels")
        ; Suspend only this script's action bindings. Suppress the captured key,
        ; keeping modifiers visible so their logical down/up state stays balanced.
        Suspend(true)
        try {
            this.Hook := InputHook("L0 T10 I1")
            this.Hook.KeyOpt("{All}", "NS")
            this.Hook.KeyOpt("{LControl}{RControl}{LAlt}{RAlt}{LShift}{RShift}{LWin}{RWin}", "V")
            this.Hook.OnKeyDown := ObjBindMethod(this, "CaptureDown")
            this.Hook.OnKeyUp := ObjBindMethod(this, "CaptureUp")
            this.Hook.OnEnd := ObjBindMethod(this, "CaptureEnd")
            this.Hook.Start()
            for key in this.CaptureMouseKeys
                Hotkey(key, this.CaptureClickCallback, "On S I1 T1")
            if GetKeyState("Alt", "P") || GetKeyState("LWin", "P") || GetKeyState("RWin", "P")
                this.MaskMenu()
        } catch as err {
            this.StopCapture()
            this.SetStatus("Capture failed", true, err.Message)
        }
    }

    CaptureDown(hook, vk, sc) {
        if !this.Capturing || hook != this.Hook
            return
        token := sc ? Format("sc{:03X}", sc) : Format("vk{:02X}", vk)
        this.Pressed[token] := vk
        if HotkeySpec.IsModifier(vk) {
            if vk = 0x12 || vk = 0xA4 || vk = 0xA5 || vk = 0x5B || vk = 0x5C
                this.MaskMenu()
            return
        }
        if this.CaptureResult != "" || this.CaptureCancelled
            return
        SetTimer(this.CaptureTimer, 0)
        modifiers := HotkeySpec.ModifiersDown(this.Pressed)
        if vk = 0x1B && modifiers = ""
            this.CaptureCancelled := true
        else {
            this.CaptureStrokeKey := token
            this.CaptureResult := modifiers . token
        }
        this.SetStatus("Release all keys")
    }

    CaptureUp(hook, vk, sc) {
        if !this.Capturing || hook != this.Hook
            return
        token := sc ? Format("sc{:03X}", sc) : Format("vk{:02X}", vk)
        if this.Pressed.Has(token)
            this.Pressed.Delete(token)
        if this.CaptureSequence && this.CaptureFirst = "" && this.CaptureResult != ""
            && token = this.CaptureStrokeKey {
            this.CaptureFirst := this.CaptureResult
            this.CaptureResult := ""
            text := HotkeySpec.Display(this.CaptureFirst, "+") ", " Chr(0x2026)
            this.Fields[this.CaptureField].SetDisplay(text, true, true)
            this.SetStatus("Next keys or wait")
            hook.Timeout := 10
            SetTimer(this.CaptureTimer, -HotkeySpec.SequenceTimeout)
            return
        }
        if this.Pressed.Count || (this.CaptureResult = "" && !this.CaptureCancelled)
            return
        this.FinishCapture()
    }

    FinishCapture() {
        if !this.Capturing
            return
        fieldKey := this.CaptureField
        value := Trim(this.CaptureFirst " " this.CaptureResult)
        cancelled := this.CaptureCancelled
        this.StopCapture()
        if cancelled {
            this.SetStatus("Capture cancelled")
            return
        }
        try {
            if this.PendingEnabled.Has(fieldKey) {
                key := HotkeySpec.ValidateTrigger(value, this.CaptureSequence)
                for other, enabled in this.PendingEnabled {
                    if other = fieldKey || !this.PendingEnabled[fieldKey] || !enabled
                        continue
                    try existing := HotkeySpec.NormalizeMapping(this.Pending[other])
                    catch
                        continue
                    if HotkeySpec.TriggersConflict(key, existing)
                        throw ValueError("That shortcut conflicts with " HotkeySpec.Label(other) ".")
                }
            } else {
                key := HotkeySpec.NormalizeMapping(value)
            }
            this.Pending[fieldKey] := key
            this.RefreshFields()
            this.SetSuccess("Captured")
        } catch as err {
            this.SetStatus("Shortcut rejected", true, err.Message)
        }
    }

    CaptureEnd(hook) {
        if this.Capturing && hook = this.Hook {
            this.StopCapture()
            this.SetStatus("Capture timed out")
        }
    }

    MaskMenu() {
        ; An unused virtual key prevents Alt/Win releases opening a menu while the
        ; actual captured key is suppressed. Level 0 is ignored by the capture hook.
        SendLevel(0)
        SendEvent("{Blind}{vkE8}")
    }

    StopCapture() {
        this.Capturing := false
        SetTimer(this.CaptureTimer, 0)
        hook := this.Hook
        this.Hook := 0
        if IsObject(hook)
            hook.Stop()
        for key in this.CaptureMouseKeys {
            try Hotkey(key, "Off")
        }
        Suspend(false)
        this.RefreshFields()
        this.ResetButton.Enabled := true
        this.RefreshSettingsButtons()
    }

    OnFieldClick(wParam, lParam, message, hwnd) {
        this.CancelCaptureOutside(hwnd)
        fieldKey := this.FieldKeys.Get(hwnd, "")
        ; Mouse-down also starts capture for an edit that already has focus.
        if message = 0x0201 && fieldKey != "" && this.Fields[fieldKey].Edit.Enabled {
            this.BeginCapture(fieldKey)
        } else {
            focusedKey := this.FieldKeys.Get(DllCall("GetFocus", "Ptr"), "")
            ; Move focus to the toolbar label so the dialog won't advance to another edit.
            if focusedKey != "" && focusedKey != fieldKey
                DllCall("SetFocus", "Ptr", this.ShortcutInfo.Hwnd, "Ptr")
        }
    }

    OnCaptureMouseClick(*) {
        if !this.Capturing
            return
        MouseGetPos(, , , &controlHwnd, 2)
        this.CancelCaptureOutside(controlHwnd)
    }

    CancelCaptureOutside(hwnd) {
        if this.Capturing && this.FieldKeys.Get(hwnd, "") != this.CaptureField {
            if this.FieldKeys.Has(hwnd) && this.CaptureFirst != "" && this.CaptureResult = ""
            && !this.CaptureCancelled
                this.FinishCapture()
            else {
                this.StopCapture()
                this.HideStatus()
            }
        }
    }

    OnActivate(wParam, lParam, message, hwnd) {
        if this.Capturing && hwnd = this.Window.Hwnd && (wParam & 0xFFFF) = 0 {
            this.StopCapture()
            this.HideStatus()
        }
    }

    SwitchDesktop(direction, *) {
        if this.Capturing
            return
        try this.Desktops.Cycle(direction)
        catch as err
            TrayTip(err.Message, "Magix - Could not switch desktop", 3)
    }

    MoveMonitor(*) {
        if this.Capturing
            return
        try MonitorMover.MoveToNext(, this.MonitorDirection)
    }

    SwapMonitors(*) {
        if this.Capturing
            return
        try MonitorMover.SwapWithNext()
    }

    ToggleAllDesktops(hotkeyName := "", *) {
        if this.Capturing
            return
        hwnd := MonitorMover.ActiveWindow()
        if !hwnd
            return
        try {
            pinned := WindowPinning.Toggle(hwnd)
            this.Feedback.Flash(hwnd, pinned ? "32D74B" : "FF9F0A")
        }
        catch as err
            TrayTip(err.Message, "Magix - Could not pin/unpin window", 3)
        ; A held key should change the pin once, even when keyboard repeat starts.
        if hotkeyName != ""
            KeyWait(RegExReplace(hotkeyName, "^[\$\^!+#]+"))
    }

    ToggleSecondScreen(hotkeyName := "", *) {
        if this.Capturing
            return
        try {
            enabled := DisplayProjection.Toggle()
            this.SetSuccess(enabled ? "Second screen enabled" : "PC screen only")
        } catch as err {
            this.SetStatus("Display switch failed", true, err.Message)
            TrayTip(err.Message, "Magix - Could not switch displays", 3)
        }
        ; Avoid repeatedly switching displays while the shortcut is held down.
        if hotkeyName != ""
            KeyWait(RegExReplace(hotkeyName, "^[\$\^!+#]+"))
    }

    OnExit(*) {
        if IsObject(this.StarterMenu)
            this.StarterMenu.Destroy()
        this.Starter.Close()
        this.Updater.Shutdown()
        this.Bindings.CancelChord()
        if this.Capturing
            this.StopCapture()
        this.Feedback.Stop()
        this.TitleBar.Destroy()
        this.Tooltips.Destroy()
        this.CustomDraw.Destroy()
    }
}
