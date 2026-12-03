# SPDX-License-Identifier: GPL-3.0-only
# Copyright © 2026 Oleksandr Rubtsov. Additional terms under GPL-3.0 section 7 apply; see NOTICE.md.
# Packages Ferry for the Microsoft Store (MSIX). Tauri doesn't build MSIX, so this lays out the
# app built by `tauri build --no-bundle` with its resources, logos and
# app/src-tauri/windows/msix/AppxManifest.xml, and packs it with the Windows SDK's makeappx.
# The packages are unsigned: the Store signs what it accepts. See docs/RELEASING.md.
#
# Usage (from the repo root, after `./build.ps1`, which builds target/release/ferry-desktop.exe):
#   pwsh scripts/msix.ps1 [-Arch x64|arm64] [-Binary <exe>] [-Install]
#       Writes target/msix/packages/Ferry-<version>-windows-<arch>.msix. -Install also registers
#       the unpacked layout for this user, which needs Developer Mode, to try the packaged app.
#   pwsh scripts/msix.ps1 -Bundle
#       Combines target/msix/packages/*.msix into Ferry-<version>-windows.msixbundle and wraps it
#       as Ferry-<version>-windows.msixupload, the file Partner Center and msstore take.
[CmdletBinding(DefaultParameterSetName = 'Pack')]
param(
    [Parameter(ParameterSetName = 'Pack')]
    [ValidateSet('x64', 'arm64')]
    [string] $Arch = $(if ([Runtime.InteropServices.RuntimeInformation]::OSArchitecture -eq 'Arm64') { 'arm64' } else { 'x64' }),
    [Parameter(ParameterSetName = 'Pack')]
    [string] $Binary,
    [Parameter(ParameterSetName = 'Pack')]
    [switch] $Install,
    [Parameter(ParameterSetName = 'Bundle', Mandatory)]
    [switch] $Bundle,
    # x.y.z; defaults to the version in tauri.conf.json.
    [string] $Version,
    [string] $OutDir = 'target/msix'
)
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true

$root = Resolve-Path (Join-Path $PSScriptRoot '..')
$tauri = Join-Path $root 'app/src-tauri'
$config = Get-Content (Join-Path $tauri 'tauri.conf.json') -Raw | ConvertFrom-Json
if (-not $Version) { $Version = $config.version }
# MSIX versions have four parts, each at most 65535. The Store needs the first part above 0 and
# keeps the last one at 0, so Ferry x.y.z is Store version (x+1).y.z.0: 0.4.0 is 1.4.0.0, and
# 1.0.0 will be 2.0.0.0, still newer. Keep this mapping: the Store never takes a lower version.
if ($Version -notmatch '^(\d+)\.(\d+)\.(\d+)$') { throw "Version $Version isn't x.y.z." }
$parts = @(([int]$Matches[1] + 1), [int]$Matches[2], [int]$Matches[3])
if ($parts | Where-Object { $_ -gt 65535 }) { throw "Version $Version doesn't fit an MSIX version." }
$msixVersion = "$($parts -join '.').0"
$OutDir = [IO.Path]::GetFullPath($OutDir, "$root")
$packages = Join-Path $OutDir 'packages'

# The newest Windows SDK's makeappx, built for this machine if the SDK has that build.
function Find-SdkTool([string] $name) {
    $hostArch = if ([Runtime.InteropServices.RuntimeInformation]::OSArchitecture -eq 'Arm64') { 'arm64' } else { 'x64' }
    $bin = Join-Path ${env:ProgramFiles(x86)} 'Windows Kits/10/bin'
    $tool = Get-ChildItem $bin -Directory -Filter '10.*' -ErrorAction SilentlyContinue |
        Sort-Object { [version]$_.Name } -Descending |
        ForEach-Object { (Join-Path $_.FullName "$hostArch/$name"), (Join-Path $_.FullName "x64/$name") } |
        Where-Object { Test-Path -LiteralPath $_ } |
        Select-Object -First 1
    if (-not $tool) { throw "$name not found: install the Windows SDK (winget install Microsoft.WindowsSDK.10.0.26100)." }
    $tool
}
$makeappx = Find-SdkTool 'makeappx.exe'

