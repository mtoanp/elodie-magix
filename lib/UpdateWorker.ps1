#Requires -Version 5.1
[CmdletBinding()]
param(
    [ValidateSet('Check', 'Update')][string]$Mode = 'Check',
    [string]$Directory,
    [string]$Target,
    [string]$CurrentVersion,
    [int]$OriginalPid
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

# SHA-256 of the DER-encoded, repository-owned mtoanp.cer. Never trust a
# certificate supplied by the release, a subject name, or the local trust store.
$script:PublisherCertificateHash = '71B798F6DCACC13A2F479613FA05F6A63F47BFF288B99B757AF85DC9397CA86A'
$script:Repository = 'https://github.com/mtoanp/elodie-magix'
$script:ReleaseApi = 'https://api.github.com/repos/mtoanp/elodie-magix/releases/latest'

function Get-BytesHash([byte[]]$Bytes) {
    $algorithm = [Security.Cryptography.SHA256]::Create()
    try { return ([BitConverter]::ToString($algorithm.ComputeHash($Bytes))).Replace('-', '') }
    finally { $algorithm.Dispose() }
}

function ConvertTo-AppVersion([string]$Value) {
    if ($Value -cnotmatch '^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)(?:\.0)?$') {
        throw "Invalid application version: $Value"
    }
    $parts = $Value.Split('.')
    # PE version resources and VerCompare both have finite numeric ranges.
    foreach ($part in $parts) { if ([long]$part -gt 65535) { throw 'Version component exceeds 65535.' } }
    return [version]::new([int]$parts[0], [int]$parts[1], [int]$parts[2])
}

function Write-UpdateStatus([string]$Directory, [string]$State, [hashtable]$Values = @{}) {
    $lines = @('[Update]', "State=$State")
    foreach ($key in $Values.Keys) {
        $value = [string]$Values[$key]
        if ($value -match '[\r\n]') { throw 'Invalid update status value.' }
        $lines += "$key=$value"
    }
    $path = Join-Path $Directory 'status.ini'
    $temporary = Join-Path $Directory 'status.tmp'
    [IO.File]::WriteAllLines($temporary, $lines, [Text.Encoding]::Unicode)
    if ([IO.File]::Exists($path)) { [IO.File]::Replace($temporary, $path, [NullString]::Value, $true) }
    else { [IO.File]::Move($temporary, $path) }
}

function Get-ReleaseResponse {
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    try {
        $response = Invoke-WebRequest -UseBasicParsing -Uri $script:ReleaseApi -TimeoutSec 30 -Headers @{
            'User-Agent' = 'Elodie-Magix-Updater'
            'Accept' = 'application/vnd.github+json'
            'X-GitHub-Api-Version' = '2022-11-28'
        }
    } catch {
        $response = $_.Exception.Response
        if ($null -ne $response) {
            $code = [int]$response.StatusCode
            if ($code -eq 403 -or $code -eq 429) {
                throw 'GitHub refused the request or its API rate limit was reached. Please try again later.'
            }
            if ($code -eq 404) { throw 'No published stable release is available on GitHub yet (HTTP 404).' }
            throw "GitHub could not check for updates (HTTP $code). Please try again later."
        }
        throw "Could not reach GitHub. Check your connection and try again. $($_.Exception.Message)"
    }
    if ($response.StatusCode -ne 200 -or $response.Content.Length -gt 2MB) {
        throw 'GitHub returned an invalid release response.'
    }
    try { return ConvertFrom-Json -InputObject $response.Content }
    catch { throw 'GitHub returned invalid release JSON.' }
}

function Get-ReleaseMetadata($Release, [string]$OriginalFilename) {
    foreach ($field in @('tag_name', 'draft', 'prerelease', 'body', 'assets')) {
        if ($null -eq $Release -or $null -eq $Release.PSObject.Properties[$field]) {
            throw 'GitHub returned an incomplete release response.'
        }
    }
    if ($Release.draft -isnot [bool] -or $Release.prerelease -isnot [bool] -or
        $Release.draft -or $Release.prerelease -or
        $Release.tag_name -cnotmatch '^v(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$') {
        throw 'The latest release is not a stable vMAJOR.MINOR.PATCH release.'
    }
    $version = (ConvertTo-AppVersion $Release.tag_name.Substring(1)).ToString()
    if ($null -ne $Release.body -and $Release.body -isnot [string]) { throw 'Invalid release notes.' }
    $executables = @($Release.assets | Where-Object {
        $null -ne $_ -and $null -ne $_.PSObject.Properties['name'] -and
        $_.name -is [string] -and $_.name -match '\.exe$'
    })
    $matching = @($executables | Where-Object { $_.name -ieq $OriginalFilename })
    $asset = $null
    if ($matching.Count -eq 1) { $asset = $matching[0] }
    elseif ($matching.Count -eq 0 -and $executables.Count -eq 1) { $asset = $executables[0] }
    $result = [pscustomobject]@{
        Version = $version; Tag = $Release.tag_name
        Notes = [string]$Release.body
        Url = "$script:Repository/releases/tag/$($Release.tag_name)"
        Asset = $asset; AssetError = ''
    }
    # Still show release notes and View release if an asset cannot be installed.
    try {
        if ($null -eq $asset) { throw 'The release has no unambiguous portable EXE for this application.' }
        foreach ($field in @('name', 'state', 'size', 'digest', 'browser_download_url')) {
            if ($null -eq $asset.PSObject.Properties[$field]) { throw "The release asset is missing $field." }
        }
        if ($asset.state -ne 'uploaded' -or $asset.size -isnot [ValueType] -or
            $asset.size -lt 1 -or $asset.size -gt 512MB -or [long]$asset.size -ne $asset.size) {
            throw 'The release executable has an invalid size or upload state.'
        }
        if ($asset.digest -cnotmatch '^sha256:[a-fA-F0-9]{64}$') {
            throw 'The release executable has no SHA-256 digest. Upload a fresh asset to GitHub Releases.'
        }
        $uri = [uri]$asset.browser_download_url
        $expectedPath = "/mtoanp/elodie-magix/releases/download/$($Release.tag_name)/$($asset.name)"
        if ($uri.Scheme -ne 'https' -or $uri.Host -ne 'github.com' -or -not $uri.IsDefaultPort -or
            $uri.UserInfo -or $uri.Query -or $uri.Fragment -or
            [uri]::UnescapeDataString($uri.AbsolutePath) -ine $expectedPath -or
            $asset.name -match '[\\/\r\n]') { throw 'The release executable URL is not a GitHub release asset.' }
    } catch { $result.AssetError = $_.Exception.Message }
    return $result
}

function Get-PeMachine([string]$Path) {
    $stream = [IO.File]::OpenRead($Path)
    $reader = [IO.BinaryReader]::new($stream)
    try {
        if ($reader.ReadUInt16() -ne 0x5A4D -or $stream.Length -lt 64) { throw 'The download is not a Windows EXE.' }
        $stream.Position = 0x3C
        $offset = $reader.ReadInt32()
        if ($offset -lt 64 -or $offset -gt $stream.Length - 6) { throw 'Invalid EXE header.' }
        $stream.Position = $offset
        if ($reader.ReadUInt32() -ne 0x4550) { throw 'Invalid PE signature.' }
        return $reader.ReadUInt16()
    } finally { $reader.Dispose() }
}

function Assert-PublisherSignature([string]$Path) {
    $signature = Get-AuthenticodeSignature -LiteralPath $Path
    if ($null -eq $signature.SignerCertificate -or
        (Get-BytesHash $signature.SignerCertificate.RawData) -cne $script:PublisherCertificateHash) {
        throw 'The executable is not signed with the expected Elodie Magix publisher certificate.'
    }
    # Get-AuthenticodeSignature invokes Windows Authenticode verification, which
    # checks the embedded signature against the file. The pinned self-signed
    # certificate may fail ONLY with CERT_E_UNTRUSTEDROOT on another PC.
    # Do not accept the broader NotTrusted/UnknownError status alone.
    $untrustedRoot = [ComponentModel.Win32Exception]::new(-2146762487).Message
    if ($signature.Status -ne 'Valid' -and $signature.StatusMessage -ne $untrustedRoot) {
        throw "Executable signature verification failed: $($signature.StatusMessage)"
    }
    $certificate = $signature.SignerCertificate
    if ($certificate.NotBefore -gt (Get-Date) -or $certificate.NotAfter -le (Get-Date)) {
        throw 'The publisher certificate is expired or not yet valid.'
    }
    $chain = [Security.Cryptography.X509Certificates.X509Chain]::new()
    try {
        $chain.ChainPolicy.RevocationMode = 'NoCheck' # Pinned self-signed certificate has no revocation service.
        $null = $chain.ChainPolicy.ApplicationPolicy.Add([Security.Cryptography.Oid]::new('1.3.6.1.5.5.7.3.3'))
        $null = $chain.Build($certificate)
        foreach ($status in $chain.ChainStatus) {
            if ($status.Status -ne 'NoError' -and $status.Status -ne 'UntrustedRoot') {
                throw "Publisher certificate validation failed: $($status.Status)"
            }
        }
    } finally { $chain.Dispose() }
}

function Assert-UpdateExecutable([string]$Path, $Release, [string]$Target, [string]$CurrentVersion) {
    if ((Get-Item -LiteralPath $Path).Length -ne [long]$Release.Asset.size) { throw 'The executable download is incomplete.' }
    if ((Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash -ine $Release.Asset.digest.Substring(7)) {
        throw 'The executable SHA-256 checksum does not match GitHub. Nothing was installed.'
    }
    Assert-PublisherSignature $Path
    if ((Get-PeMachine $Path) -ne (Get-PeMachine $Target)) { throw 'The executable architecture does not match this application.' }
    $downloadInfo = [Diagnostics.FileVersionInfo]::GetVersionInfo($Path)
    $targetInfo = [Diagnostics.FileVersionInfo]::GetVersionInfo($Target)
    if ($downloadInfo.ProductName -cne $targetInfo.ProductName) { throw 'The executable belongs to a different application.' }
    $downloadVersion = ConvertTo-AppVersion $downloadInfo.ProductVersion
    if ($downloadVersion -ne (ConvertTo-AppVersion $Release.Version)) { throw 'The executable version does not match the release tag.' }
    if ($downloadVersion -le (ConvertTo-AppVersion $CurrentVersion) -or
        $downloadVersion -le (ConvertTo-AppVersion $targetInfo.ProductVersion)) {
        throw 'An older or identical version cannot be installed.'
    }
}

function Assert-UpdateActive([string]$Directory, $Parent) {
    if ([IO.File]::Exists((Join-Path $Directory 'cancel')) -or $Parent.HasExited) { throw 'Update cancelled.' }
}

function Open-ReleaseDownload([uri]$Uri) {
    $request = [Net.HttpWebRequest]::Create($Uri)
    $request.UserAgent = 'Elodie-Magix-Updater'
    $request.AllowAutoRedirect = $false
    $request.Timeout = 30000
    $request.ReadWriteTimeout = 30000
    return $request.GetResponse()
}

function Save-ReleaseExecutable($Release, [string]$Path, [string]$Directory, $Parent) {
    $url = $Release.Asset.browser_download_url
    $response = $null
    for ($redirect = 0; $redirect -le 5; $redirect++) {
        $uri = [uri]$url
        if ($uri.Scheme -ne 'https' -or -not $uri.IsDefaultPort -or $uri.UserInfo -or
            $uri.Host -notin @('github.com', 'release-assets.githubusercontent.com',
                'objects.githubusercontent.com', 'github-releases.githubusercontent.com')) {
            throw 'GitHub redirected the download to an unexpected address.'
        }
        Assert-UpdateActive $Directory $Parent
        $response = Open-ReleaseDownload $uri
        if ([int]$response.StatusCode -in @(301, 302, 303, 307, 308)) {
            $url = [uri]::new($uri, $response.Headers['Location']).AbsoluteUri
            $response.Dispose()
            $response = $null
            continue
        }
        break
    }
    if ($null -eq $response) { throw 'Too many download redirects.' }
    try {
        if ([int]$response.StatusCode -ne 200 -or
            ($response.ContentLength -ge 0 -and $response.ContentLength -ne $Release.Asset.size)) {
            throw 'The download response has an unexpected length or HTTP status.'
        }
        $inputStream = $response.GetResponseStream()
        $outputStream = [IO.File]::Open($Path, 'CreateNew', 'Write', 'None')
        try {
            $buffer = New-Object byte[] 65536
            $received = 0L
            $timer = [Diagnostics.Stopwatch]::StartNew()
            $lastProgress = -1000L
            while (($count = $inputStream.Read($buffer, 0, $buffer.Length)) -gt 0) {
                Assert-UpdateActive $Directory $Parent
                $received += $count
                if ($received -gt $Release.Asset.size -or $timer.Elapsed.TotalMinutes -gt 15) {
                    throw 'The download exceeded its expected size or time limit.'
                }
                $outputStream.Write($buffer, 0, $count)
                if ($timer.ElapsedMilliseconds - $lastProgress -ge 250) {
                    Write-UpdateStatus $Directory 'downloading' @{Percent = [int](100 * $received / $Release.Asset.size)}
                    $lastProgress = $timer.ElapsedMilliseconds
                }
            }
            $outputStream.Flush($true)
            if ($received -ne $Release.Asset.size) { throw 'The executable download is incomplete.' }
        } finally { $outputStream.Dispose(); $inputStream.Dispose() }
    } finally { $response.Dispose() }
}

function Invoke-UpdateFileOperation([scriptblock]$Operation) {
    # Antivirus/indexing can briefly hold a freshly downloaded or replaced EXE.
    for ($attempt = 0; ; $attempt++) {
        try { return & $Operation }
        catch {
            $cause = $_.Exception.GetBaseException()
            $retryable = $cause -is [IO.IOException] -or $cause -is [UnauthorizedAccessException] -or
                ($cause -is [ComponentModel.Win32Exception] -and $cause.NativeErrorCode -in @(5, 32, 33, 1224))
            if (-not $retryable -or $attempt -ge 19) { throw }
            Start-Sleep -Milliseconds 500
        }
    }
}

function Start-UpdatedApplication([string]$Path, [string]$ReadyToken = '') {
    $startInfo = [Diagnostics.ProcessStartInfo]::new()
    $startInfo.FileName = $Path
    $startInfo.WorkingDirectory = [IO.Path]::GetDirectoryName($Path)
    $startInfo.UseShellExecute = $false
    $startInfo.CreateNoWindow = $true
    if ($ReadyToken) { $startInfo.Arguments = "--magix-update-ready=$ReadyToken" }
    $process = Invoke-UpdateFileOperation { [Diagnostics.Process]::Start($startInfo) }
    $null = $process.Handle
    return $process
}

function Wait-ApplicationReady($Process, $ReadyEvent, [int]$TimeoutSeconds = 30) {
    $timer = [Diagnostics.Stopwatch]::StartNew()
    while ($timer.Elapsed.TotalSeconds -lt $TimeoutSeconds) {
        if ($Process.HasExited) { throw 'The updated application exited during startup.' }
        if ($ReadyEvent.WaitOne(200)) {
            if ($Process.WaitForExit(2000)) { throw 'The updated application exited after startup.' }
            return
        }
    }
    throw 'The updated application did not acknowledge a successful startup.'
}

function Install-VerifiedUpdate([string]$Directory, [string]$Target, [string]$Download,
    $Release, [string]$CurrentVersion, [string]$OriginalHash, $Parent) {
    # Wait on the original Process object, not a possibly reused PID.
    if (-not $Parent.WaitForExit(30000)) { throw 'The application did not close. Nothing was installed.' }
    $id = [guid]::NewGuid().ToString('N')
    $staged = Join-Path ([IO.Path]::GetDirectoryName($Target)) ".magix-new-$id.exe"
    $backup = Join-Path ([IO.Path]::GetDirectoryName($Target)) ".magix-backup-$id.exe"
    $installed = $false
    $newProcess = $null
    $readyEvent = $null
    try {
        if ((Get-FileHash -LiteralPath $Target -Algorithm SHA256).Hash -cne $OriginalHash) {
            throw 'The installed executable changed during the update. Nothing was installed.'
        }
        Assert-UpdateExecutable $Download $Release $Target $CurrentVersion
        [IO.File]::Copy($Download, $staged, $false)
        Assert-UpdateExecutable $staged $Release $Target $CurrentVersion
        $readyEvent = [Threading.EventWaitHandle]::new($false, 'AutoReset', "Local\ElodieMagix.Ready.$id")
        # Same-volume atomic replacement preserves the old EXE as a backup.
        # Do not require permission to merge optional ACL/metadata attributes.
        Invoke-UpdateFileOperation { [IO.File]::Replace($staged, $Target, $backup, $true) }
        $installed = $true
        $newProcess = Start-UpdatedApplication $Target $id
        Wait-ApplicationReady $newProcess $readyEvent
    } catch {
        $failure = $_.Exception.Message
        if ($null -ne $newProcess -and -not $newProcess.HasExited) {
            $newProcess.Kill()
            if (-not $newProcess.WaitForExit(10000)) { throw "Cannot stop the failed update. Backup retained at $backup. $failure" }
        }
        if ($installed) {
            try { Invoke-UpdateFileOperation { [IO.File]::Replace($backup, $Target, [NullString]::Value, $true) } }
            catch { throw "Automatic restore failed. Your original executable is at $backup. $failure $($_.Exception.Message)" }
        }
        # Also restart the unchanged original if a permission/replacement check failed.
        try {
            $restored = Start-UpdatedApplication $Target
            if ($restored.WaitForExit(2000)) { throw 'The original application also exited during startup.' }
        } catch { throw "The original executable was preserved, but restart failed: $($_.Exception.Message) Initial error: $failure" }
        throw "The original application was restored and restarted. $failure"
    } finally {
        if ($null -ne $readyEvent) { $readyEvent.Dispose() }
        try { if ([IO.File]::Exists($staged)) { [IO.File]::Delete($staged) } }
        catch { Write-Warning "Could not remove staging file: $staged" }
    }
    # A cleanup failure must never roll back an already healthy application.
    try { [IO.File]::Delete($backup) } catch { Write-Warning "Could not remove backup: $backup" }
}

function Remove-UpdateDirectory([string]$Directory) {
    $resolved = [IO.Path]::GetFullPath($Directory).TrimEnd('\')
    if ([IO.Path]::GetFileName($resolved) -cnotmatch '^ElodieMagix-update-[a-f0-9]{32}$' -or
        ((Get-Item -LiteralPath $resolved).Attributes -band [IO.FileAttributes]::ReparsePoint)) {
        throw 'Refusing to clean an unexpected update directory.'
    }
    # The absolute, dedicated staging directory is checked before recursive deletion.
    Remove-Item -LiteralPath $resolved -Recurse -Force
}

function Invoke-UpdateWorker {
    $mutex = $null
    $ownsMutex = $false
    $parent = $null
    $success = $false
    try {
        $Directory = [IO.Path]::GetFullPath($Directory)
        $Target = [IO.Path]::GetFullPath($Target)
        if ($Directory -ine $PSScriptRoot -or [IO.Path]::GetFileName($Directory) -cnotmatch '^ElodieMagix-update-[a-f0-9]{32}$' -or
            [IO.Path]::GetExtension($Target) -ine '.exe') { throw 'Invalid update paths.' }
        $parent = [Diagnostics.Process]::GetProcessById($OriginalPid)
        if ($parent.MainModule.FileName -ine $Target) { throw 'The original process is not the application being updated.' }
        $null = $parent.Handle # Keep a process handle alive across PID reuse.
        $targetInfo = [Diagnostics.FileVersionInfo]::GetVersionInfo($Target)
        if ((ConvertTo-AppVersion $targetInfo.ProductVersion) -ne (ConvertTo-AppVersion $CurrentVersion)) {
            throw 'The application version does not match its executable.'
        }
        $mutexName = 'Global\ElodieMagix.Update.' + (Get-BytesHash ([Text.Encoding]::UTF8.GetBytes($Target.ToLowerInvariant())))
        $mutex = [Threading.Mutex]::new($false, $mutexName)
        try { $ownsMutex = $mutex.WaitOne(0) } catch [Threading.AbandonedMutexException] { $ownsMutex = $true }
        if (-not $ownsMutex) { throw 'Another update is already running for this application.' }
        if ($Mode -eq 'Check') {
            Write-UpdateStatus $Directory 'checking'
            $release = Get-ReleaseMetadata (Get-ReleaseResponse) $targetInfo.OriginalFilename
            [IO.File]::WriteAllText((Join-Path $Directory 'notes.txt'), $release.Notes, [Text.Encoding]::UTF8)
            [IO.File]::WriteAllText((Join-Path $Directory 'asset-error.txt'), $release.AssetError, [Text.Encoding]::UTF8)
            $release | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath (Join-Path $Directory 'release.json') -Encoding UTF8
            Write-UpdateStatus $Directory 'checked' @{Version = $release.Version; Url = $release.Url; Installable = [int](-not $release.AssetError)}
            return
        }
        $release = Get-Content -LiteralPath (Join-Path $Directory 'release.json') -Raw -Encoding UTF8 | ConvertFrom-Json
        # Revalidate cached metadata rather than trusting a mutable staging file.
        $release = Get-ReleaseMetadata ([pscustomobject]@{
            tag_name = $release.Tag; draft = $false; prerelease = $false
            body = $release.Notes; assets = @($release.Asset)
        }) $targetInfo.OriginalFilename
        if ($release.AssetError) { throw $release.AssetError }
        if ((ConvertTo-AppVersion $release.Version) -le (ConvertTo-AppVersion $CurrentVersion)) {
            throw 'An older or identical version cannot be installed.'
        }
        if ((Get-Item -LiteralPath $Target).IsReadOnly) { throw 'The application EXE is read-only. Move it to a writable folder and try again.' }
        $probe = Join-Path ([IO.Path]::GetDirectoryName($Target)) ('.magix-probe-' + [guid]::NewGuid().ToString('N'))
        try { [IO.File]::WriteAllText($probe, ''); [IO.File]::Delete($probe) }
        catch { throw 'The application directory is not writable. Move the portable application to a writable folder and try again.' }
        $originalHash = (Get-FileHash -LiteralPath $Target -Algorithm SHA256).Hash
        $download = Join-Path $Directory 'download.exe'
        Write-UpdateStatus $Directory 'downloading' @{Percent = 0}
        Save-ReleaseExecutable $release $download $Directory $parent
        Write-UpdateStatus $Directory 'verifying'
        Assert-UpdateExecutable $download $release $Target $CurrentVersion
        Assert-UpdateActive $Directory $parent
        Write-UpdateStatus $Directory 'ready'
        $deadline = (Get-Date).AddMinutes(2)
        while (-not [IO.File]::Exists((Join-Path $Directory 'commit'))) {
            Assert-UpdateActive $Directory $parent
            if ((Get-Date) -gt $deadline) { throw 'Timed out waiting for the application to save its settings.' }
            Start-Sleep -Milliseconds 100
        }
        Install-VerifiedUpdate $Directory $Target $download $release $CurrentVersion $originalHash $parent
        $success = $true
    } catch {
        $message = $_.Exception.Message
        [IO.File]::WriteAllText((Join-Path $Directory 'error.txt'), $message, [Text.Encoding]::UTF8)
        Write-UpdateStatus $Directory 'error'
        if ($null -ne $parent -and $parent.HasExited) {
            Add-Type -AssemblyName System.Windows.Forms
            $null = [Windows.Forms.MessageBox]::Show("$message`r`n`r`nDetails: $Directory", "Elodie's Magix update", 'OK', 'Error')
        }
    } finally {
        if ($ownsMutex) { $mutex.ReleaseMutex() }
        if ($null -ne $mutex) { $mutex.Dispose() }
        if ($null -ne $parent) { $parent.Dispose() }
    }
    if ($success) { Remove-UpdateDirectory $Directory }
}

# Dot-sourcing defines functions for the signing tool and isolated tests only.
if ($MyInvocation.InvocationName -ne '.') { Invoke-UpdateWorker }
