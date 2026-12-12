#Requires -Version 5.1
[CmdletBinding()]
param(
    [string]$AutoHotkey = 'C:\Program Files\AutoHotkey\v2\AutoHotkey64.exe',
    [string]$Compiler = 'C:\Program Files\AutoHotkey\Compiler\Ahk2Exe.exe',
    [switch]$KeepWork,
    [string]$TestPattern = '.*'
)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$project = Split-Path -Parent $PSScriptRoot
. (Join-Path $project 'lib\UpdateWorker.ps1')
Set-ReleaseApi 'https://api.github.com/repos/mtoanp/elodie-magix/releases/latest'
$script:Passed = 0
$script:Failed = [Collections.Generic.List[string]]::new()
$script:UnicodeNotes = [string][char]0x65E5 + [char]0x672C + [char]0x8A9E
$work = Join-Path $PSScriptRoot ('.work-' + [guid]::NewGuid().ToString('N'))
[IO.Directory]::CreateDirectory($work) | Out-Null
function Assert([bool]$Condition, [string]$Message) {
    if (-not $Condition) { throw $Message }
}
function Test([string]$Name, [scriptblock]$Body) {
    if ($Name -notmatch $TestPattern) { return }
    try { & $Body; $script:Passed++; Write-Output "PASS: $Name" }
    catch { $script:Failed.Add($Name); Write-Warning "FAIL: $Name - $($_.Exception.Message)" }
}
function Expect-Failure([scriptblock]$Body, [string]$Pattern) {
    $message = ''
    try { & $Body } catch { $message = $_.Exception.Message }
    Assert ($message -match $Pattern) "Expected '$Pattern', got '$message'"
}
function New-Release([string]$Executable, [string]$Version = '1.2.2') {
    return [pscustomobject]@{
        tag_name = "v$Version"; draft = $false; prerelease = $false
        body = "Unicode: $script:UnicodeNotes"
        assets = @([pscustomobject]@{
            name = 'Magix fixture.exe'; state = 'uploaded'
            size = (Get-Item -LiteralPath $Executable).Length
            digest = 'sha256:' + (Get-FileHash -LiteralPath $Executable -Algorithm SHA256).Hash.ToLowerInvariant()
            browser_download_url = "https://github.com/mtoanp/elodie-magix/releases/download/v$Version/Magix%20fixture.exe"
        })
    }
}
function Start-Fixture([string]$Path, [string]$Arguments = '') {
    $info = [Diagnostics.ProcessStartInfo]::new()
    $info.FileName = $Path
    $info.WorkingDirectory = [IO.Path]::GetDirectoryName($Path)
    $info.UseShellExecute = $false
    $info.CreateNoWindow = $true
    $info.Arguments = $Arguments
    $process = [Diagnostics.Process]::Start($info)
    $null = $process.Handle
    return $process
}
function Stop-Fixture([string]$Path) {
    foreach ($process in @(Get-Process | Where-Object { try { $_.Path -ieq $Path } catch { $false } })) {
        if (-not $process.HasExited) { $process.Kill(); $null = $process.WaitForExit(5000) }
        $process.Dispose()
    }
}
function New-Scenario([string]$Name, [string]$Arguments = '') {
    $directory = Join-Path $work $Name
    [IO.Directory]::CreateDirectory($directory) | Out-Null
    $target = Join-Path $directory "Portable app's [test].exe"
    [IO.File]::Copy($oldExe, $target)
    [IO.File]::WriteAllText((Join-Path $directory 'config.ini'), '[Custom] Preserve=all settings')
    $parent = Start-Fixture $target $Arguments
    Assert (-not $parent.WaitForExit(200)) 'Fixture did not start.'
    return [pscustomobject]@{Directory = $directory; Target = $target; Parent = $parent}
}
function Stop-Scenario($Scenario) {
    if (-not $Scenario.Parent.HasExited) { $Scenario.Parent.Kill(); $null = $Scenario.Parent.WaitForExit(5000) }
    $Scenario.Parent.Dispose()
    Stop-Fixture $Scenario.Target
}
try {
    $ahkTest = Start-Process -FilePath $AutoHotkey -ArgumentList @('/ErrorStdOut', ('"' + (Join-Path $PSScriptRoot 'AppUpdater.ahk') + '"')) -PassThru -WindowStyle Hidden -RedirectStandardOutput (Join-Path $work 'ahk.out') -RedirectStandardError (Join-Path $work 'ahk.err')
    $null = $ahkTest.Handle
    Assert ($ahkTest.WaitForExit(10000)) 'AHK version tests timed out.'
    Get-Content -LiteralPath (Join-Path $work 'ahk.out')
    Assert ($ahkTest.ExitCode -eq 0) ('AHK version tests failed: ' + [IO.File]::ReadAllText((Join-Path $work 'ahk.err')))
    $certificate = Get-ChildItem 'Cert:\CurrentUser\My' -CodeSigningCert |
        Where-Object { (Get-BytesHash $_.RawData) -ceq $script:PublisherCertificateHash -and $_.HasPrivateKey } | Select-Object -First 1
    Assert ($null -ne $certificate) 'The pinned signing key is needed for signed test fixtures.'
    [IO.Directory]::CreateDirectory((Join-Path $work 'lib')) | Out-Null
    [IO.File]::Copy((Join-Path $project 'lib\UpdateWorker.ps1'), (Join-Path $work 'lib\UpdateWorker.ps1'))
    foreach ($version in @('1.2.1', '1.2.2')) {
        $source = Join-Path $work "fixture-$version.ahk"
        $exe = Join-Path $work "fixture-$version.exe"
        $code = @'
#Requires AutoHotkey v2.0
#SingleInstance Off
;@Ahk2Exe-SetVersion __VERSION__
;@Ahk2Exe-SetName Magix fixture
;@Ahk2Exe-SetOrigFilename Magix fixture.exe
#Include __PROJECT__\lib\BuildMetadata.ahk
#Include __PROJECT__\lib\GuiTheme.ahk
#Include __PROJECT__\lib\AppUpdater.ahk
testHost := FixtureApp()
testUpdater := AppUpdater(testHost)
Persistent(true)
for arg in A_Args {
    if arg = "--cleanup-on-exit" {
        testUpdater.RestartPending := true
        OnExit((*) => testUpdater.Shutdown())
        SetTimer(() => (FileExist(A_ScriptDir "\exit.signal") ? ExitApp() : 0), 50)
    }
    if arg = "--test-updater-ui" {
        app := FixtureApp()
        updater := AppUpdater(app)
        updater.Check()
        SetTimer(updater.PollCallback, 0)
        if !FileExist(updater.Directory "\worker.ps1") || !updater.WorkerRunning()
            ExitApp(2)
        directory := updater.Directory
        updater.Close()
        if updater.Busy || DirExist(directory)
            ExitApp(3)
        app.Window.Destroy()
        ExitApp(0)
    }
    if arg = "--test-completion-ui" {
        app := FixtureApp()
        updater := FixtureUpdater(app)
        updater.Directory := A_Temp "\ElodieMagix-update-" updater.NewToken()
        DirCreate(updater.Directory)
        updater.OpenDialog()
        updater.Busy := true
        updater.Phase := "Update"
        updater.WorkerStarted := A_TickCount
        updater.LatestVersion := "1.2.2"
        directory := updater.Directory
        status := directory "\status.ini"
        IniWrite("1.2.2", status, "Update", "Version")
        IniWrite("ready", status, "Update", "State")
        updater.Poll()
        if !updater.Installing || !FileExist(directory "\commit") || app.Saved != 1
            ExitApp(4)
        updater.Poll()
        if app.Saved != 1
            ExitApp(5)
        IniWrite("complete", status, "Update", "State")
        updater.Running := false
        updater.Poll()
        if !updater.Notified || updater.Busy || !updater.RestartPending || app.CheckUpdatesButton.Enabled || DirExist(directory)
            ExitApp(6)
        FileAppend("passed", A_ScriptDir "\completion-ui.txt")
        app.Window.Destroy()
        ExitApp(0)
    }
    if arg = "--restart-after-update" {
        while !FileExist(A_ScriptDir "\restart.signal")
            Sleep(25)
        testUpdater.LatestVersion := "1.2.2"
        testUpdater.RestartPending := true
        ; Give the separate restart process time to see this instance still alive.
        OnExit((*) => (Sleep(1500), testUpdater.Shutdown()))
        testUpdater.ShowUpdateSuccess()
        PostMessage(0x00F5, 0, 0, testUpdater.ResultButton.Hwnd) ; BM_CLICK
    }
}
if A_Args.Length = 0 && FileExist(A_ScriptDir "\restart.signal") {
    oldPid := Integer(FileRead(A_ScriptDir "\restart.signal"))
    report := GetAppVersion() "|" DllCall("GetCurrentProcessId", "UInt") "|" ProcessExist(oldPid) "|" (A_WorkingDir = A_ScriptDir)
    FileAppend(report, A_ScriptDir "\restarted.tmp")
    FileMove(A_ScriptDir "\restarted.tmp", A_ScriptDir "\restarted.txt")
}
class FixtureApp {
    __New() {
        this.Window := Gui()
        this.CheckUpdatesButton := this.Window.AddButton(, "Check for updates")
        this.Saved := 0
    }
    SetStatus(*) {
    }
    Apply(*) {
        this.Saved++
        return true
    }
}
class FixtureUpdater extends AppUpdater {
    __New(app) {
        super.__New(app)
        this.Running := true
        this.Notified := false
    }
    WorkerRunning() {
        return this.Running
    }
    ShowUpdateSuccess() {
        this.Notified := true
    }
}
'@
        [IO.File]::WriteAllText($source, $code.Replace('__VERSION__', $version).Replace('__PROJECT__', $project), [Text.Encoding]::UTF8)
        $compile = Start-Process -FilePath $Compiler -ArgumentList @('/in', ('"' + $source + '"'), '/out', ('"' + $exe + '"'), '/base', ('"' + $AutoHotkey + '"'), '/silent') -PassThru -WindowStyle Hidden
        $null = $compile.Handle
        Assert ($compile.WaitForExit(30000)) 'Fixture compilation timed out.'
        Assert ($compile.ExitCode -eq 0 -and [IO.File]::Exists($exe)) 'Fixture compilation failed.'
        $signature = Set-AuthenticodeSignature -LiteralPath $exe -Certificate $certificate -HashAlgorithm SHA256 -IncludeChain Signer
        Assert ($null -ne $signature.SignerCertificate) 'Fixture signing failed.'
        Assert-PublisherSignature $exe
    }
    $oldExe = Join-Path $work 'fixture-1.2.1.exe'
    $newExe = Join-Path $work 'fixture-1.2.2.exe'
    $oldHash = (Get-FileHash -LiteralPath $oldExe -Algorithm SHA256).Hash
    $release = Get-ReleaseMetadata (New-Release $newExe) 'Magix fixture.exe'
    Test 'stable release, Unicode notes, original filename, SHA-256 metadata' {
        Assert ($release.Version -eq '1.2.2' -and -not $release.AssetError -and $release.Notes.Contains($script:UnicodeNotes)) 'Valid metadata rejected.'
    }
    Test 'compiled update dialog, worker extraction, asynchronous launch and cancellation' {
        $process = Start-Process -FilePath $oldExe -ArgumentList '--test-updater-ui' -PassThru -WindowStyle Hidden
        $null = $process.Handle
        try {
            Assert ($process.WaitForExit(10000)) 'Compiled updater UI did not finish.'
            Assert ($process.ExitCode -eq 0) "Compiled updater UI failed with exit code $($process.ExitCode)."
        } finally { Stop-Fixture $oldExe }
    }
    Test 'API JSON parsing and invalid-response/network handling' {
        function Invoke-WebRequest { return $script:FakeApiResponse }
        try {
            $script:FakeApiResponse = [pscustomobject]@{StatusCode = 200; Content = (New-Release $newExe | ConvertTo-Json -Depth 6)}
            $parsed = Get-ReleaseMetadata (Get-ReleaseResponse) ''
            Assert ($parsed.Version -eq '1.2.2') 'API JSON was not parsed.'
            $script:FakeApiResponse.Content = '{invalid'
            Expect-Failure { Get-ReleaseResponse } 'invalid release JSON'
            $script:FakeApiResponse.StatusCode = 500
            Expect-Failure { Get-ReleaseResponse } 'invalid release response'
            function Invoke-WebRequest { throw [Net.WebException]::new('Test connection failure') }
            Expect-Failure { Get-ReleaseResponse } 'Could not reach GitHub'
        } finally { Remove-Item Function:\Invoke-WebRequest }
    }
    Test 'configured API selects the repository for requests, release links and allowed assets' {
        $originalApi = $script:ReleaseApi
        function Invoke-WebRequest {
            param($Uri)
            Assert ($Uri -ceq 'https://api.github.com/repos/example/magix-fork/releases/latest') 'Configured API was not requested.'
            return [pscustomobject]@{StatusCode = 200; Content = ($script:ConfiguredRelease | ConvertTo-Json -Depth 6)}
        }
        try {
            Set-ReleaseApi 'https://api.github.com/repos/example/magix-fork/releases/latest'
            $script:ConfiguredRelease = New-Release $newExe
            $script:ConfiguredRelease.assets[0].browser_download_url = 'https://github.com/example/magix-fork/releases/download/v1.2.2/Magix%20fixture.exe'
            $configured = Get-ReleaseMetadata (Get-ReleaseResponse) 'Magix fixture.exe'
            Assert (-not $configured.AssetError) 'Configured repository asset was rejected.'
            Assert ($configured.Url -ceq 'https://github.com/example/magix-fork/releases/tag/v1.2.2') 'Release link used the wrong repository.'
            Assert ([bool](Get-ReleaseMetadata (New-Release $newExe) '').AssetError) 'Asset from another repository was accepted.'
            foreach ($invalidApi in @('', 'http://api.github.com/repos/example/magix-fork/releases/latest',
                'https://evil.example/repos/example/magix-fork/releases/latest',
                'https://api.github.com/repos/example/magix-fork/releases/latest?other=1',
                'https://api.github.com/repos/example/magix-fork/releases/latest/extra')) {
                Expect-Failure { Set-ReleaseApi $invalidApi } 'GitHub HTTPS releases/latest'
            }
        } finally {
            Remove-Item Function:\Invoke-WebRequest
            Set-ReleaseApi $originalApi
        }
    }
    Test 'streamed download, progress, truncation, cancellation and redirect restrictions' {
        $script:DownloadBytes = [IO.File]::ReadAllBytes($newExe)
        $script:DownloadStatus = 200
        $script:DownloadLocation = ''
        function Open-ReleaseDownload {
            $response = [pscustomobject]@{
                StatusCode = $script:DownloadStatus; ContentLength = -1
                Headers = @{Location = $script:DownloadLocation}
            }
            $response | Add-Member ScriptMethod GetResponseStream { return [IO.MemoryStream]::new($script:DownloadBytes) }
            $response | Add-Member ScriptMethod Dispose { }
            return $response
        }
        $parent = [Diagnostics.Process]::GetCurrentProcess()
        try {
            $path = Join-Path $work 'streamed.exe'
            Save-ReleaseExecutable $release $path $work $parent
            Assert ((Get-FileHash -LiteralPath $path).Hash -eq (Get-FileHash -LiteralPath $newExe).Hash) 'Streamed download bytes differ.'
            Assert ([IO.File]::ReadAllText((Join-Path $work 'status.ini')) -match 'State=downloading') 'Download progress was not reported.'
            $script:DownloadBytes = [byte[]]@(77, 90)
            Expect-Failure { Save-ReleaseExecutable $release (Join-Path $work 'short.exe') $work $parent } 'incomplete'
            [IO.File]::WriteAllText((Join-Path $work 'cancel'), '')
            Expect-Failure { Save-ReleaseExecutable $release (Join-Path $work 'cancelled.exe') $work $parent } 'cancelled'
            [IO.File]::Delete((Join-Path $work 'cancel'))
            $script:DownloadStatus = 302
            foreach ($url in @('https://evil.example/asset.exe', 'http://github.com/asset.exe')) {
                $script:DownloadLocation = $url
                Expect-Failure { Save-ReleaseExecutable $release (Join-Path $work 'redirect.exe') $work $parent } 'unexpected address'
            }
        } finally { Remove-Item Function:\Open-ReleaseDownload; $parent.Dispose() }
    }
    Test 'invalid tags, draft, prerelease and missing metadata rejected' {
        foreach ($tag in @('1.2.2', 'v1.2.2-rc.1', 'v01.2.2', 'v1.2', 'v999999.0.0')) {
            $inputRelease = New-Release $newExe
            $inputRelease.tag_name = $tag
            Expect-Failure { Get-ReleaseMetadata $inputRelease '' } 'stable|65535'
        }
        $inputRelease = New-Release $newExe
        $inputRelease.prerelease = $true
        Expect-Failure { Get-ReleaseMetadata $inputRelease '' } 'stable'
        $inputRelease.prerelease = $false; $inputRelease.draft = $true
        Expect-Failure { Get-ReleaseMetadata $inputRelease '' } 'stable'
        Expect-Failure { Get-ReleaseMetadata ([pscustomobject]@{tag_name = 'v1.2.2'}) '' } 'incomplete'
    }
    Test 'missing or ambiguous assets disable installation but preserve release notes' {
        $inputRelease = New-Release $newExe
        $inputRelease.assets = @()
        Assert ([bool](Get-ReleaseMetadata $inputRelease '').AssetError) 'Missing asset accepted.'
        $inputRelease = New-Release $newExe
        $inputRelease.assets += $inputRelease.assets[0]
        Assert ([bool](Get-ReleaseMetadata $inputRelease 'other.exe').AssetError) 'Ambiguous assets accepted.'
    }
    Test 'missing digests and external, non-HTTPS or wrong-tag URLs disable installation' {
        $inputRelease = New-Release $newExe
        $inputRelease.assets[0].digest = $null
        Assert ([bool](Get-ReleaseMetadata $inputRelease '').AssetError) 'Missing digest accepted.'
        foreach ($url in @('http://github.com/mtoanp/elodie-magix/releases/download/v1.2.2/app.exe',
            'https://evil.example/app.exe', 'https://github.com/mtoanp/elodie-magix/releases/download/v0.1.0/app.exe')) {
            $inputRelease = New-Release $newExe
            $inputRelease.assets[0].browser_download_url = $url
            Assert ([bool](Get-ReleaseMetadata $inputRelease '').AssetError) 'Unsafe asset URL accepted.'
        }
    }
    Test 'valid signed update and target architecture accepted' {
        Assert-UpdateExecutable $newExe $release $oldExe '1.2.1'
    }
    Test 'truncated download and wrong SHA-256 rejected' {
        $bad = Join-Path $work 'truncated.exe'
        [IO.File]::WriteAllBytes($bad, [byte[]]@(77, 90))
        Expect-Failure { Assert-UpdateExecutable $bad $release $oldExe '1.2.1' } 'incomplete'
        $wrongHash = Get-ReleaseMetadata (New-Release $newExe) ''
        $wrongHash.Asset.digest = 'sha256:' + ('0' * 64)
        Expect-Failure { Assert-UpdateExecutable $newExe $wrongHash $oldExe '1.2.1' } 'checksum'
    }
    Test 'unsigned executable and a different publisher rejected' {
        Expect-Failure { Assert-PublisherSignature $AutoHotkey } 'expected.*publisher'
        Expect-Failure { Assert-PublisherSignature "$env:WINDIR\System32\WindowsPowerShell\v1.0\powershell.exe" } 'expected.*publisher'
    }
    Test 'tampering rejected by Authenticode even with an updated API checksum' {
        $bad = Join-Path $work 'tampered.exe'
        $bytes = [IO.File]::ReadAllBytes($newExe)
        $bytes[1024] = $bytes[1024] -bxor 1
        [IO.File]::WriteAllBytes($bad, $bytes)
        $tamperedRelease = Get-ReleaseMetadata (New-Release $bad) ''
        Expect-Failure { Assert-UpdateExecutable $bad $tamperedRelease $oldExe '1.2.1' } 'signature|publisher'
    }
    Test 'identical versions, downgrades and mismatched tags rejected' {
        Expect-Failure { Assert-UpdateExecutable $newExe $release $oldExe '1.2.2' } 'older or identical'
        Expect-Failure { Assert-UpdateExecutable $newExe $release $oldExe '2.0.0' } 'older or identical'
        $wrongVersion = Get-ReleaseMetadata (New-Release $newExe '1.2.3') ''
        Expect-Failure { Assert-UpdateExecutable $newExe $wrongVersion $oldExe '1.2.1' } 'does not match the release'
    }

    Test 'compiled completion flow saves settings once, stays running and cleans staging' {
        $process = Start-Fixture $oldExe '--test-completion-ui'
        try {
            Assert ($process.WaitForExit(10000)) 'Completion UI timed out.'
            Assert ($process.ExitCode -eq 0 -and [IO.File]::Exists((Join-Path $work 'completion-ui.txt'))) 'Completion flow stopped the instance or failed to clean staging.'
        } finally { Stop-Fixture $oldExe; $process.Dispose() }
    }
    Test 'live replacement keeps the current instance and settings, without backup or restart marker' {
        $scenario = New-Scenario 'live'
        try {
            Install-VerifiedUpdate $scenario.Target $newExe $release '1.2.1' $oldHash
            Assert (-not $scenario.Parent.HasExited) 'Replacement stopped the original instance.'
            Assert ((Get-FileHash -LiteralPath $scenario.Target).Hash -ceq (Get-FileHash -LiteralPath $newExe).Hash) 'New EXE was not installed.'
            Assert ([IO.File]::ReadAllText((Join-Path $scenario.Directory 'config.ini')) -match 'Preserve=all settings') 'Settings changed.'
            Assert (@(Get-ChildItem -LiteralPath $scenario.Directory -File | Where-Object Name -Match 'backup|restore|update\.ini|^\.magix-update-').Count -eq 0) 'Replacement left updater artifacts.'
        } finally { Stop-Scenario $scenario }
    }
    Test 'Restart button waits for the old PID and launches the updated EXE' {
        $scenario = New-Scenario 'restart' '--restart-after-update'
        try {
            Install-VerifiedUpdate $scenario.Target $newExe $release '1.2.1' $oldHash
            $signal = Join-Path $scenario.Directory 'restart.signal'
            $reported = Join-Path $scenario.Directory 'restarted.txt'
            [IO.File]::WriteAllText($signal, [string]$scenario.Parent.Id)
            Assert ($scenario.Parent.WaitForExit(10000) -and $scenario.Parent.ExitCode -eq 0) 'Restart did not close the old instance normally.'
            $deadline = (Get-Date).AddSeconds(10)
            while (-not [IO.File]::Exists($reported) -and (Get-Date) -lt $deadline) { Start-Sleep -Milliseconds 100 }
            Assert ([IO.File]::Exists($reported)) 'Restart did not launch the updated application.'
            $version, $newPid, $oldPid, $rightDirectory = [IO.File]::ReadAllText($reported).Split('|')
            Assert ($version -eq '1.2.2' -and [int]$newPid -ne $scenario.Parent.Id) 'Restart did not load the new version in a new process.'
            Assert ($oldPid -eq '0' -and $rightDirectory -eq '1') 'Restart did not wait for exit or launched from the wrong directory.'
            $restarted = [Diagnostics.Process]::GetProcessById([int]$newPid)
            try { Assert ($restarted.MainModule.FileName -ieq $scenario.Target) 'Restart launched a different executable.' }
            finally { $restarted.Dispose() }
            [IO.File]::Delete($reported)
            [IO.File]::Delete($signal)
            Assert ([IO.File]::ReadAllText((Join-Path $scenario.Directory 'config.ini')) -match 'Preserve=all settings') 'Settings changed.'
            Assert (@(Get-ChildItem -LiteralPath $scenario.Directory -File).Count -eq 2) 'Files remained after restart.'
        } finally { Stop-Scenario $scenario }
    }
    Test 'closing the old instance deletes its loaded-image file without a restart' {
        $scenario = New-Scenario 'exit-cleanup' '--cleanup-on-exit'
        $disposed = $false
        try {
            Install-VerifiedUpdate $scenario.Target $newExe $release '1.2.1' $oldHash
            $pattern = [IO.Path]::GetFileName($scenario.Target) + '~RF*.TMP'
            Assert (@(Get-ChildItem -LiteralPath $scenario.Directory -File -Filter $pattern).Count -gt 0) 'No loaded-image file was produced for the regression test.'
            [IO.File]::WriteAllText((Join-Path $scenario.Directory 'exit.signal'), '')
            Assert ($scenario.Parent.WaitForExit(10000)) 'Original instance did not exit normally.'
            $scenario.Parent.Dispose()
            $disposed = $true
            $deadline = (Get-Date).AddSeconds(10)
            while (@(Get-ChildItem -LiteralPath $scenario.Directory -File -Filter $pattern).Count -gt 0 -and (Get-Date) -lt $deadline) {
                Start-Sleep -Milliseconds 100
            }
            Assert (@(Get-ChildItem -LiteralPath $scenario.Directory -File -Filter $pattern).Count -eq 0) 'The old image was not deleted after exit.'
            Assert ((Get-FileHash -LiteralPath $scenario.Target).Hash -ceq (Get-FileHash -LiteralPath $newExe).Hash) 'Cleanup changed the new EXE.'
            [IO.File]::Delete((Join-Path $scenario.Directory 'exit.signal'))
            Assert (@(Get-ChildItem -LiteralPath $scenario.Directory -File).Count -eq 2) 'Exit cleanup left extra files.'
        } finally { if (-not $disposed) { Stop-Scenario $scenario } else { Stop-Fixture $scenario.Target } }
    }
    Test 'invalid downloads leave the original EXE and process untouched' {
        $scenario = New-Scenario 'bad-download'
        $bad = Join-Path $work 'bad-download.exe'
        [IO.File]::WriteAllText($bad, 'incomplete')
        try {
            Expect-Failure { Install-VerifiedUpdate $scenario.Target $bad $release '1.2.1' $oldHash } 'incomplete'
            Assert ((Get-FileHash -LiteralPath $scenario.Target).Hash -ceq $oldHash -and -not $scenario.Parent.HasExited) 'Invalid download altered the original.'
            Assert (@(Get-ChildItem -LiteralPath $scenario.Directory -File).Count -eq 2) 'Validation left artifacts.'
        } finally { Stop-Scenario $scenario }
    }
    Test 'sharing violations preserve the old file and clean the staged EXE' {
        $scenario = New-Scenario 'locked'
        $lock = [IO.File]::Open($scenario.Target, 'Open', 'Read', 'Read')
        try {
            Expect-Failure { Install-VerifiedUpdate $scenario.Target $newExe $release '1.2.1' $oldHash } '.'
            Assert ((Get-FileHash -LiteralPath $scenario.Target).Hash -ceq $oldHash -and -not $scenario.Parent.HasExited) 'Locked target was altered.'
            Assert (@(Get-ChildItem -LiteralPath $scenario.Directory -File).Count -eq 2) 'Failed replacement left artifacts.'
        } finally { $lock.Dispose(); Stop-Scenario $scenario }
    }
    Test 'target changed during download is preserved' {
        $scenario = New-Scenario 'changed'
        try {
            Expect-Failure { Install-VerifiedUpdate $scenario.Target $newExe $release '1.2.1' ('0' * 64) } 'changed during the update'
            Assert ((Get-FileHash -LiteralPath $scenario.Target).Hash -ceq $oldHash -and -not $scenario.Parent.HasExited) 'Changed target was replaced.'
        } finally { Stop-Scenario $scenario }
    }
    Test 'another worker is rejected by the machine-wide mutex' {
        $stage = Join-Path $work ('ElodieMagix-update-' + [guid]::NewGuid().ToString('N'))
        [IO.Directory]::CreateDirectory($stage) | Out-Null
        $workerPath = Join-Path $stage 'worker.ps1'
        [IO.File]::Copy((Join-Path $project 'lib\UpdateWorker.ps1'), $workerPath)
        $scenario = New-Scenario 'concurrent'
        $mutexName = 'Global\ElodieMagix.Update.' + (Get-BytesHash ([Text.Encoding]::UTF8.GetBytes($scenario.Target.ToLowerInvariant())))
        $mutex = [Threading.Mutex]::new($true, $mutexName)
        try {
            $arguments = '-NoProfile -NonInteractive -ExecutionPolicy Bypass -File "' + $workerPath + '" -Mode Check -Directory "' + $stage + '" -Target "' + $scenario.Target + '" -CurrentVersion 1.2.1 -ReleaseApi "' + $script:ReleaseApi + '" -OriginalPid ' + $scenario.Parent.Id
            $worker = Start-Process -FilePath "$env:WINDIR\System32\WindowsPowerShell\v1.0\powershell.exe" -ArgumentList $arguments -PassThru -WindowStyle Hidden
            Assert ($worker.WaitForExit(10000)) 'Concurrent worker did not exit.'
            Assert ([IO.File]::ReadAllText((Join-Path $stage 'error.txt')) -match 'Another update is already running') 'Concurrent worker was not rejected.'
        } finally { $mutex.ReleaseMutex(); $mutex.Dispose(); Stop-Scenario $scenario }
    }
    Test 'full application compiles, signs and starts using embedded version and release API metadata' {
        $sourceRoot = Join-Path $work 'full-build'
        [IO.Directory]::CreateDirectory($sourceRoot) | Out-Null
        foreach ($name in @('main.ahk', 'app.ini', 'mtoanp.cer', 'sign.ps1')) {
            Copy-Item -LiteralPath (Join-Path $project $name) -Destination (Join-Path $sourceRoot $name)
        }
        foreach ($name in @('lib', 'assets')) {
            Copy-Item -LiteralPath (Join-Path $project $name) -Destination (Join-Path $sourceRoot $name) -Recurse
        }
        $fullSource = Join-Path $sourceRoot 'main.ahk'
        $expectedApi = 'https://api.github.com/repos/example/compiled-magix/releases/latest'
        $appIniPath = Join-Path $sourceRoot 'app.ini'
        $appSettings = [regex]::Replace([IO.File]::ReadAllText($appIniPath), '(?m)^ReleaseApi\s*=\s*\S+', ('ReleaseApi = ' + $expectedApi))
        [IO.File]::WriteAllText($appIniPath, $appSettings, [Text.Encoding]::UTF8)
        $source = [IO.File]::ReadAllText($fullSource).Replace('AppVersion := GetAppVersion()',
            ('FileAppend(GetAppReleaseApi(), A_ScriptDir "\release-api.txt")' + [Environment]::NewLine + 'AppVersion := GetAppVersion()'))
        [IO.File]::WriteAllText($fullSource, $source, [Text.Encoding]::UTF8)
        $compile = Start-Process -FilePath $Compiler -ArgumentList @('/in', ('"' + $fullSource + '"'), '/base', ('"' + $AutoHotkey + '"'), '/silent') -PassThru -WindowStyle Hidden
        $null = $compile.Handle
        Assert ($compile.WaitForExit(30000)) 'Full application compilation timed out.'
        Assert ($compile.ExitCode -eq 0) 'Full application compilation failed.'
        $fullExe = (Get-ChildItem -LiteralPath (Join-Path $sourceRoot 'app') -Filter '*.exe' | Select-Object -First 1).FullName
        & (Join-Path $sourceRoot 'sign.ps1') -ExePath $fullExe | Out-Null
        Assert-PublisherSignature $fullExe
        $config = '[Interface]' + [Environment]::NewLine + 'ShowOnStart=0' + [Environment]::NewLine + '[Enabled]' + [Environment]::NewLine
        foreach ($action in @('NextDesktop', 'PreviousDesktop', 'NextMonitor', 'SwapMonitors', 'ToggleAllDesktops', 'ToggleSecondScreen')) { $config += "$action=0" + [Environment]::NewLine }
        [IO.File]::WriteAllText((Join-Path $sourceRoot 'app\config.ini'), $config)
        $process = Start-Fixture $fullExe
        try {
            Assert (-not $process.WaitForExit(1000)) 'Compiled application failed during startup.'
            $expectedVersion = [regex]::Match([IO.File]::ReadAllText($appIniPath), '(?m)^Version\s*=\s*(\S+)').Groups[1].Value
            Assert ([Diagnostics.FileVersionInfo]::GetVersionInfo($fullExe).ProductVersion -eq $expectedVersion) 'Version metadata was not reused.'
            Assert ([IO.File]::ReadAllText((Join-Path $sourceRoot 'app\release-api.txt')) -ceq $expectedApi) 'Configured release API was not embedded.'
        } finally { Stop-Fixture $fullExe; $process.Dispose() }
    }
    Test 'status files atomically publish progress and completion' {
        Write-UpdateStatus $work 'downloading' @{Percent = 42}
        Assert ([IO.File]::ReadAllText((Join-Path $work 'status.ini')) -match 'Percent=42') 'Progress was not reported.'
        Write-UpdateStatus $work 'complete'
        Assert ([IO.File]::ReadAllText((Join-Path $work 'status.ini')) -match 'State=complete') 'Completion was not reported.'
    }
    Test 'cleanup accepts only a dedicated staging directory' {
        Expect-Failure { Remove-UpdateDirectory $work } 'unexpected update directory'
        $cleanup = Join-Path $work ('ElodieMagix-update-' + [guid]::NewGuid().ToString('N'))
        [IO.Directory]::CreateDirectory($cleanup) | Out-Null
        [IO.File]::WriteAllText((Join-Path $cleanup 'download.exe'), 'test')
        Remove-UpdateDirectory $cleanup
        Assert (-not [IO.Directory]::Exists($cleanup)) 'Temporary files were not cleaned.'
    }
    Write-Output "$script:Passed PowerShell test groups passed; $($script:Failed.Count) failed."
    if ($script:Failed.Count -gt 0) { throw "$($script:Failed.Count) test groups failed: $($script:Failed -join '; ')" }
} finally {
    foreach ($process in @(Get-Process | Where-Object { try { $_.Path -like "$work\*" } catch { $false } })) {
        if (-not $process.HasExited) { $process.Kill(); $null = $process.WaitForExit(5000) }
    }
    $resolvedWork = [IO.Path]::GetFullPath($work)
    if (-not $KeepWork -and [IO.Path]::GetDirectoryName($resolvedWork) -ieq $PSScriptRoot -and
        [IO.Path]::GetFileName($resolvedWork) -match '^\.work-[a-f0-9]{32}$') {
        Remove-Item -LiteralPath $resolvedWork -Recurse -Force
    }
    if ($KeepWork) { Write-Output "Test artifacts: $resolvedWork" }
}
