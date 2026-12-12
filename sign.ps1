#Requires -Version 5.1
[CmdletBinding()]
param(
    [string]$ExePath
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'lib\UpdateWorker.ps1')

if ($env:OS -ne 'Windows_NT') { throw 'Signing requires Windows.' }
if ([string]::IsNullOrWhiteSpace($ExePath)) { $ExePath = Join-Path $PSScriptRoot "app\Elodie Magix.exe" }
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
$publicPath = Join-Path $PSScriptRoot 'mtoanp.cer'
$publicCertificate = [System.Security.Cryptography.X509Certificates.X509Certificate2]::new($publicPath)
try {
    if ((Get-BytesHash $publicCertificate.RawData) -cne $script:PublisherCertificateHash) {
        throw 'mtoanp.cer does not match the updater publisher pin. Review certificate rotation before signing.'
    }
    $thumbprint = $publicCertificate.Thumbprint
    if ($publicCertificate.NotBefore -gt $now) {
        throw "The pinned publisher certificate $thumbprint is not valid until $($publicCertificate.NotBefore). Check the system clock."
    }
    if ($publicCertificate.NotAfter -le $now) {
        throw "The pinned publisher certificate $thumbprint expired on $($publicCertificate.NotAfter). Check the system clock and plan certificate rotation before distributing updates."
    }
} finally {
    $publicCertificate.Dispose()
}
$signingStore = 'Cert:\CurrentUser\My'
$certificate = Get-ChildItem -LiteralPath $signingStore -CodeSigningCert |
    Where-Object { $_.Thumbprint -eq $thumbprint -and $_.HasPrivateKey } |
    Select-Object -First 1

if ($null -eq $certificate) {
    throw "The private key for the pinned publisher certificate $thumbprint is missing from $signingStore. Run this script from the Windows profile that created the certificate, or import a matching PFX backup."
}

$stagedPath = Join-Path (Split-Path -Parent $ExePath) ('.sign-' + [guid]::NewGuid().ToString('N') + '.exe')
try {
    # Publish the signed copy only after verification, keeping the original on failure.
    Copy-Item -LiteralPath $ExePath -Destination $stagedPath
    $signature = Set-AuthenticodeSignature -LiteralPath $stagedPath -Certificate $certificate -HashAlgorithm SHA256 -IncludeChain Signer
    if ($null -eq $signature.SignerCertificate -or $signature.SignerCertificate.Thumbprint -ne $certificate.Thumbprint) {
        throw "Signing failed: $($signature.StatusMessage)"
    }
    Assert-PublisherSignature $stagedPath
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
