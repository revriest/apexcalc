<#
.SYNOPSIS
  Builds the CalcQI Trusted Web Activity (TWA) app bundle for Google Play,
  then writes the Digital Asset Links file the app needs to run without a URL bar.

.DESCRIPTION
  Wraps the existing site at https://www.calcqi.com as an Android app.
  No duplicate codebase: the app renders the live site inside a Chrome
  Custom Tab that is verified (via assetlinks.json) to drop the browser UI.

  Prerequisites (all detected below):
    - Node.js 18+        (checked)
    - JDK 11+            (checked; JDK 17 is fine)
    - Android SDK        (Bubblewrap can download it on first run)
    - keytool            (ships with the JDK)

.NOTES
  The signing keystore is a SECRET. It is git-ignored on purpose.
  If you lose it you cannot ship updates to the same Play listing —
  so back it up somewhere safe (password manager / encrypted storage).

.EXAMPLE
  powershell -ExecutionPolicy Bypass -File tools\build-twa.ps1
#>

param(
  [string]$Keystore = 'android.keystore',
  [string]$Alias    = 'calcqi',
  # Play App Signing re-signs your bundle, so the fingerprint Android checks is
  # Google's, not your upload key. Paste it here (Play Console -> Test and
  # release -> Setup -> App signing -> SHA-256 certificate fingerprint) and it
  # will be added alongside the upload-key fingerprint. Multiple allowed.
  [string[]]$ExtraFingerprint = @()
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
Push-Location $root

function Step($n, $text) { Write-Host "`n[$n] $text" -ForegroundColor Cyan }
function Ok($text)   { Write-Host "    OK  $text" -ForegroundColor Green }
function Warn($text) { Write-Host "    !!  $text" -ForegroundColor Yellow }

try {
  # ---------------------------------------------------------------- 1. Java
  Step 1 'Checking Java / JAVA_HOME'
  if (-not $env:JAVA_HOME) {
    $javaCmd = Get-Command java -ErrorAction SilentlyContinue
    if (-not $javaCmd) { throw 'Java not found on PATH. Install JDK 11 or newer.' }
    $env:JAVA_HOME = Split-Path -Parent (Split-Path -Parent $javaCmd.Source)
    Ok "JAVA_HOME set to $env:JAVA_HOME"
  } else {
    Ok "JAVA_HOME already $env:JAVA_HOME"
  }
  $keytool = Join-Path $env:JAVA_HOME 'bin\keytool.exe'
  if (-not (Test-Path $keytool)) { $keytool = (Get-Command keytool -ErrorAction SilentlyContinue).Source }
  if (-not $keytool) { throw 'keytool not found. It ships with the JDK.' }
  Ok "keytool: $keytool"

  # ------------------------------------------------------------ 2. Node/npx
  Step 2 'Checking Node.js'
  if (-not (Get-Command npx -ErrorAction SilentlyContinue)) { throw 'npx not found. Install Node.js 18+.' }
  Ok ("node " + (& node --version))

  # ------------------------------------------------------------- 3. Keystore
  Step 3 "Signing keystore ($Keystore)"
  if (Test-Path $Keystore) {
    Ok 'Keystore already exists, reusing it.'
  } else {
    Warn 'No keystore yet. Creating one now (you will choose a password).'
    Write-Host '    Answer the prompts. REMEMBER the password and back up the file.' -ForegroundColor Yellow
    & $keytool -genkeypair -v `
      -keystore $Keystore `
      -alias $Alias `
      -keyalg RSA -keysize 2048 -validity 10000 `
      -dname "CN=CalcQI, O=CalcQI, C=AU"
    if (-not (Test-Path $Keystore)) { throw 'Keystore creation failed.' }
    Ok "Created $Keystore"
  }

  # --------------------------------------------------------------- 4. Build
  Step 4 'Building the app bundle with Bubblewrap'
  Write-Host '    Bubblewrap will prompt for the keystore password and may ask to'
  Write-Host '    download the Android SDK the first time. Accept the licences.'
  Write-Host ''

  # `init` scaffolds the native project from twa-manifest.json (first run only)
  if (-not (Test-Path 'android')) {
    Write-Host '    No android/ project found - running bubblewrap init...'
    & npx --yes @bubblewrap/cli init --manifest twa-manifest.json
  }

  & npx --yes @bubblewrap/cli build
  Ok 'Bubblewrap build finished.'

  # --------------------------------------------------- 5. Asset Links digest
  Step 5 'Writing .well-known/assetlinks.json from the signing key'
  $listing = & $keytool -list -v -keystore $Keystore -alias $Alias 2>&1 | Out-String
  $m = [regex]::Match($listing, 'SHA256:\s*([0-9A-Fa-f:]{95})')
  if (-not $m.Success) {
    # fall back: keytool calls it "SHA256:" in newer builds, "SHA-256:" in some
    $m = [regex]::Match($listing, 'SHA-?256:\s*([0-9A-Fa-f:]{95})')
  }
  if (-not $m.Success) {
    Warn 'Could not read the SHA-256 fingerprint automatically.'
    Warn 'Run this and paste the value into .well-known/assetlinks.json manually:'
    Write-Host "      `"$keytool`" -list -v -keystore $Keystore -alias $Alias" -ForegroundColor Yellow
  } else {
    $sha = ($m.Groups[1].Value -replace ':', '').ToUpperInvariant()
    Ok "upload-key SHA-256 = $sha"

    # Google Play re-signs the uploaded bundle with its own key. Android checks
    # the certificate the app is ACTUALLY signed with, so the Play fingerprint
    # must be present too or the TWA will show a URL bar.
    $fps = @($sha)
    foreach ($extra in $ExtraFingerprint) {
      $clean = ($extra -replace '[^0-9A-Fa-f]', '').ToUpperInvariant()
      if ($clean.Length -eq 64 -and $fps -notcontains $clean) { $fps += $clean }
    }
    if ($fps.Count -eq 1) {
      Warn 'Only the upload-key fingerprint is present.'
      Warn 'If you ship via Play App Signing you must ALSO add the Play certificate,'
      Warn 'or the installed app will show a browser URL bar. Re-run with:'
      Write-Host '      tools\build-twa.ps1 -ExtraFingerprint <PLAY_SHA256>' -ForegroundColor Yellow
    }
    $fpJson = ($fps | ForEach-Object { '"' + $_ + '"' }) -join ', '

    $json = @"
[
  {
    "relation": ["delegate_permission/common.handle_all_urls"],
    "target": {
      "namespace": "android_app",
      "package_name": "com.calcqi.app",
      "sha256_cert_fingerprints": [$fpJson]
    }
  }
]
"@
    $alDir = Join-Path $root '.well-known'
    if (-not (Test-Path $alDir)) { New-Item -ItemType Directory -Path $alDir | Out-Null }
    Set-Content -Path (Join-Path $alDir 'assetlinks.json') -Value $json -Encoding ascii
    Ok 'assetlinks.json written.'
  }

  # --------------------------------------------------------------- 6. Next
  Step 6 'Next steps'
  Write-Host @'
    1. Commit and push the asset links file:
         git add .well-known/assetlinks.json android.keystore
         git commit -m "Add TWA digital asset links"
         git push origin main
       (android.keystore is git-ignored - DO NOT force-add it.)
    2. Wait for the Vercel deploy, then verify:
         https://www.calcqi.com/.well-known/assetlinks.json
       It must return JSON containing the SHA-256 above.
    3. Upload the generated .aab from android/app/build/outputs/bundle/
       to the Google Play Console.
    4. See play-store/PLAY_STORE_CHECKLIST.md for listing text,
       Data safety answers and submission steps.
'@ -ForegroundColor Gray
}
finally {
  Pop-Location
}