if ($Bundle) {
    $inputs = @(Get-ChildItem $packages -Filter "Ferry-$Version-windows-*.msix" -ErrorAction SilentlyContinue)
    if ($inputs.Count -eq 0) { throw "No Ferry $Version .msix packages in $packages to bundle." }
    # makeappx bundles a whole folder: give it only this version's packages.
    $staging = Join-Path $OutDir 'bundle-input'
    Remove-Item -LiteralPath $staging -Recurse -Force -ErrorAction SilentlyContinue
    New-Item -ItemType Directory -Path $staging | Out-Null
    $inputs | Copy-Item -Destination $staging
    $bundlePath = Join-Path $OutDir "Ferry-$Version-windows.msixbundle"
    $uploadPath = Join-Path $OutDir "Ferry-$Version-windows.msixupload"
    & $makeappx bundle /o /bv $msixVersion /d $staging /p $bundlePath | Out-Host
    # An .msixupload is a zip holding the bundle (and, optionally, symbols).
    Remove-Item -LiteralPath $uploadPath -ErrorAction SilentlyContinue
    Compress-Archive -LiteralPath $bundlePath -DestinationPath "$uploadPath.zip" -CompressionLevel NoCompression
    Move-Item -LiteralPath "$uploadPath.zip" -Destination $uploadPath
    Write-Host "Bundled $($inputs.Count) package(s): $uploadPath"
    return
}

# ------------------------------------------------------------------ layout
if (-not $Binary) { $Binary = Join-Path $root 'target/release/ferry-desktop.exe' }
if (-not (Test-Path -LiteralPath $Binary)) {
    throw "$Binary not found: build it first with ./build.ps1 (or pass -Binary)."
}
$exeName = 'Ferry.exe'
$layout = Join-Path $OutDir "layout-$Arch"
if ($Install) {
    # A registered layout is the installed app: unregister it before replacing its files.
    $identity = ([xml](Get-Content (Join-Path $tauri 'windows/msix/AppxManifest.xml') -Raw)).Package.Identity.Name
    Get-AppxPackage -Name $identity | Where-Object InstallLocation -eq $layout | Remove-AppxPackage
}
Remove-Item -LiteralPath $layout -Recurse -Force -ErrorAction SilentlyContinue
New-Item -ItemType Directory -Path (Join-Path $layout 'Assets') -Force | Out-Null
Copy-Item -LiteralPath $Binary -Destination (Join-Path $layout $exeName)

# The documents Tauri bundles beside the app (bundle > resources), where the app looks for them.
foreach ($resource in $config.bundle.resources.PSObject.Properties) {
    $destination = Join-Path $layout $resource.Value
    New-Item -ItemType Directory -Path (Split-Path $destination) -Force | Out-Null
    Copy-Item -LiteralPath (Join-Path $tauri $resource.Name) -Destination $destination
}

# The logos `tauri icon` writes for Windows, and the .ferry document icon.
$icons = Join-Path $tauri 'icons'
foreach ($logo in 'StoreLogo', 'Square44x44Logo', 'Square71x71Logo', 'Square150x150Logo') {
    Copy-Item -LiteralPath (Join-Path $icons "$logo.png") -Destination (Join-Path $layout "Assets/$logo.png")
}
Copy-Item -LiteralPath (Join-Path $icons 'ferry-file.png') -Destination (Join-Path $layout 'Assets/FerryFile.png')

$escape = { param($text) [Security.SecurityElement]::Escape($text) }
$manifest = (Get-Content (Join-Path $tauri 'windows/msix/AppxManifest.xml') -Raw).
    Replace('{{VERSION}}', $msixVersion).
    Replace('{{ARCH}}', $Arch).
    Replace('{{EXECUTABLE}}', $exeName).
    Replace('{{DESCRIPTION}}', (& $escape $config.bundle.shortDescription))
if ($manifest -match '\{\{\w+\}\}') { throw "AppxManifest.xml has an unfilled value: $($Matches[0])" }
Set-Content -LiteralPath (Join-Path $layout 'AppxManifest.xml') -Value $manifest -Encoding utf8NoBOM

# ------------------------------------------------------------------ pack
New-Item -ItemType Directory -Path $packages -Force | Out-Null
$package = Join-Path $packages "Ferry-$Version-windows-$Arch.msix"
& $makeappx pack /o /h SHA256 /d $layout /p $package | Out-Host
Write-Host "Packed $package"

if ($Install) {
    Add-AppxPackage -Register (Join-Path $layout 'AppxManifest.xml') -ForceApplicationShutdown
    Write-Host "Registered $layout. Start Ferry from the Start menu; remove it from Settings > Apps."
}
