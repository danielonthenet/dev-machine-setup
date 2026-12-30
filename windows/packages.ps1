# Windows Package Lists for Development Machine Setup
# PowerShell module for managing Windows application installations via Chocolatey and winget

# =============================================================================
# HELPER FUNCTIONS
# =============================================================================

# Apps that can be installed in ways winget does not list under their package ID
$WINGET_ALT_DETECTION = @{
    "Microsoft.PowerToys" = { Test-Path "$env:LOCALAPPDATA\PowerToys\PowerToys.exe" }  # per-user install
    "GIMP.GIMP" = { [bool](Get-AppxPackage -Name "GIMP.*") }                           # Microsoft Store install
}

# Never upgraded automatically: the first four would close the running shell or
# Kinto (which runs on AutoHotkey), and Helm majors can break existing charts.
$WINGET_MANUAL_UPGRADE = @(
    "Git.Git",
    "Microsoft.PowerShell",
    "Microsoft.WindowsTerminal",
    "AutoHotkey.AutoHotkey",
    "Helm.Helm"
)

# winget exit codes
$WINGET_NO_UPGRADE = -1978335189         # 0x8A15002B: already up to date
$WINGET_USER_SCOPE_AS_ADMIN = -1978335107 # 0x8A15007D: per-user package, elevated shell

# Function to check if a winget package is installed
function Test-WingetPackageInstalled {
    param([string]$PackageId)
    # Use the exit code: matching the output as a regex breaks on IDs like Notepad++
    winget list --id $PackageId -e --accept-source-agreements --disable-interactivity *> $null
    if ($LASTEXITCODE -eq 0) { return $true }
    if ($WINGET_ALT_DETECTION.ContainsKey($PackageId)) { return [bool](& $WINGET_ALT_DETECTION[$PackageId]) }
    return $false
}

# Function to check if a chocolatey package is installed
function Test-ChocoPackageInstalled {
    param([string]$PackageName)
    # Chocolatey 2 lists local packages only and rejects --local-only
    $result = choco list $PackageName --exact --limit-output 2>$null
    return [bool]($result | Where-Object { $_ -like "$PackageName|*" })
}

# Install winget packages, or upgrade the ones already installed
function Install-WingetPackages {
    param([string[]]$Packages)
    $wingetArgs = @("-e", "--silent", "--accept-source-agreements", "--accept-package-agreements", "--disable-interactivity")
    foreach ($package in $Packages) {
        if (-not (Test-WingetPackageInstalled $package)) {
            Write-Host "Installing $package via winget..." -ForegroundColor Yellow
            winget install --id $package @wingetArgs | Out-Host
            if ($LASTEXITCODE -eq 0) {
                Write-Host "SUCCESS: $package installed" -ForegroundColor Green
            } else {
                Write-Host "ERROR: Failed to install $package (winget exit code $LASTEXITCODE)" -ForegroundColor Red
            }
        } elseif ($WINGET_MANUAL_UPGRADE -contains $package) {
            Write-Host "$package is installed; upgrade it yourself with: winget upgrade --id $package" -ForegroundColor Yellow
        } else {
            Write-Host "$package is installed, checking for upgrades..." -ForegroundColor Yellow
            winget upgrade --id $package @wingetArgs | Out-Host
            switch ($LASTEXITCODE) {
                0 { Write-Host "SUCCESS: $package upgraded" -ForegroundColor Green }
                $WINGET_NO_UPGRADE { Write-Host "$package is up to date" -ForegroundColor Green }
                $WINGET_USER_SCOPE_AS_ADMIN {
                    Write-Host "NOTICE: $package is a per-user install. From a non-admin terminal run: winget upgrade --id $package" -ForegroundColor Yellow
                }
                default { Write-Host "WARNING: Could not upgrade $package (winget exit code $LASTEXITCODE)" -ForegroundColor Yellow }
            }
        }
    }
}

# Install chocolatey packages, or upgrade the ones already installed
function Install-ChocoPackages {
    param([string[]]$Packages)
    foreach ($package in $Packages) {
        # "choco upgrade" also installs packages that are missing
        Write-Host "Installing or upgrading $package via chocolatey..." -ForegroundColor Yellow
        choco upgrade $package -y --no-progress --ignore-checksums | Out-Host
        if ($LASTEXITCODE -eq 0) {
            Write-Host "SUCCESS: $package is installed and up to date" -ForegroundColor Green
        } else {
            Write-Host "ERROR: Failed to install or upgrade $package (choco exit code $LASTEXITCODE)" -ForegroundColor Red
        }
    }
}

