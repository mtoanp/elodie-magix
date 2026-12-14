#Requires AutoHotkey v2.0

class SnippingTool {
    static Restart() {
        failures := ""
        ; Attempt both executables even if Windows refuses to stop one of them.
        for name in ["SnippingTool.exe", "ScreenClippingHost.exe"] {
            try this.StopProcess(name)
            catch as err
                failures .= (failures = "" ? "" : "`n") name ": " err.Message
        }
        if failures != ""
            throw Error(failures)
        ; Leave activation to Windows on the next Win + Shift + S.
    }

    static StopProcess(name) {
        started := A_TickCount
        ; ProcessClose only terminates one instance at a time. Missing processes
        ; already satisfy the reset; bound retries if a process keeps respawning.
        while pid := ProcessExist(name) {
            if A_TickCount - started >= 3000
                throw Error("The process is still running. Try again.")
            if !ProcessClose(pid) && ProcessExist(pid)
                throw Error("Windows could not terminate the process.")
            if ProcessWaitClose(pid, 1)
                throw Error("The process did not exit within 1 second.")
        }
    }
}
