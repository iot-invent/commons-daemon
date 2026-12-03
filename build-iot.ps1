# SPDX-License-Identifier: Apache-2.0
#
# Builds prunsrv.exe and prunmgr.exe of the IoT Invent fork (branch "iot").
# Installs the Visual C++ Build Tools and a JDK with winget when they are missing.
#
#   .\build-iot.ps1                 # x64
#   .\build-iot.ps1 -Arch arm64
#   .\build-iot.ps1 -Clean
#   .\build-iot.ps1 -NoInstall      # fail instead of installing missing tools
#
# Output: dist\<arch>\prunsrv.exe, dist\<arch>\prunmgr.exe, log in build-iot.log

[CmdletBinding()]
param(
    [ValidateSet('x64', 'x86', 'arm64')]
    [string] $Arch = 'x64',
    [switch] $Clean,
    [switch] $NoInstall
)

$ErrorActionPreference = 'Stop'
$root = $PSScriptRoot
$vcComponent = 'Microsoft.VisualStudio.Component.VC.Tools.x86.x64'
$vcArmComponent = 'Microsoft.VisualStudio.Component.VC.Tools.ARM64'
$buildToolsId = 'Microsoft.VisualStudio.BuildTools'
$jdkId = 'EclipseAdoptium.Temurin.25.JDK'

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
    if ($Arch -eq 'arm64') { $required += $vcArmComponent }
    $path = & $vswhere -latest -products * -requires $required -property installationPath
    if ($LASTEXITCODE -ne 0 -or -not $path) { return $null }
    return ($path | Select-Object -First 1)
}

function Install-BuildTools {
    if ($NoInstall) { throw "No Visual Studio with $vcComponent found." }
    Test-Winget
    Write-Host "Installing $buildToolsId with the C++ build tools workload ..."
    $add = '--add Microsoft.VisualStudio.Workload.VCTools --includeRecommended'
    if ($Arch -eq 'arm64') { $add += " --add $vcArmComponent" }
    $vswhere = Get-VsWhere
    $existing = $null
    if ($vswhere) {
        $existing = & $vswhere -latest -products Microsoft.VisualStudio.Product.BuildTools -property installationPath
    }
    if ($existing) {
        # Build Tools are there, only the workload is missing: modify the installation.
        $installer = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio\Installer\setup.exe'
        $setupArgs = "modify --installPath `"$existing`" $add --quiet --wait --norestart"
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

$vsArch = @{ x64 = 'amd64'; x86 = 'x86'; arm64 = 'arm64' }[$Arch]
$hostArch = if ([Environment]::Is64BitOperatingSystem) { 'amd64' } else { 'x86' }
$dist = Join-Path $root "dist\$Arch"
New-Item -ItemType Directory -Force -Path $dist | Out-Null

foreach ($app in 'prunsrv', 'prunmgr') {
    $dir = Join-Path $root "src\native\windows\apps\$app"
    $target = if ($Clean) { 'clean' } else { 'install' }
    Write-Host "`n=== $app ($Arch, $target) ==="
    $cmd = "call `"$vsDevCmd`" -no_logo -arch=$vsArch -host_arch=$hostArch && " +
           "cd /d `"$dir`" && " +
           "nmake /nologo BUILD_CPU=$Arch JAVA_HOME=`"$javaHome`" PREFIX=`"$dist`" $target 2>&1"
    # Through Out-Host so the transcript records the compiler output.
    & cmd.exe /d /c $cmd | Out-Host
    if ($LASTEXITCODE -ne 0) { throw "nmake for $app failed with exit code $LASTEXITCODE." }
}

if ($Clean) {
    Remove-Item -Recurse -Force $dist -ErrorAction SilentlyContinue
    Write-Host 'Cleaned.'
    return
}

# nmake install puts x64/arm64 binaries into a sub directory (amd64, arm64); flatten it.
Get-ChildItem -Path $dist -Recurse -Include 'prunsrv.exe', 'prunmgr.exe' |
    Where-Object { $_.DirectoryName -ne $dist } |
    ForEach-Object { Move-Item -Force $_.FullName (Join-Path $dist $_.Name) }

Write-Host "`nResult in $dist"
Get-ChildItem -Path $dist -Filter '*.exe' | ForEach-Object {
    $hash = (Get-FileHash -Algorithm SHA256 $_.FullName).Hash.ToLowerInvariant()
    '{0}  {1}' -f $hash, $_.Name
}

} finally {
    Stop-Transcript | Out-Null
    Write-Host "Log: $log"
}
