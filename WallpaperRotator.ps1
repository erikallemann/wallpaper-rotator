[CmdletBinding()]
param(
    [Parameter()]
    [string] $ConfigPath = (Join-Path $PSScriptRoot 'config.json'),

    [Parameter()]
    [switch] $Once
)

Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'

if (-not ('WallpaperRotator.NativeMethods' -as [type])) {
    Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
using System.Text;

namespace WallpaperRotator
{
    public static class NativeMethods
    {
        [DllImport("user32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
        [return: MarshalAs(UnmanagedType.Bool)]
        public static extern bool SystemParametersInfo(
            uint action,
            uint parameter,
            string value,
            uint flags);

        [DllImport("user32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
        [return: MarshalAs(UnmanagedType.Bool)]
        public static extern bool SystemParametersInfo(
            uint action,
            uint parameter,
            StringBuilder value,
            uint flags);
    }
}
'@
}

$SPI_SETDESKWALLPAPER = [uint32] 0x0014
$SPI_GETDESKWALLPAPER = [uint32] 0x0073
$SPIF_UPDATEINIFILE = [uint32] 0x0001
$SPIF_SENDWININICHANGE = [uint32] 0x0002
$script:ReportedErrors = @{}

function Expand-ConfiguredPath {
    param(
        [Parameter(Mandatory = $true)] [string] $Path,
        [Parameter(Mandatory = $true)] [string] $BaseDirectory
    )

    $expanded = [Environment]::ExpandEnvironmentVariables($Path)
    if (-not [IO.Path]::IsPathRooted($expanded)) {
        $expanded = Join-Path $BaseDirectory $expanded
    }
    return [IO.Path]::GetFullPath($expanded)
}

function Get-ConfigValue {
    param(
        [Parameter(Mandatory = $true)] [object] $Config,
        [Parameter(Mandatory = $true)] [string] $Name,
        $Default = $null
    )

    $property = $Config.PSObject.Properties[$Name]
    if ($null -eq $property -or $null -eq $property.Value) {
        return $Default
    }
    return $property.Value
}

function Write-UsefulError {
    param(
        [Parameter(Mandatory = $true)] [string] $Key,
        [Parameter(Mandatory = $true)] [string] $Message,
        [Parameter(Mandatory = $true)] [string] $LogPath
    )

    if ($script:ReportedErrors.ContainsKey($Key)) {
        return
    }

    $script:ReportedErrors[$Key] = $true
    $line = '{0:u} {1}' -f [DateTime]::Now, $Message
    try {
        $parent = Split-Path -Parent $LogPath
        if ($parent -and -not (Test-Path -LiteralPath $parent -PathType Container)) {
            New-Item -ItemType Directory -Path $parent -Force | Out-Null
        }
        Add-Content -LiteralPath $LogPath -Value $line -Encoding UTF8
    }
    catch {
        [Console]::Error.WriteLine($line)
    }
}

function Clear-ReportedError {
    param([Parameter(Mandatory = $true)] [string] $Key)
    [void] $script:ReportedErrors.Remove($Key)
}

function Get-CurrentWallpaper {
    $buffer = New-Object Text.StringBuilder 32768
    $ok = [WallpaperRotator.NativeMethods]::SystemParametersInfo(
        $SPI_GETDESKWALLPAPER,
        [uint32] $buffer.Capacity,
        $buffer,
        [uint32] 0)

    if (-not $ok) {
        $code = [Runtime.InteropServices.Marshal]::GetLastWin32Error()
        throw "SystemParametersInfo(SPI_GETDESKWALLPAPER) failed (Win32 error $code)."
    }
    return $buffer.ToString()
}

function Set-StaticWallpaper {
    param([Parameter(Mandatory = $true)] [string] $ImagePath)

    if (-not (Test-Path -LiteralPath $ImagePath -PathType Leaf)) {
        throw "Image no longer exists: $ImagePath"
    }

    $ok = [WallpaperRotator.NativeMethods]::SystemParametersInfo(
        $SPI_SETDESKWALLPAPER,
        [uint32] 0,
        $ImagePath,
        ($SPIF_UPDATEINIFILE -bor $SPIF_SENDWININICHANGE))

    if (-not $ok) {
        $code = [Runtime.InteropServices.Marshal]::GetLastWin32Error()
        throw "Windows rejected the wallpaper '$ImagePath' (Win32 error $code)."
    }
}

function Get-CandidateImages {
    param(
        [Parameter(Mandatory = $true)] [string] $ImageFolder,
        [Parameter(Mandatory = $true)] [bool] $IncludeSubfolders
    )

    if (-not (Test-Path -LiteralPath $ImageFolder -PathType Container)) {
        throw "Image folder does not exist: $ImageFolder"
    }

    $parameters = @{
        LiteralPath = $ImageFolder
        File = $true
        ErrorAction = 'SilentlyContinue'
    }
    if ($IncludeSubfolders) {
        $parameters.Recurse = $true
    }

    $extensions = @('.jpg', '.jpeg', '.png', '.webp')
    return @(Get-ChildItem @parameters |
        Where-Object { $extensions -contains $_.Extension.ToLowerInvariant() } |
        ForEach-Object { $_.FullName } |
        Sort-Object -Unique)
}

function Select-RandomImages {
    param(
        [Parameter(Mandatory = $true)] [string[]] $Images,
        [AllowNull()] [string] $PreviousImage
    )

    $choices = @($Images)
    if ($choices.Count -gt 1 -and $PreviousImage) {
        $withoutPrevious = @($choices | Where-Object {
            -not [string]::Equals($_, $PreviousImage, [StringComparison]::OrdinalIgnoreCase)
        })
        if ($withoutPrevious.Count -gt 0) {
            $choices = $withoutPrevious
        }
    }

    return @($choices | Get-Random -Count $choices.Count)
}

function Read-State {
    param([Parameter(Mandatory = $true)] [string] $StatePath)
    if (-not (Test-Path -LiteralPath $StatePath -PathType Leaf)) {
        return $null
    }
    try {
        return (Get-Content -LiteralPath $StatePath -Raw | ConvertFrom-Json)
    }
    catch {
        return $null
    }
}

function Save-State {
    param(
        [Parameter(Mandatory = $true)] [string] $StatePath,
        [Parameter(Mandatory = $true)] [string] $CurrentImage
    )

    $parent = Split-Path -Parent $StatePath
    if (-not (Test-Path -LiteralPath $parent -PathType Container)) {
        New-Item -ItemType Directory -Path $parent -Force | Out-Null
    }
    @{ CurrentImage = $CurrentImage } |
        ConvertTo-Json |
        Set-Content -LiteralPath $StatePath -Encoding UTF8
}

try {
    $resolvedConfig = (Resolve-Path -LiteralPath $ConfigPath).Path
    $configDirectory = Split-Path -Parent $resolvedConfig
    $config = Get-Content -LiteralPath $resolvedConfig -Raw | ConvertFrom-Json

    $configuredImageFolder = Get-ConfigValue -Config $config -Name 'ImageFolder'
    if (-not $configuredImageFolder) {
        throw "The config must contain ImageFolder."
    }

    $imageFolder = Expand-ConfiguredPath -Path ([string] $configuredImageFolder) -BaseDirectory $configDirectory
    $intervalMinutes = [double] (Get-ConfigValue -Config $config -Name 'IntervalMinutes' -Default 15.0)
    $desktopCheckSeconds = [int] (Get-ConfigValue -Config $config -Name 'DesktopCheckSeconds' -Default 2)
    $includeSubfolders = [bool] (Get-ConfigValue -Config $config -Name 'IncludeSubfolders' -Default $false)

    if ($intervalMinutes -le 0) { throw 'IntervalMinutes must be greater than zero.' }
    if ($desktopCheckSeconds -lt 1) { throw 'DesktopCheckSeconds must be at least 1.' }

    $dataDirectory = Join-Path $env:LOCALAPPDATA 'WallpaperRotator'
    $statePath = Join-Path $dataDirectory 'state.json'
    $configuredErrorLogPath = Get-ConfigValue -Config $config -Name 'ErrorLogPath'
    $logPath = if ($configuredErrorLogPath) {
        Expand-ConfiguredPath -Path ([string] $configuredErrorLogPath) -BaseDirectory $configDirectory
    } else {
        Join-Path $dataDirectory 'errors.log'
    }
}
catch {
    [Console]::Error.WriteLine("Wallpaper Rotator configuration error: $($_.Exception.Message)")
    exit 1
}

$savedState = Read-State -StatePath $statePath
$savedImage = if ($null -ne $savedState) { Get-ConfigValue -Config $savedState -Name 'CurrentImage' } else { $null }
$lastImage = if ($savedImage) { [string] $savedImage } else { $null }
$desiredImage = $null
$nextRotation = [DateTime]::UtcNow

while ($true) {
    $now = [DateTime]::UtcNow

    if (-not $desiredImage -or -not (Test-Path -LiteralPath $desiredImage -PathType Leaf) -or $now -ge $nextRotation) {
        try {
            $images = @(Get-CandidateImages -ImageFolder $imageFolder -IncludeSubfolders $includeSubfolders)
            Clear-ReportedError -Key 'folder'
            if ($images.Count -eq 0) {
                throw "No supported images were found in: $imageFolder"
            }

            $setSuccessfully = $false
            foreach ($candidate in @(Select-RandomImages -Images $images -PreviousImage $lastImage)) {
                try {
                    Set-StaticWallpaper -ImagePath $candidate
                    $desiredImage = $candidate
                    $lastImage = $candidate
                    Save-State -StatePath $statePath -CurrentImage $candidate
                    Clear-ReportedError -Key "image:$candidate"
                    $setSuccessfully = $true
                    break
                }
                catch {
                    Write-UsefulError -Key "image:$candidate" -Message $_.Exception.Message -LogPath $logPath
                }
            }

            if (-not $setSuccessfully) {
                throw 'Windows could not use any of the candidate images.'
            }

            $nextRotation = $now.AddMinutes($intervalMinutes)
            Clear-ReportedError -Key 'rotation'
        }
        catch {
            $desiredImage = $null
            Write-UsefulError -Key 'rotation' -Message $_.Exception.Message -LogPath $logPath
            if ($Once) { exit 1 }
            $nextRotation = $now.AddSeconds([Math]::Min(60, $intervalMinutes * 60))
        }

        if ($Once) { exit 0 }
    }
    elseif ($desiredImage) {
        try {
            $currentImage = Get-CurrentWallpaper
            if (-not [string]::Equals($currentImage, $desiredImage, [StringComparison]::OrdinalIgnoreCase)) {
                Set-StaticWallpaper -ImagePath $desiredImage
            }
            Clear-ReportedError -Key 'desktop-sync'
        }
        catch {
            Write-UsefulError -Key 'desktop-sync' -Message $_.Exception.Message -LogPath $logPath
        }
    }

    Start-Sleep -Seconds $desktopCheckSeconds
}