# =============================================================================
# WINGET PACKAGES (preferred when available)
# =============================================================================

# Essential packages via winget
$WINGET_ESSENTIAL = @(
    "7zip.7zip",
    "Google.Chrome", 
    "Microsoft.WindowsTerminal",
    "Microsoft.PowerShell",
    "Notepad++.Notepad++",
    "Joplin.Joplin",
    "Google.GoogleDrive",
    "Anthropic.Claude"
)

# Development tools via winget
$WINGET_DEV = @(
    "Microsoft.VisualStudioCode",
    "OpenJS.NodeJS.LTS",
    "Python.Python.3.12",
    "GoLang.Go",
    "RedHat.Podman-Desktop",
    "Bruno.Bruno",
    "GitHub.GitHubDesktop",
    "PuTTY.PuTTY",
    "Microsoft.OpenSSH.Preview",
    "Headlamp.Headlamp",
    "Freelensapp.Freelens"
)

# Communication and productivity apps via winget
$WINGET_COMM = @(
    "SlackTechnologies.Slack",
    "Zoom.Zoom",
    "Microsoft.Teams",
    "TheDocumentFoundation.LibreOffice",
    "PDFgear.PDFgear"
)

# Media applications via winget
$WINGET_MEDIA = @(
    "VideoLAN.VLC",
    "Audacity.Audacity", 
    "GIMP.GIMP",
    "HandBrake.HandBrake",
    "OBSProject.OBSStudio",
    "DuongDieuPhap.ImageGlass",
    "th-ch.YouTubeMusic",
    "calibre.calibre"
)

# Utility applications via winget
$WINGET_UTILITY = @(
    "Microsoft.Sysinternals.ProcessMonitor",
    "WinDirStat.WinDirStat",
    "Microsoft.PowerToys",
    "voidtools.Everything",
    "AutoHotkey.AutoHotkey",
    "Greenshot.Greenshot",
    "WiresharkFoundation.Wireshark",
    "KeePassXCTeam.KeePassXC"
)

# Cloud CLI tools via winget
$WINGET_CLOUD = @(
    "Amazon.AWSCLI",
    "Microsoft.AzureCLI",
    "Hashicorp.Terraform",
    "Kubernetes.kubectl",
    "Helm.Helm"
)

# Database tools via winget
$WINGET_DATABASE = @(
    "PostgreSQL.PostgreSQL.18"
)

# =============================================================================
# CHOCOLATEY PACKAGES (fallback for packages not available on winget)
# =============================================================================

# Essential packages via chocolatey (fallbacks)
$CHOCO_ESSENTIAL = @(
)

# Development tools via chocolatey (fallbacks)
$CHOCO_DEV = @(
    "curl",
    "wget"
)

# Communication apps via chocolatey (fallbacks)  
$CHOCO_COMM = @(
    # Most comm apps are available on winget now
)

# Media applications via chocolatey (fallbacks)
$CHOCO_MEDIA = @(
    # Most media apps are available on winget now
)

# Utility applications via chocolatey (fallbacks)
$CHOCO_UTILITY = @(
)

# Cloud CLI tools via chocolatey (fallbacks)
$CHOCO_CLOUD = @(
    # Most cloud tools are available on winget now
)

# Modern CLI tools (via winget and chocolatey)
$CLI_TOOLS_WINGET = @{
    "bat" = "sharkdp.bat"
    "ripgrep" = "BurntSushi.ripgrep.MSVC"
    "fd" = "sharkdp.fd"
    "fzf" = "junegunn.fzf"
    "jq" = "jqlang.jq"
}

$CLI_TOOLS_CHOCO = @(
    "yq",
    "httpie"
)

# Function to install essential packages
function Install-EssentialPackages {
    Write-Host "Installing essential packages..." -ForegroundColor Cyan
    # Git for Windows first (includes Git Credential Manager)
    Install-WingetPackages (@("Git.Git") + $WINGET_ESSENTIAL)
    Install-ChocoPackages $CHOCO_ESSENTIAL
}

