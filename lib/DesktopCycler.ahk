#Requires AutoHotkey v2.0

class DesktopCycler {
    static RegistryKey := "HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\VirtualDesktops"

    __New() {
        this.Busy := false
        sessionId := 0
        this.SessionKey := ""
        if DllCall("ProcessIdToSessionId", "UInt", DllCall("GetCurrentProcessId", "UInt"),
            "UInt*", &sessionId, "Int") {
            this.SessionKey := "HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\SessionInfo\"
                . sessionId "\VirtualDesktops"
        }
    }

    Cycle(direction) {
        ; Next and previous must not interleave while Windows processes a wrap.
        if this.Busy
            return false
        this.Busy := true
        try {
            state := this.ReadState()
            plan := DesktopCycler.Plan(state.Current, state.Count, direction)
            loop plan.Steps {
                nextIndex := state.Current + (plan.Direction = "Right" ? 1 : -1)
                expectedId := SubStr(state.Order, (nextIndex - 1) * 32 + 1, 32)
                this.SendStep(plan.Direction)
                state := this.WaitForDesktop(expectedId, state.Order)
            }
            return plan.Steps > 0
        } finally {
            this.Busy := false
        }
    }

    static Plan(current, count, direction) {
        if direction != "Right" && direction != "Left"
            throw ValueError("Desktop direction must be Right or Left.")
        if count < 1 || current < 1 || current > count
            throw ValueError("The current virtual desktop is outside the desktop list.")
        if count = 1
            return {Direction: direction, Steps: 0}
        if direction = "Right" && current = count
            return {Direction: "Left", Steps: count - 1}
        if direction = "Left" && current = 1
            return {Direction: "Right", Steps: count - 1}
        return {Direction: direction, Steps: 1}
    }

    ReadState() {
        previousView := A_RegView
        try {
            if A_Is64bitOS
                SetRegView(64)
            order := RegRead(DesktopCycler.RegistryKey, "VirtualDesktopIDs", "")
            current := RegRead(DesktopCycler.RegistryKey, "CurrentVirtualDesktop", "")
            ; Windows 10 stores the current desktop under the process session.
            if current = "" && this.SessionKey != ""
                current := RegRead(this.SessionKey, "CurrentVirtualDesktop", "")
            return DesktopCycler.DecodeState(order, current)
        } finally {
            SetRegView(previousView)
        }
    }

    static DecodeState(order, current) {
        ; RegRead returns REG_BINARY GUIDs as 32-character hexadecimal strings.
        if order = "" && current = ""
            return {Count: 1, Current: 1, Id: "", Order: ""}
        if order = "" || Mod(StrLen(order), 32) || !RegExMatch(order, "i)^[0-9a-f]+$")
            throw Error("Windows has not provided a valid virtual desktop list.")
        count := StrLen(order) // 32
        ; Before the first desktop switch in a Windows 10 session, the current ID
        ; may not have been persisted yet. That session starts on the first desktop.
        if current = ""
            current := SubStr(order, 1, 32)
        if StrLen(current) != 32 || !RegExMatch(current, "i)^[0-9a-f]+$")
            throw Error("Windows has not provided a valid current virtual desktop.")
        loop count {
            if SubStr(order, (A_Index - 1) * 32 + 1, 32) = current
                return {Count: count, Current: A_Index, Id: current, Order: order}
        }
        throw Error("The desktop layout is changing. Try the shortcut again.")
    }

    SendStep(direction) {
        SendInput("#^{" direction "}")
    }

    WaitForDesktop(expectedId, expectedOrder, timeoutMs := 1500) {
        started := A_TickCount
        loop {
            state := this.ReadState()
            if state.Order != expectedOrder
                throw Error("The desktop list changed during switching. Try again.")
            if state.Id = expectedId
                return state
            if A_TickCount - started >= timeoutMs
                throw Error("Windows did not complete the desktop switch. Try again.")
            ; Explorer updates its current-desktop registry value asynchronously.
            Sleep(20)
        }
    }
}
