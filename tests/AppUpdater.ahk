#Requires AutoHotkey v2.0
#Include ..\main.ahk

try {
    checks := [
        ["1.2.2", "1.2.1", true],
        ["1.10.0", "1.9.9", true],
        ["2.0.0", "1.99.99", true],
        ["1.2.1", "1.2.1", false],
        ["1.2.1", "1.2.1.0", false],
        ["1.2.0", "1.2.1", false],
        ["0.9.9", "1.0.0", false]]
    for check in checks {
        if AppUpdater.IsNewer(check[1], check[2]) != check[3]
            throw Error("Version comparison failed: " check[1] " / " check[2])
    }
    for invalid in ["v1.2.3", "1.2", "1.2.3-beta", "01.2.3", "invalid"] {
        rejected := false
        try AppUpdater.IsNewer(invalid, "1.0.0")
        catch ValueError
            rejected := true
        if !rejected
            throw Error("Invalid release version accepted: " invalid)
    }
    FileAppend("PASS: AHK VerCompare and invalid-version checks (12)`n", "*")
    ExitApp(0)
} catch as err {
    FileAppend("FAIL: " err.Message "`n", "**")
    ExitApp(1)
}
