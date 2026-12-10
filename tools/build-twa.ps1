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

  # Bubblewrap composes the apksigner/jarsigner call as ONE string and runs it
  # through cmd.exe, so a JDK path containing spaces dies with
  #   'C:\Program' is not recognized as an internal or external command
  # even though Gradle itself is fine. Point Bubblewrap at a space-free junction.
  $bwConfigPath = Join-Path $env:USERPROFILE '.bubblewrap\config.json'
  if (Test-Path $bwConfigPath) {
    $bwConfig = Get-Content $bwConfigPath -Raw | ConvertFrom-Json
    if ($bwConfig.androidSdkPath -match '\s') {
      Warn "Android SDK path contains spaces: $($bwConfig.androidSdkPath)"
    }
    if ($bwConfig.jdkPath -match '\s') {
      $shortJdk = Join-Path $env:USERPROFILE 'jdk17'
      if (-not (Test-Path (Join-Path $shortJdk 'bin\java.exe'))) {
        if (-not (Test-Path $shortJdk)) { cmd /c mklink /J "$shortJdk" "$($bwConfig.jdkPath)" | Out-Null }
      }
      if (Test-Path (Join-Path $shortJdk 'bin\java.exe')) {
        $bwConfig.jdkPath = $shortJdk
        ($bwConfig | ConvertTo-Json -Compress) | Set-Content $bwConfigPath -Encoding ASCII
        $env:JAVA_HOME = $shortJdk
        $keytool = Join-Path $shortJdk 'bin\keytool.exe'
        Warn "Bubblewrap JDK path had spaces; repointed to $shortJdk"
      } else {
        Warn 'Could not create a space-free JDK junction - signing will likely fail.'
      }
    }
  } else {
    Warn "No Bubblewrap config at $bwConfigPath; run bubblewrap once first."
  }

  # ------------------------------------------------------------ 2. Node/npx
  Step 2 'Checking Node.js'
  Ok ("node " + (& node --version))

  # PowerShell 5.1's `npx.ps1` shim mangles its own arguments when invoked from
  # a script: `npx --version` arrives as `npm exec px --version`, which fails
  # with "could not determine executable to run". Bypass the shim by resolving
  # npx.cmd directly, or fall back to calling npx's JS entry point via node.
  $npxExe = $null
  $npxPrefix = @()
  foreach ($candidate in @((Join-Path $env:ProgramFiles 'nodejs\npx.cmd'), (Join-Path $env:APPDATA 'npm\npx.cmd'))) {
    if (Test-Path $candidate) { $npxExe = $candidate; break }
  }
  if (-not $npxExe) {
    $nodeCmd = Get-Command node -ErrorAction SilentlyContinue
    $npxCli = if ($nodeCmd) { Join-Path (Split-Path -Parent $nodeCmd.Source) 'node_modules\npm\bin\npx-cli.js' }
    if (-not $nodeCmd -or -not (Test-Path $npxCli)) { throw 'No usable npx found. Install Node.js 18+.' }
    $npxExe = $nodeCmd.Source
    $npxPrefix = @($npxCli)
  }
  Ok "npx: $npxExe"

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
  Write-Host '    Build needs the keystore password. Either type it when prompted, or'
  Write-Host '    set it up front (keeps it out of your shell history if you use $env:):'
  Write-Host '      $env:BUBBLEWRAP_KEYSTORE_PASSWORD = "..."'
  Write-Host '      $env:BUBBLEWRAP_KEY_PASSWORD      = "..."'
  Write-Host '    Reuse the same value for both - the keytool key uses the store password.'
  Write-Host '    First build downloads Gradle dependencies: expect several minutes.'
  Write-Host ''

  # Naming the binary explicitly via -p is required: `npx <pkg>` alone cannot
  # decide which executable in the package to run.
  $bwArgs = @('--yes', '-p', '@bubblewrap/cli', 'bubblewrap')
  $webManifest = 'https://www.calcqi.com/manifest.webmanifest'

  if (-not (Test-Path 'android')) {
    Write-Host '    No android/ project found - running bubblewrap init (INTERACTIVE).'
    Write-Host '    Answer the prompts; the values to use are listed in' -NoNewline
    Write-Host ' play-store\PLAY_STORE_CHECKLIST.md'
    & $npxExe @npxPrefix @bwArgs init "--manifest=$webManifest" --directory android
    if ($LASTEXITCODE -ne 0) { throw "bubblewrap init failed (exit code $LASTEXITCODE). Nothing was built." }
    if (-not (Test-Path 'android\app\build.gradle')) { throw 'bubblewrap init reported success but the android/ project is incomplete.' }
    Ok 'android/ project created.'
  } else {
    Ok 'android/ project already present, skipping init.'
  }

  # twa-manifest.json at the repo root is authoritative; the build reads the
  # copy that sits next to the Gradle project.
  Copy-Item 'twa-manifest.json' 'android\twa-manifest.json' -Force

  # Bubblewrap compares the manifest against manifest-checksum.txt and, on a
  # mismatch, offers to "apply changes" - which bumps versionCode/versionName.
  # Keep the checksum in step so a rebuild never silently re-versions the app.
  $sha1 = [System.Security.Cryptography.SHA1]::Create()
  try {
    $manifestBytes = [System.IO.File]::ReadAllBytes((Join-Path $root 'android\twa-manifest.json'))
    $manifestHash = ($sha1.ComputeHash($manifestBytes) | ForEach-Object { $_.ToString('x2') }) -join ''
  } finally { $sha1.Dispose() }
  [System.IO.File]::WriteAllText((Join-Path $root 'android\manifest-checksum.txt'), $manifestHash, (New-Object System.Text.UTF8Encoding($false)))
  Ok 'Synced twa-manifest.json and manifest-checksum.txt into android/'

  Push-Location 'android'
  $gradlew = Join-Path (Get-Location).Path 'gradlew.bat'
  try {
    # Regeneration deletes and rewrites the whole project, so a half-finished
    # run can leave android/ without a Gradle project. Rebuild it from the
    # manifest we just synced (no version bump).
    if (-not (Test-Path 'app\build.gradle')) {
      Warn 'android/ project is incomplete - regenerating from twa-manifest.json.'
      & $npxExe @npxPrefix @bwArgs update --skipVersionUpgrade
      if ($LASTEXITCODE -ne 0) { throw "bubblewrap update failed (exit code $LASTEXITCODE)." }
      Ok 'android/ project regenerated.'
    }

    # A Gradle daemon left over from a previous run keeps build outputs open,
    # which Windows reports as "EBUSY: resource busy or locked".
    if (Test-Path $gradlew) {
      Write-Host '    Stopping any running Gradle daemons...'
      & $gradlew --stop 2>&1 | Out-Null
    }

    $attempt = 0
    do {
      $attempt++
      & $npxExe @npxPrefix @bwArgs build
      $buildCode = $LASTEXITCODE
      if ($buildCode -ne 0 -and $attempt -lt 2) {
        Warn 'Build failed. Stopping Gradle and clearing the dex cache, then retrying once.'
        if (Test-Path $gradlew) { & $gradlew --stop 2>&1 | Out-Null }
        Remove-Item 'app\build\intermediates\dex' -Recurse -Force -ErrorAction SilentlyContinue
      }
    } while ($buildCode -ne 0 -and $attempt -lt 2)
  } finally {
    Pop-Location
  }
  if ($buildCode -ne 0) { throw "bubblewrap build failed (exit code $buildCode). Nothing was built." }

  # Bubblewrap writes the SIGNED bundle to the project root. The copy under
  # app/build/outputs is Gradle's unsigned output - Play rejects it on upload,
  # so never point the user at that one.
  $signedAab = Join-Path $root 'android\app-release-bundle.aab'
  if (Test-Path $signedAab) {
    $aab = Get-Item $signedAab
    Ok ("Signed bundle: " + $aab.FullName)
    Ok ("Size: " + [math]::Round($aab.Length / 1MB, 1) + " MB")
  } else {
    $unsigned = Get-ChildItem -Path 'android\app\build\outputs\bundle' -Filter *.aab -Recurse -ErrorAction SilentlyContinue |
      Sort-Object LastWriteTime -Descending | Select-Object -First 1
    if ($unsigned) {
      throw ("Only an UNSIGNED bundle exists (" + $unsigned.FullName + "). Do not upload that - the signing step did not run.")
    }
    throw 'Build reported success but no .aab was produced.'
  }

  # --------------------------------------------------- 5. Asset Links digest
  Step 5 'Writing .well-known/assetlinks.json from the signed bundle'
  # Reading the certificate out of the signed bundle needs no keystore password
  # (unlike `keytool -list`, which prompts with input hidden and looks like a
  # hang), and it reports the certificate that was actually applied.
  # Merging a native command's stderr under ErrorActionPreference=Stop raises a
  # bogus NativeCommandError in PowerShell 5.1, so relax it just for this call.
  $prevEap = $ErrorActionPreference
  $ErrorActionPreference = 'Continue'
  $certOut = & $keytool -printcert -jarfile $aab.FullName 2>&1 | Out-String
  $ErrorActionPreference = $prevEap
  $m = [regex]::Match($certOut, 'SHA-?256:\s*([0-9A-Fa-f:]{95})')
  if (-not $m.Success) {
    Warn 'Could not read the SHA-256 fingerprint from the signed bundle.'
    Warn 'Run this and paste the value into .well-known/assetlinks.json manually:'
    Write-Host ("      `"$keytool`" -printcert -jarfile `"" + $aab.FullName + "`"") -ForegroundColor Yellow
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
