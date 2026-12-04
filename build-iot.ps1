# SPDX-License-Identifier: Apache-2.0
#
# Builds prunsrv.exe and prunmgr.exe of the IoT Invent fork (branch "iot").
# Installs the Visual C++ Build Tools and a JDK with winget when they are missing.
#
#   .\build-iot.ps1                 # every product of products\, for x64, x86 and arm64
#   .\build-iot.ps1 -Arch x64       # one architecture, or a list: -Arch x64,x86
#   .\build-iot.ps1 -Clean
#   .\build-iot.ps1 -NoInstall      # fail instead of installing missing tools
#   .\build-iot.ps1 -Product crosstalk-agent        # one product of products\, or a list
#   .\build-iot.ps1 -Product none   # prunsrv.exe and prunmgr.exe with the procrun icons
#   .\build-iot.ps1 -IconDir <dir>  # the same with other icons: procrunw.ico, procrunr.ico, procruns.ico
#
# Output: dist\<product>\<arch>\<name>.exe and <name>w.exe with the product's icons; without a
# product dist\<arch>\prunsrv.exe and prunmgr.exe. Log in build-iot.log

[CmdletBinding()]
param(
    # x64, x86, arm64; a comma separated list also works through build-iot.cmd
    [string[]] $Arch = @('x64', 'x86', 'arm64'),
    [switch] $Clean,
    # Products of products\<name>: each gets its icons and its file names, see products\README.md.
    # "all" (the default) builds every product, "none" the plain procrun binaries.
    [string[]] $Product = @('all'),
    # Directory with procrunw.ico (application), procrunr.ico (running) and procruns.ico
    # (stopped), which replace the procrun icons in this build only.
    [string] $IconDir,
    [switch] $NoInstall
)

$ErrorActionPreference = 'Stop'
$root = $PSScriptRoot
$vcComponent = 'Microsoft.VisualStudio.Component.VC.Tools.x86.x64'
$vcArmComponent = 'Microsoft.VisualStudio.Component.VC.Tools.ARM64'
$buildToolsId = 'Microsoft.VisualStudio.BuildTools'
$jdkId = 'EclipseAdoptium.Temurin.25.JDK'

# powershell -File passes "x64,arm64" as one string
$Arch = @($Arch | ForEach-Object { $_ -split ',' } | ForEach-Object { $_.Trim().ToLowerInvariant() } |
    Where-Object { $_ } | Select-Object -Unique)
foreach ($a in $Arch) {
    if ($a -notin 'x64', 'x86', 'arm64') { throw "Unknown architecture '$a', use x64, x86 or arm64." }
}
$Product = @($Product | ForEach-Object { $_ -split ',' } | ForEach-Object { $_.Trim() } | Where-Object { $_ } |
    Select-Object -Unique)
# -IconDir alone means the plain binaries with other icons.
if ($IconDir -and -not $PSBoundParameters.ContainsKey('Product')) { $Product = @('none') }
if ($Product -contains 'none') {
    if ($Product.Count -gt 1) { throw '-Product none cannot be combined with products.' }
    $Product = @()
}
$products = Join-Path $PSScriptRoot 'products'
if ($Product -contains 'all') {
    $Product = @(Get-ChildItem -Path $products -Directory | Where-Object { Test-Path (Join-Path $_.FullName 'product.psd1') } |
        ForEach-Object { $_.Name })
}
foreach ($p in $Product) {
    if (-not (Test-Path (Join-Path $products "$p\product.psd1"))) { throw "Unknown product '$p', see $products." }
}
if ($Product -and $IconDir) { throw '-Product brings its own icons, leave out -IconDir.' }

function Test-Winget {
    if (-not (Get-Command winget -ErrorAction SilentlyContinue)) {
        throw 'winget is not available. Install "App Installer" from the Microsoft Store, or install the tools by hand.'
    }
}

function Get-VsWhere {
    $vswhere = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio\Installer\vswhere.exe'
    if (Test-Path $vswhere) { return $vswhere }
    return $null
}

function Find-VsInstallation {
    $vswhere = Get-VsWhere
    if (-not $vswhere) { return $null }
    $required = @($vcComponent)
    if ($Arch -contains 'arm64') { $required += $vcArmComponent }
    $path = & $vswhere -latest -products * -requires $required -property installationPath
    if ($LASTEXITCODE -ne 0 -or -not $path) { return $null }
    return ($path | Select-Object -First 1)
}