# Function to install development packages
function Install-DevPackages {
    Write-Host "Installing development packages..." -ForegroundColor Cyan
    Install-WingetPackages $WINGET_DEV
    Install-ChocoPackages $CHOCO_DEV
}

# Function to install communication packages
function Install-CommPackages {
    Write-Host "Installing communication packages..." -ForegroundColor Cyan
    Install-WingetPackages $WINGET_COMM
    Install-ChocoPackages $CHOCO_COMM
}

# Function to install media packages
function Install-MediaPackages {
    Write-Host "Installing media packages..." -ForegroundColor Cyan
    Install-WingetPackages $WINGET_MEDIA
    Install-ChocoPackages $CHOCO_MEDIA
}

# Function to install utility packages
function Install-UtilityPackages {
    Write-Host "Installing utility packages..." -ForegroundColor Cyan
    Install-WingetPackages $WINGET_UTILITY
    Install-ChocoPackages $CHOCO_UTILITY
}

# Function to install cloud packages
function Install-CloudPackages {
    Write-Host "Installing cloud CLI tools..." -ForegroundColor Cyan
    Install-WingetPackages $WINGET_CLOUD
    Install-ChocoPackages $CHOCO_CLOUD
}

# Function to install database packages
function Install-DatabasePackages {
    Write-Host "Installing database tools..." -ForegroundColor Cyan
    Install-WingetPackages $WINGET_DATABASE
}

# Function to install modern CLI tools
function Install-CLITools {
    Write-Host "Installing modern CLI tools..." -ForegroundColor Cyan
    Install-WingetPackages @($CLI_TOOLS_WINGET.Values)
    Install-ChocoPackages $CLI_TOOLS_CHOCO
}

# Function for interactive package selection
function Install-InteractivePackages {
    Write-Host "[INFO] Install-InteractivePackages function loaded and called." -ForegroundColor Green
    Write-Host ""
    Write-Host "Package Installation Options:" -ForegroundColor Yellow
    Write-Host "1) Essential only (terminal, browser, editor)"
    Write-Host "2) Development setup (includes dev tools)" 
    Write-Host "3) Full productivity (includes communication apps)"
    Write-Host "4) Everything (includes media and utilities)"
    Write-Host "5) Custom selection"
    Write-Host ""
    
    $choice = Read-Host "Choose installation type [1-5]"
    
    switch ($choice) {
        "1" {
            Install-EssentialPackages
        }
        "2" {
            Install-EssentialPackages
            Install-DevPackages
            Install-DatabasePackages
            Install-CLITools
        }
        "3" {
            Install-EssentialPackages
            Install-DevPackages
            Install-DatabasePackages
            Install-CommPackages
            Install-CLITools
        }
        "4" {
            Install-EssentialPackages
            Install-DevPackages
            Install-DatabasePackages
            Install-CommPackages
            Install-MediaPackages
            Install-UtilityPackages
            Install-CloudPackages
            Install-CLITools
        }
        "5" {
            Write-Host "Custom package selection:" -ForegroundColor Yellow
            $installEssential = Read-Host "Install essential packages? (Y/n)"
            if ($installEssential -ne "n") { Install-EssentialPackages }

            $installDev = Read-Host "Install development packages? (Y/n)"
            if ($installDev -ne "n") { Install-DevPackages }

            $installDatabase = Read-Host "Install database tools (PostgreSQL)? (Y/n)"
            if ($installDatabase -ne "n") { Install-DatabasePackages }

            $installComm = Read-Host "Install communication packages? (y/N)"
            if ($installComm -eq "y") { Install-CommPackages }

            $installMedia = Read-Host "Install media packages? (y/N)"
            if ($installMedia -eq "y") { Install-MediaPackages }

            $installUtility = Read-Host "Install utility packages? (y/N)"
            if ($installUtility -eq "y") { Install-UtilityPackages }

            $installCloud = Read-Host "Install cloud CLI tools? (y/N)"
            if ($installCloud -eq "y") { Install-CloudPackages }

            $installCLI = Read-Host "Install modern CLI tools? (Y/n)"
            if ($installCLI -ne "n") { Install-CLITools }
        }
        default {
            Write-Host "Installing essentials only..." -ForegroundColor Yellow
            Install-EssentialPackages
        }
    }
}

# Export functions for use in main setup script
