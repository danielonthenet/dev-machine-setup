# Find personal notes for this PC model, kept outside the public repo.
#
# Notes live in Google Drive for Desktop, one folder per PC model:
#   My Drive\Dev-Configs\Personal\machines\<model>\README.md
# <model> is the PC model in lowercase with dashes, e.g. "Contoso Book 15" is
# contoso-book-15. An optional diagnose.ps1 in the same folder is a health check.
# Without a Drive copy, the gitignored .personal\machines\<model> is used.
#
# Usage:
#   .\machine_notes.ps1             Show where the notes are
#   .\machine_notes.ps1 -Open       Open the notes
#   .\machine_notes.ps1 -Diagnose   Run the machine's own health check
#   .\machine_notes.ps1 -Slug name  Use another model's folder
#   .\machine_notes.ps1 -NotesRoot path
#       Use a custom "machines" folder (or set DEV_MACHINE_NOTES_ROOT)

param(
    [switch]$Open,
    [switch]$Diagnose,
    [string]$Slug,
    [string]$NotesRoot = $env:DEV_MACHINE_NOTES_ROOT
)

$DRIVE_SUBPATH = "Dev-Configs\Personal\machines"
$LOCAL_ROOT = Join-Path (Split-Path $PSScriptRoot -Parent) ".personal\machines"

function Get-MachineSlug {
    $model = (Get-CimInstance Win32_ComputerSystem).Model
    return ("$model".ToLowerInvariant() -replace '[^a-z0-9]+', '-').Trim('-')
}

# Drive's "My Drive" is a virtual drive letter (streaming) or a folder (mirroring).
function Get-DriveNotesRoot {
    $bases = @([IO.DriveInfo]::GetDrives() | Where-Object { $_.IsReady } | ForEach-Object { Join-Path $_.Name "My Drive" })
    $bases += Join-Path $env:USERPROFILE "My Drive"
    $bases += Join-Path $env:USERPROFILE "Google Drive\My Drive"
    return @($bases | ForEach-Object { Join-Path $_ $DRIVE_SUBPATH } | Where-Object { Test-Path -LiteralPath $_ })
}

function Test-NotesFolder([string]$Root) {
    return Test-Path -LiteralPath (Join-Path (Join-Path $Root $Slug) "README.md")
}

if ($MyInvocation.InvocationName -eq '.') { return }

if (-not $Slug) { $Slug = Get-MachineSlug }
if ($Slug -notmatch '^[a-z0-9][a-z0-9-]*$') {
    Write-Host "ERROR: '$Slug' is not a valid folder name; pass one with -Slug" -ForegroundColor Red
    exit 1
}

$localExists = Test-NotesFolder $LOCAL_ROOT
if ($NotesRoot) {
    $roots = @($NotesRoot | Where-Object { Test-NotesFolder $_ })
    $source = "custom folder"
} else {
    $roots = @(Get-DriveNotesRoot | Where-Object { Test-NotesFolder $_ })
    $source = "Google Drive"
}

if ($roots.Count -gt 1) {
    Write-Host "ERROR: Notes for '$Slug' found in several places; choose one with -NotesRoot:" -ForegroundColor Red
    $roots | ForEach-Object { Write-Host "  $_" }
    exit 1
}
if ($roots.Count -eq 1) {
    $folder = Join-Path $roots[0] $Slug
    if ($localExists -and $source -eq "Google Drive") {
        Write-Host "WARNING: A local copy also exists and is being ignored: $(Join-Path $LOCAL_ROOT $Slug)" -ForegroundColor Yellow
    }
} elseif ($NotesRoot) {
    Write-Host "ERROR: No notes for '$Slug' in $NotesRoot" -ForegroundColor Red
    exit 1
} elseif ($localExists) {
    $folder = Join-Path $LOCAL_ROOT $Slug
    $source = "local copy"
    Write-Host "WARNING: Not found in Google Drive (not installed, not signed in, or not copied yet). Using the local copy, which may be out of date and is not backed up." -ForegroundColor Yellow
} else {
    Write-Host "No notes found for this PC model ('$Slug')." -ForegroundColor Yellow
    Write-Host "Expected: My Drive\$DRIVE_SUBPATH\$Slug\README.md in Google Drive, or $(Join-Path $LOCAL_ROOT $Slug)"
    exit 1
}

Write-Host "Model:  $Slug"
Write-Host "Source: $source"
Write-Host "Notes:  $(Join-Path $folder 'README.md')"

if ($Open) { Invoke-Item -LiteralPath (Join-Path $folder "README.md") }
if ($Diagnose) {
    $check = Join-Path $folder "diagnose.ps1"
    if (-not (Test-Path -LiteralPath $check)) {
        Write-Host "ERROR: No diagnose.ps1 in $folder" -ForegroundColor Red
        exit 1
    }
    Write-Host ""
    & $check
}