function Install-BuildTools {
    if ($NoInstall) { throw "No Visual Studio with $vcComponent found." }
    Test-Winget
    Write-Host "Installing $buildToolsId with the C++ build tools workload ..."
    $add = '--add Microsoft.VisualStudio.Workload.VCTools --includeRecommended'
    if ($Arch -contains 'arm64') { $add += " --add $vcArmComponent" }
    $vswhere = Get-VsWhere
    $existing = $null
    if ($vswhere) {
        $existing = & $vswhere -latest -products Microsoft.VisualStudio.Product.BuildTools -property installationPath
    }
    if ($existing) {
        # Build Tools are there, only the workload is missing: modify the installation.
        $installer = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio\Installer\setup.exe'
        # No --wait: only the vs_*.exe bootstrapper knows it, setup.exe fails with 87.
        # Start-Process -Wait waits for setup.exe instead.
        $setupArgs = "modify --installPath `"$existing`" $add --quiet --norestart"
        $p = Start-Process -FilePath $installer -ArgumentList $setupArgs -Wait -PassThru -Verb RunAs
    } else {
        # Out-Host: winget's output must not become part of the function's return value.
        winget install --id $buildToolsId --exact --source winget --accept-package-agreements --accept-source-agreements `
            --override "--quiet --wait --norestart $add" | Out-Host
        if ($LASTEXITCODE -ne 0) { Write-Warning "winget exited with code $LASTEXITCODE." }
        $p = $null
    }
    if ($p -and $p.ExitCode -notin 0, 3010) { throw "Visual Studio installer failed with exit code $($p.ExitCode)." }
}

function Find-JavaHome {
    foreach ($candidate in @($env:JAVA_HOME)) {
        if ($candidate -and (Test-Path (Join-Path $candidate 'include\jni.h'))) { return $candidate }
    }
    foreach ($base in @("$env:ProgramFiles\Eclipse Adoptium", "$env:ProgramFiles\Java", "$env:ProgramFiles\Microsoft")) {
        if (-not (Test-Path $base)) { continue }
        $jdk = Get-ChildItem -Path $base -Directory -Filter 'jdk*' |
            Where-Object { Test-Path (Join-Path $_.FullName 'include\jni.h') } |
            Sort-Object Name -Descending | Select-Object -First 1
        if ($jdk) { return $jdk.FullName }
    }
    return $null
}

function Install-Jdk {
    if ($NoInstall) { throw 'No JDK found (JAVA_HOME with include\jni.h).' }
    Test-Winget
    Write-Host "Installing $jdkId ..."
    winget install --id $jdkId --exact --source winget --accept-package-agreements --accept-source-agreements --silent | Out-Host
    if ($LASTEXITCODE -ne 0) { Write-Warning "winget exited with code $LASTEXITCODE." }
}

# --- log ---------------------------------------------------------------------

