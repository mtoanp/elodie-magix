#Requires -Version 5.1
[CmdletBinding()]
param(
    [string]$AutoHotkey = 'C:\Program Files\AutoHotkey\v2\AutoHotkey64.exe',
    [string]$Compiler = 'C:\Program Files\AutoHotkey\Compiler\Ahk2Exe.exe',
    [switch]$KeepWork
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$project = Split-Path -Parent $PSScriptRoot
. (Join-Path $project 'lib\UpdateWorker.ps1')
$script:Passed = 0
$script:Failed = [Collections.Generic.List[string]]::new()
$script:UnicodeNotes = [string][char]0x65E5 + [char]0x672C + [char]0x8A9E
$work = Join-Path $PSScriptRoot ('.work-' + [guid]::NewGuid().ToString('N'))
[IO.Directory]::CreateDirectory($work) | Out-Null

function Assert([bool]$Condition, [string]$Message) {
    if (-not $Condition) { throw $Message }
}
function Test([string]$Name, [scriptblock]$Body) {
    try {
        & $Body
        $script:Passed++
        Write-Output "PASS: $Name"
    } catch {
        $script:Failed.Add($Name)
        Write-Warning "FAIL: $Name - $($_.Exception.Message)"
    }
}
function Expect-Failure([scriptblock]$Body, [string]$Pattern) {
    $message = ''
    try { & $Body } catch { $message = $_.Exception.Message }
    Assert ($message -match $Pattern) "Expected failure matching '$Pattern', got '$message'"
}
function New-Release([string]$Executable, [string]$Version = '1.2.2') {
    $asset = [pscustomobject]@{
        name = "Elodie's Magix.exe"; size = (Get-Item -LiteralPath $Executable).Length
        digest = 'sha256:' + (Get-FileHash -LiteralPath $Executable -Algorithm SHA256).Hash.ToLowerInvariant()
        state = 'uploaded'
        browser_download_url = "https://github.com/mtoanp/elodie-magix/releases/download/v$Version/Elodie%27s%20Magix.exe"
    }
    return [pscustomobject]@{
        tag_name = "v$Version"; draft = $false; prerelease = $false
        body = "First line`nUnicode: $script:UnicodeNotes`n## Changes"; assets = @($asset)
    }
}
function Stop-Fixture([string]$Path) {
    foreach ($process in @(Get-Process | Where-Object { try { $_.Path -ieq $Path } catch { $false } })) {
        if (-not $process.HasExited) { $process.Kill(); $null = $process.WaitForExit(5000) }
        $process.Dispose()
    }
}
function New-Scenario([string]$Name, [string]$Behavior = 'success') {
    $directory = Join-Path $work $Name
    [IO.Directory]::CreateDirectory($directory) | Out-Null
    $target = Join-Path $directory "Renamed portable app's [test].exe"
    [IO.File]::Copy($oldExe, $target)
    [IO.File]::WriteAllText((Join-Path $directory 'behavior.txt'), $Behavior)
    [IO.File]::WriteAllText((Join-Path $directory 'config.ini'), "[Custom]`r`nPreserve=all settings`r`n")
    $parent = Start-UpdatedApplication $target
    Assert (-not $parent.WaitForExit(300)) 'Fixture did not start.'
    $parent.Kill()
    $null = $parent.WaitForExit(5000)
    return [pscustomobject]@{Directory = $directory; Target = $target; Parent = $parent}
}

try {
    $ahkTest = Start-Process -FilePath $AutoHotkey -ArgumentList @('/ErrorStdOut', ('"' + (Join-Path $PSScriptRoot 'AppUpdater.ahk') + '"')) -PassThru -WindowStyle Hidden -RedirectStandardOutput (Join-Path $work 'ahk.out') -RedirectStandardError (Join-Path $work 'ahk.err')
    $null = $ahkTest.Handle
    Assert ($ahkTest.WaitForExit(10000)) 'AutoHotkey version tests timed out.'
    Get-Content -LiteralPath (Join-Path $work 'ahk.out')
    Assert ($ahkTest.ExitCode -eq 0) ('AutoHotkey version tests failed: ' + [IO.File]::ReadAllText((Join-Path $work 'ahk.err')))
    $certificate = Get-ChildItem 'Cert:\CurrentUser\My' -CodeSigningCert |
        Where-Object { (Get-BytesHash $_.RawData) -ceq $script:PublisherCertificateHash -and $_.HasPrivateKey } |
        Select-Object -First 1
    Assert ($null -ne $certificate) 'The pinned signing key is needed to generate isolated signed test fixtures.'
    [IO.Directory]::CreateDirectory((Join-Path $work 'lib')) | Out-Null
    [IO.File]::Copy((Join-Path $project 'lib\UpdateWorker.ps1'), (Join-Path $work 'lib\UpdateWorker.ps1'))

    foreach ($version in @('1.2.1', '1.2.2')) {
        $source = Join-Path $work "fixture-$version.ahk"
        $exe = Join-Path $work "fixture-$version.exe"
        $code = @'
#Requires AutoHotkey v2.0
#SingleInstance Off
;@Ahk2Exe-SetVersion __VERSION__
;@Ahk2Exe-SetName Elodie's Magix
;@Ahk2Exe-SetOrigFilename Elodie's Magix.exe
#Include __PROJECT__\lib\BuildMetadata.ahk
#Include __PROJECT__\lib\GuiTheme.ahk
#Include __PROJECT__\lib\AppUpdater.ahk
Persistent(true)
for arg in A_Args {
    if arg = "--test-updater-ui" {
        app := FixtureApp()
        updater := AppUpdater(app)
        updater.Check()
        SetTimer(updater.PollCallback, 0)
        if !FileExist(updater.Directory "\worker.ps1") || !ProcessExist(updater.WorkerPid)
            ExitApp(2)
        directory := updater.Directory
        updater.Close()
        if updater.Busy || DirExist(directory)
            ExitApp(3)
        app.Window.Destroy()
        ExitApp(0)
    }
    if InStr(arg, "--magix-update-ready=") {
        behavior := FileRead(A_ScriptDir "\behavior.txt")
        if behavior = "crash"
            ExitApp(1)
        if behavior != "hang"
            AppUpdater.AcknowledgeStartup()
    }
    if InStr(arg, "--exit-after=")
        SetTimer((*) => ExitApp(), -Integer(SubStr(arg, 14)))
}
class FixtureApp {
    __New() {
        this.Window := Gui()
        this.CheckUpdatesButton := this.Window.AddButton(, "Check for updates")
    }
    SetStatus(*) {
    }
}
'@
        $code = $code.Replace('__VERSION__', $version).Replace('__PROJECT__', $project)
        [IO.File]::WriteAllText($source, $code, [Text.Encoding]::UTF8)
        $compile = Start-Process -FilePath $Compiler -ArgumentList @('/in', "`"$source`"", '/out', "`"$exe`"", '/base', "`"$AutoHotkey`"", '/silent') -PassThru -WindowStyle Hidden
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
    $release = Get-ReleaseMetadata (New-Release $newExe) "Elodie's Magix.exe"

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
    Test 'real replacement, readiness event, original path restart and settings preservation' {
        $scenario = New-Scenario 'success'
        try {
            Install-VerifiedUpdate $scenario.Directory $scenario.Target $newExe $release '1.2.1' $oldHash $scenario.Parent
            Assert ((Get-FileHash -LiteralPath $scenario.Target).Hash -eq (Get-FileHash -LiteralPath $newExe).Hash) 'EXE not updated.'
            Assert ([IO.File]::ReadAllText((Join-Path $scenario.Directory 'config.ini')) -match 'Preserve=all settings') 'Settings changed.'
            Assert (@(Get-ChildItem -LiteralPath $scenario.Directory -Filter '.magix-*.exe').Count -eq 0) 'Successful update left staging/backup files.'
        } finally { Stop-Fixture $scenario.Target; $scenario.Parent.Dispose() }
    }
    Test 'startup crash restores original bytes and restarts the backup' {
        $scenario = New-Scenario 'crash' 'crash'
        try {
            Expect-Failure { Install-VerifiedUpdate $scenario.Directory $scenario.Target $newExe $release '1.2.1' $oldHash $scenario.Parent } 'restored and restarted'
            Assert ((Get-FileHash -LiteralPath $scenario.Target).Hash -eq $oldHash) 'Backup was not restored.'
            Assert (@(Get-Process | Where-Object { try { $_.Path -ieq $scenario.Target } catch { $false } }).Count -eq 1) 'Restored application is not running.'
        } finally { Stop-Fixture $scenario.Target; $scenario.Parent.Dispose() }
    }
    Test 'startup without readiness acknowledgment times out and rolls back' {
        $scenario = New-Scenario 'hang' 'hang'
        try {
            Expect-Failure { Install-VerifiedUpdate $scenario.Directory $scenario.Target $newExe $release '1.2.1' $oldHash $scenario.Parent } 'restored and restarted.*acknowledge'
            Assert ((Get-FileHash -LiteralPath $scenario.Target).Hash -eq $oldHash) 'Timed-out startup was not rolled back.'
        } finally { Stop-Fixture $scenario.Target; $scenario.Parent.Dispose() }
    }
    Test 'replacement sharing violation preserves original and restarts it' {
        $scenario = New-Scenario 'locked'
        $locked = [IO.File]::Open($scenario.Target, 'Open', 'Read', 'Read')
        try {
            Expect-Failure { Install-VerifiedUpdate $scenario.Directory $scenario.Target $newExe $release '1.2.1' $oldHash $scenario.Parent } 'restored and restarted'
            Assert ((Get-FileHash -LiteralPath $scenario.Target).Hash -eq $oldHash) 'Locked target was modified.'
        } finally { $locked.Dispose(); Stop-Fixture $scenario.Target; $scenario.Parent.Dispose() }
    }
    Test 'target changed during download is preserved' {
        $scenario = New-Scenario 'changed'
        try {
            Expect-Failure { Install-VerifiedUpdate $scenario.Directory $scenario.Target $newExe $release '1.2.1' ('0' * 64) $scenario.Parent } 'changed during the update'
            Assert ((Get-FileHash -LiteralPath $scenario.Target).Hash -eq $oldHash) 'Changed target was replaced.'
        } finally { Stop-Fixture $scenario.Target; $scenario.Parent.Dispose() }
    }
    Test 'another worker is rejected by the machine-wide mutex' {
        $stage = Join-Path $work ('ElodieMagix-update-' + [guid]::NewGuid().ToString('N'))
        [IO.Directory]::CreateDirectory($stage) | Out-Null
        $workerPath = Join-Path $stage 'worker.ps1'
        [IO.File]::Copy((Join-Path $project 'lib\UpdateWorker.ps1'), $workerPath)
        $target = Join-Path $work 'concurrent.exe'
        [IO.File]::Copy($oldExe, $target)
        $parent = Start-UpdatedApplication $target
        $null = $parent.Handle
        $mutexName = 'Global\ElodieMagix.Update.' + (Get-BytesHash ([Text.Encoding]::UTF8.GetBytes($target.ToLowerInvariant())))
        $mutex = [Threading.Mutex]::new($true, $mutexName)
        try {
            $arguments = '-NoProfile -NonInteractive -ExecutionPolicy Bypass -File "' + $workerPath + '" -Mode Check -Directory "' + $stage + '" -Target "' + $target + '" -CurrentVersion 1.2.1 -OriginalPid ' + $parent.Id
            $worker = Start-Process -FilePath "$env:WINDIR\System32\WindowsPowerShell\v1.0\powershell.exe" -ArgumentList $arguments -PassThru -WindowStyle Hidden
            Assert ($worker.WaitForExit(10000)) 'Concurrent worker did not exit.'
            Assert ([IO.File]::ReadAllText((Join-Path $stage 'error.txt')) -match 'Another update is already running') 'Concurrent worker was not rejected.'
        } finally { $mutex.ReleaseMutex(); $mutex.Dispose(); Stop-Fixture $target; $parent.Dispose() }
    }
    Test 'full application compiles with embedded worker and acknowledges initialized startup' {
        $sourceRoot = Join-Path $work 'full-build'
        [IO.Directory]::CreateDirectory($sourceRoot) | Out-Null
        foreach ($name in @('main.ahk', 'metadata.ini', 'mtoanp.cer', 'sign.ps1')) {
            Copy-Item -LiteralPath (Join-Path $project $name) -Destination (Join-Path $sourceRoot $name)
        }
        foreach ($name in @('lib', 'assets')) {
            Copy-Item -LiteralPath (Join-Path $project $name) -Destination (Join-Path $sourceRoot $name) -Recurse
        }
        $fullSource = Join-Path $sourceRoot 'main.ahk'
        $fullExe = Join-Path $sourceRoot "app\Elodie's Magix.exe"
        $compile = Start-Process -FilePath $Compiler -ArgumentList @('/in', "`"$fullSource`"", '/base', "`"$AutoHotkey`"", '/silent') -PassThru -WindowStyle Hidden
        $null = $compile.Handle
        Assert ($compile.WaitForExit(30000)) 'Full application compilation timed out.'
        Assert ($compile.ExitCode -eq 0 -and [IO.File]::Exists($fullExe)) 'Full application compilation failed.'
        & (Join-Path $sourceRoot 'sign.ps1') -ExePath $fullExe | Out-Null
        Assert-PublisherSignature $fullExe
        $config = "[Interface]`r`nShowOnStart=0`r`n[Enabled]`r`n"
        foreach ($action in @('NextDesktop', 'PreviousDesktop', 'NextMonitor', 'SwapMonitors', 'ToggleAllDesktops', 'ToggleSecondScreen')) { $config += "$action=0`r`n" }
        [IO.File]::WriteAllText((Join-Path $sourceRoot 'app\config.ini'), $config)
        $token = [guid]::NewGuid().ToString('N')
        $ready = [Threading.EventWaitHandle]::new($false, 'AutoReset', "Local\ElodieMagix.Ready.$token")
        try {
            $process = Start-UpdatedApplication $fullExe $token
            Wait-ApplicationReady $process $ready
            $expectedVersion = [regex]::Match([IO.File]::ReadAllText((Join-Path $project 'metadata.ini')), '(?m)^Version\s*=\s*(\S+)').Groups[1].Value
            Assert ([Diagnostics.FileVersionInfo]::GetVersionInfo($fullExe).ProductVersion -eq $expectedVersion) 'Production metadata version was not reused.'
        } finally { Stop-Fixture $fullExe; $ready.Dispose() }
    }
    Test 'status files atomically preserve Unicode and progress' {
        Write-UpdateStatus $work 'downloading' @{Percent = 42}
        $status = [IO.File]::ReadAllText((Join-Path $work 'status.ini'))
        Assert ($status -match 'State=downloading' -and $status -match 'Percent=42') 'Progress status missing.'
        Write-UpdateStatus $work 'ready'
        Assert ([IO.File]::ReadAllText((Join-Path $work 'status.ini')) -match 'State=ready') 'Atomic status replacement failed.'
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
    # Resolve and verify the absolute test directory before recursive removal.
    $resolvedWork = [IO.Path]::GetFullPath($work)
    if (-not $KeepWork -and [IO.Path]::GetDirectoryName($resolvedWork) -ieq $PSScriptRoot -and
        [IO.Path]::GetFileName($resolvedWork) -match '^\.work-[a-f0-9]{32}$') {
        Remove-Item -LiteralPath $resolvedWork -Recurse -Force
    }
    if ($KeepWork) { Write-Output "Test artifacts: $resolvedWork" }
}
