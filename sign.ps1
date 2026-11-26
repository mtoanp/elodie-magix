#Requires -Version 5.1
[CmdletBinding()]
param(
    [string]$ExePath
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

if ($env:OS -ne 'Windows_NT') { throw 'Signing requires Windows.' }
if ([string]::IsNullOrWhiteSpace($ExePath)) { $ExePath = Join-Path $PSScriptRoot "app\Elodie's Magix.exe" }
if (-not (Test-Path -LiteralPath $ExePath -PathType Leaf)) {
    throw 'Compile the application first, then run .\sign.ps1.'
}
$ExePath = (Resolve-Path -LiteralPath $ExePath).ProviderPath
if ([System.IO.Path]::GetExtension($ExePath) -ne '.exe') { throw 'ExePath must be an executable.' }
try {
    $file = [System.IO.File]::Open($ExePath, 'Open', 'ReadWrite', 'Read')
    $file.Dispose()
} catch {
    throw 'Close the application and ensure the EXE is writable, then run .\sign.ps1 again.'
}

$now = Get-Date
$certificate = Get-ChildItem -LiteralPath 'Cert:\CurrentUser\My' -CodeSigningCert |
    Where-Object {
        $_.Subject -eq 'CN=mtoanp' -and $_.FriendlyName -eq "Elodie's Magix signing" -and
        $_.HasPrivateKey -and $_.NotBefore -le $now -and $_.NotAfter -gt $now
    } | Sort-Object NotAfter -Descending | Select-Object -First 1

if ($null -eq $certificate) {
    $parameters = @{
        Type = 'CodeSigningCert'
        Subject = 'CN=mtoanp'
        FriendlyName = "Elodie's Magix signing"
        CertStoreLocation = 'Cert:\CurrentUser\My'
        Provider = 'Microsoft Software Key Storage Provider'
        KeyAlgorithm = 'RSA'
        KeyLength = 3072
        HashAlgorithm = 'SHA256'
        KeyUsage = 'DigitalSignature'
        KeyExportPolicy = 'NonExportable'
        NotBefore = $now.AddMinutes(-5)
        NotAfter = $now.AddYears(1)
    }
    $certificate = New-SelfSignedCertificate @parameters
}

$publicPath = Join-Path $PSScriptRoot 'mtoanp.cer'
$stagedPath = Join-Path (Split-Path -Parent $ExePath) ('.sign-' + [guid]::NewGuid().ToString('N') + '.exe')
try {
    # Publish the signed copy only after verification, keeping the original on failure.
    Copy-Item -LiteralPath $ExePath -Destination $stagedPath
    $signature = Set-AuthenticodeSignature -LiteralPath $stagedPath -Certificate $certificate -HashAlgorithm SHA256 -IncludeChain Signer
    if ($null -eq $signature.SignerCertificate -or $signature.SignerCertificate.Thumbprint -ne $certificate.Thumbprint) {
        throw "Signing failed: $($signature.StatusMessage)"
    }
    # Self-signed certificates can report UnknownError for CERT_E_UNTRUSTEDROOT.
    # Allow that specific Windows error; reject hash mismatches and other failures.
    $untrustedRootMessage = [System.ComponentModel.Win32Exception]::new(-2146762487).Message
    if ($signature.Status -ne 'Valid' -and $signature.StatusMessage -ne $untrustedRootMessage) {
        throw "Signature verification failed: $($signature.StatusMessage)"
    }
    Export-Certificate -Cert $certificate -FilePath $publicPath -Type CERT -Force | Out-Null
    Move-Item -LiteralPath $stagedPath -Destination $ExePath -Force
    Write-Warning 'Self-signed certificate: other PCs and SmartScreen will not automatically trust it.'
    [pscustomobject]@{
        Executable = $ExePath
        PublicCertificate = $publicPath
        Signer = $certificate.Subject
        Thumbprint = $certificate.Thumbprint
        Expires = $certificate.NotAfter
        SignatureStatus = if ($signature.Status -eq 'Valid') { 'Valid on this PC' } else { 'Signed; self-signed certificate is not trusted' }
    }
} finally {
    if (Test-Path -LiteralPath $stagedPath) { Remove-Item -LiteralPath $stagedPath }
    $certificate.Dispose()
}