$log = Join-Path $root 'build-iot.log'
Start-Transcript -Path $log -Force | Out-Null
try {

# --- clean -------------------------------------------------------------------

# Removes the work directories of nmake (WIN*_RELEASE, WIN*_DEBUG) and dist, without
# the build tools, so it never installs anything.
if ($Clean) {
    foreach ($app in 'prunsrv', 'prunmgr') {
        Get-ChildItem -Path (Join-Path $root "src\native\windows\apps\$app") -Directory -Filter 'WIN*_*' |
            ForEach-Object { Remove-Item -Recurse -Force $_.FullName; Write-Host "Removed $($_.FullName)" }
    }
    $dist = Join-Path $root 'dist'
    if (Test-Path $dist) { Remove-Item -Recurse -Force $dist; Write-Host "Removed $dist" }
    Write-Host 'Cleaned.'
    return
}

# --- tools -------------------------------------------------------------------

# The install functions return nothing: the paths are looked up again afterwards, so no
# installer output can end up in them.
$vsPath = Find-VsInstallation
if (-not $vsPath) {
    Install-BuildTools | Out-Host
    $vsPath = Find-VsInstallation
    if (-not $vsPath) { throw 'The C++ build tools are still missing after the installation.' }
}
$vsDevCmd = Join-Path $vsPath 'Common7\Tools\VsDevCmd.bat'
if (-not (Test-Path $vsDevCmd)) { throw "VsDevCmd.bat not found under $vsPath." }
Write-Host "Visual Studio: $vsPath"

$javaHome = Find-JavaHome
if (-not $javaHome) {
    Install-Jdk | Out-Host
    $javaHome = Find-JavaHome
    if (-not $javaHome) { throw 'No JDK found after the installation.' }
}
Write-Host "JAVA_HOME:     $javaHome"

# --- build -------------------------------------------------------------------

# One build per variant: the plain procrun binaries, or one per product. Icons of a product are
# copied over src\native\windows\resources for its build and restored afterwards. The .res
# files are always rebuilt, nmake does not see a changed icon, and a new .res relinks the exe.
$resources = Join-Path $root 'src\native\windows\resources'
$icons = 'procrunw.ico', 'procrunr.ico', 'procruns.ico'
$variants = @()
if ($Product) {
    foreach ($p in $Product) {
        $def = Import-PowerShellDataFile (Join-Path $products "$p\product.psd1")
        if ($def.Name -notmatch '^[A-Za-z0-9._-]+$') { throw "products\$p\product.psd1: Name '$($def.Name)' is no file name." }
        $variants += @{ Label = $p; Icons = Join-Path $products $p; Name = $def.Name; Dist = Join-Path $root "dist\$p" }
    }
} else {
    $variants += @{ Label = 'procrun'; Icons = $IconDir; Name = $null; Dist = Join-Path $root 'dist' }
}
foreach ($v in $variants) {
    if (-not $v.Icons) { continue }
    foreach ($i in $icons) {
        if (-not (Test-Path (Join-Path $v.Icons $i))) { throw "$i is missing in $($v.Icons)." }
    }
}
$iconBackup = $null
if ($variants | Where-Object { $_.Icons }) {
    $iconBackup = Join-Path ([IO.Path]::GetTempPath()) "procrun-icons-$PID"
    New-Item -ItemType Directory -Force -Path $iconBackup | Out-Null
    foreach ($i in $icons) { Copy-Item (Join-Path $resources $i) $iconBackup }
}

$hostArch = if ([Environment]::Is64BitOperatingSystem) { 'amd64' } else { 'x86' }
$target = 'install'
$results = @()

foreach ($v in $variants) {
    $iconSource = if ($v.Icons) { $v.Icons } else { $iconBackup }
    if ($iconSource) {
        foreach ($i in $icons) { Copy-Item -Force (Join-Path $iconSource $i) $resources }
        Write-Host "`nIcons:         $iconSource"
    }

    foreach ($a in $Arch) {
        $vsArch = @{ x64 = 'amd64'; x86 = 'x86'; arm64 = 'arm64' }[$a]
        $dist = Join-Path $v.Dist $a
        New-Item -ItemType Directory -Force -Path $dist | Out-Null

        foreach ($app in 'prunsrv', 'prunmgr') {
            $dir = Join-Path $root "src\native\windows\apps\$app"
            Get-ChildItem -Path $dir -Recurse -Filter '*.res' | Remove-Item -Force
            Write-Host "`n=== $($v.Label): $app ($a, $target) ==="
            $cmd = "call `"$vsDevCmd`" -no_logo -arch=$vsArch -host_arch=$hostArch && " +
                   "cd /d `"$dir`" && " +
                   "nmake /nologo BUILD_CPU=$a JAVA_HOME=`"$javaHome`" PREFIX=`"$dist`" $target 2>&1"
            # Through Out-Host so the transcript records the compiler output.
            & cmd.exe /d /c $cmd | Out-Host
            if ($LASTEXITCODE -ne 0) { throw "nmake for $app ($a) failed with exit code $LASTEXITCODE." }
        }

        # nmake install puts x64/arm64 binaries into a sub directory (amd64, arm64); flatten it.
        Get-ChildItem -Path $dist -Recurse -Include 'prunsrv.exe', 'prunmgr.exe' |
            Where-Object { $_.DirectoryName -ne $dist } |
            ForEach-Object { Move-Item -Force $_.FullName (Join-Path $dist $_.Name) }
        Get-ChildItem -Path $dist -Directory | Where-Object { $_.Name -in 'amd64', 'arm64' } |
            Remove-Item -Recurse -Force

        # A product's names: prunmgr opens the service named like its own exe without the "w".
        if ($v.Name) {
            Move-Item -Force (Join-Path $dist 'prunsrv.exe') (Join-Path $dist "$($v.Name).exe")
            Move-Item -Force (Join-Path $dist 'prunmgr.exe') (Join-Path $dist "$($v.Name)w.exe")
        }
        $results += $dist
    }
}

Write-Host "`nResult"
foreach ($dist in $results) {
    Get-ChildItem -Path $dist -Filter '*.exe' | ForEach-Object {
        $hash = (Get-FileHash -Algorithm SHA256 $_.FullName).Hash.ToLowerInvariant()
        Write-Host ('{0}  {1}' -f $hash, $_.FullName.Substring($root.Length + 1))
    }
}

} finally {
    if ($iconBackup) {
        foreach ($i in $icons) { Copy-Item -Force (Join-Path $iconBackup $i) $resources }
        Remove-Item -Recurse -Force $iconBackup
    }
    Stop-Transcript | Out-Null
    Write-Host "Log: $log"
}
