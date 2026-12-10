<#
.SYNOPSIS
  Rewrites .well-known/assetlinks.json from the signed bundle, optionally adding
  extra certificate fingerprints (e.g. the Google Play App Signing key).

.DESCRIPTION
  Android verifies the certificate of the INSTALLED app, so if you ship through
  Play App Signing you need BOTH fingerprints in the file:
    - your upload key (read automatically from the signed bundle)
    - Google's app signing key (pass with -Fingerprint)

  This does not build anything, so it takes seconds and never needs the
  keystore password.

.EXAMPLE
  powershell -ExecutionPolicy Bypass -File tools\set-fingerprint.ps1 -Fingerprint AB:CD:...

.EXAMPLE
  # Just re-derive the file from the existing bundle
  powershell -ExecutionPolicy Bypass -File tools\set-fingerprint.ps1
#>
param(
  [string[]]$Fingerprint = @(),
  [string]$Bundle = 'android\app-release-bundle.aab',
  [string]$PackageName = 'com.calcqi.app'
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
Push-Location $root

function Ok($text)   { Write-Host "    OK  $text" -ForegroundColor Green }
function Warn($text) { Write-Host "    !!  $text" -ForegroundColor Yellow }

try {
  # ---- keytool: prefer the space-free junction the build script sets up ----
  $keytool = $null
  $shortJdk = Join-Path $env:USERPROFILE 'jdk17'
  if (Test-Path (Join-Path $shortJdk 'bin\keytool.exe')) {
    $keytool = Join-Path $shortJdk 'bin\keytool.exe'
  } elseif ($env:JAVA_HOME -and (Test-Path (Join-Path $env:JAVA_HOME 'bin\keytool.exe'))) {
    $keytool = Join-Path $env:JAVA_HOME 'bin\keytool.exe'
  } else {
    $cmd = Get-Command keytool -ErrorAction SilentlyContinue
    if ($cmd) { $keytool = $cmd.Source }
  }
  if (-not $keytool) { throw 'keytool not found. A JDK is required.' }

  if (-not (Test-Path $Bundle)) {
    throw "No signed bundle at '$Bundle'. Build it first, or pass -Bundle <path>."
  }

  # ---- upload-key fingerprint straight out of the signed bundle ----
  $prevEap = $ErrorActionPreference
  $ErrorActionPreference = 'Continue'
  $certOut = & $keytool -printcert -jarfile $Bundle 2>&1 | Out-String
  $ErrorActionPreference = $prevEap
  if ($certOut -notmatch 'SHA-?256:\s*([0-9A-Fa-f:]{95})') {
    throw "'$Bundle' is not signed, or its certificate could not be read."
  }
  $uploadFp = ($Matches[1] -replace '[^0-9A-Fa-f]', '').ToUpperInvariant()
  Ok "upload key : $uploadFp"

  $fps = @($uploadFp)
  foreach ($f in $Fingerprint) {
    $clean = ($f -replace '[^0-9A-Fa-f]', '').ToUpperInvariant()
    if ($clean.Length -ne 64) { throw "Not a SHA-256 certificate fingerprint: '$f'" }
    if ($fps -notcontains $clean) {
      $fps += $clean
      Ok "extra key  : $clean"
    } else {
      Warn "duplicate, already present: $clean"
    }
  }

  # ---- emit assetlinks.json ----
  $fpJson = ($fps | ForEach-Object { '"' + ($_ -replace '(..)(?=.)', '$1:') + '"' }) -join ', '
  $json = @"
[
  {
    "relation": ["delegate_permission/common.handle_all_urls"],
    "target": {
      "namespace": "android_app",
      "package_name": "$PackageName",
      "sha256_cert_fingerprints": [$fpJson]
    }
  }
]
"@

  $outPath = Join-Path $root '.well-known\assetlinks.json'
  # Normalise to a single trailing newline so repeated runs never show as a diff.
  $json = $json.TrimEnd() + "`n"
  [System.IO.File]::WriteAllText($outPath, $json, (New-Object System.Text.UTF8Encoding($false)))
  Ok "wrote .well-known\assetlinks.json ($($fps.Count) fingerprint(s))"

  if ($fps.Count -eq 1) {
    Write-Host ''
    Warn 'Only the upload key is present.'
    Warn 'If this app ships via Play App Signing, also add Google''s key:'
    Write-Host '      tools\set-fingerprint.ps1 -Fingerprint <PLAY_APP_SIGNING_SHA256>' -ForegroundColor Yellow
    Warn 'Otherwise the installed app will show a browser URL bar.'
  }

  Write-Host ''
  Write-Host '  Deploy it with:' -ForegroundColor Cyan
  Write-Host '      git add .well-known/assetlinks.json'
  Write-Host "      git commit -m `"assetlinks: add certificate fingerprint`""
  Write-Host '      git push origin main'
} finally {
  Pop-Location
}
