#requires -Version 5.1
<#+
.SYNOPSIS
  HLL Settings Backup & Video Manager.
.DESCRIPTION
  Creates timestamped backups of Hell Let Loose INI settings, restores a selected
  backup, and disables or restores startup MP4 files without deleting them.
#>

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing

$script:AppName = 'HLL Settings Backup & Video Manager'
$script:ConfigPath = Join-Path $env:LOCALAPPDATA 'HLL\Saved\Config\WindowsNoEditor'
$script:BackupRoot = Join-Path ([Environment]::GetFolderPath('MyDocuments')) 'HLL-Settings-Backups'
$script:MovieRelativePath = 'steamapps\common\Hell Let Loose\HLL\Content\Movies'
$script:LogPath = Join-Path $env:LOCALAPPDATA 'HLL-BackupVideoManager\app.log'

function Write-AppLog {
    param([Parameter(Mandatory)][string]$Message)
    $logDirectory = Split-Path -Parent $script:LogPath
    if (-not (Test-Path -LiteralPath $logDirectory)) {
        New-Item -ItemType Directory -Path $logDirectory -Force | Out-Null
    }
    "{0:u} {1}" -f (Get-Date), $Message | Add-Content -LiteralPath $script:LogPath -Encoding UTF8
}

function Show-Info {
    param([string]$Message, [string]$Title = $script:AppName)
    [void][System.Windows.Forms.MessageBox]::Show($Message, $Title, 'OK', 'Information')
}

function Show-ErrorMessage {
    param([string]$Message, [string]$Title = $script:AppName)
    [void][System.Windows.Forms.MessageBox]::Show($Message, $Title, 'OK', 'Error')
}

function Confirm-Action {
    param([string]$Message, [string]$Title = $script:AppName)
    $result = [System.Windows.Forms.MessageBox]::Show($Message, $Title, 'YesNo', 'Warning')
    return $result -eq [System.Windows.Forms.DialogResult]::Yes
}

function Get-ConfigFiles {
    if (-not (Test-Path -LiteralPath $script:ConfigPath)) {
        throw "Der HLL-Konfigurationsordner wurde nicht gefunden:`n$script:ConfigPath"
    }

    $files = Get-ChildItem -LiteralPath $script:ConfigPath -Filter '*.ini' -File
    if (-not $files) {
        throw "Im HLL-Konfigurationsordner wurden keine INI-Dateien gefunden."
    }
    return $files
}

function New-HllBackup {
    try {
        $files = Get-ConfigFiles
        $timestamp = Get-Date -Format 'yyyy-MM-dd_HH-mm-ss'
        $destination = Join-Path $script:BackupRoot $timestamp
        New-Item -ItemType Directory -Path $destination -Force | Out-Null

        foreach ($file in $files) {
            Copy-Item -LiteralPath $file.FullName -Destination $destination -Force
        }

        $manifest = [ordered]@{
            created_at = (Get-Date).ToString('o')
            source = $script:ConfigPath
            files = @($files.Name)
        }
        $manifest | ConvertTo-Json -Depth 3 | Set-Content -LiteralPath (Join-Path $destination 'backup-manifest.json') -Encoding UTF8

        Write-AppLog "Backup erstellt: $destination"
        Show-Info "Backup erfolgreich erstellt:`n$destination"
    }
    catch {
        Write-AppLog "Backup fehlgeschlagen: $($_.Exception.Message)"
        Show-ErrorMessage $_.Exception.Message
    }
}

function Select-BackupFolder {
    if (-not (Test-Path -LiteralPath $script:BackupRoot)) {
        throw "Es wurde noch kein Backup-Ordner gefunden:`n$script:BackupRoot"
    }

    $dialog = New-Object System.Windows.Forms.FolderBrowserDialog
    $dialog.Description = 'Wähle das HLL-Backup aus, das wiederhergestellt werden soll.'
    $dialog.SelectedPath = $script:BackupRoot
    $dialog.ShowNewFolderButton = $false

    if ($dialog.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) {
        return $dialog.SelectedPath
    }
    return $null
}

function Restore-HllBackup {
    try {
        $selected = Select-BackupFolder
        if (-not $selected) { return }

        $files = Get-ChildItem -LiteralPath $selected -Filter '*.ini' -File
        if (-not $files) {
            throw 'Der ausgewählte Ordner enthält keine INI-Dateien.'
        }

        if (-not (Test-Path -LiteralPath $script:ConfigPath)) {
            New-Item -ItemType Directory -Path $script:ConfigPath -Force | Out-Null
        }

        if (-not (Confirm-Action "Die aktuellen HLL-Einstellungen werden überschrieben.`n`nBackup:`n$selected`n`nFortfahren?")) {
            return
        }

        foreach ($file in $files) {
            Copy-Item -LiteralPath $file.FullName -Destination $script:ConfigPath -Force
        }

        Write-AppLog "Backup wiederhergestellt: $selected"
        Show-Info 'Das Backup wurde erfolgreich wiederhergestellt.'
    }
    catch {
        Write-AppLog "Wiederherstellung fehlgeschlagen: $($_.Exception.Message)"
        Show-ErrorMessage $_.Exception.Message
    }
}

function Find-HllMovieDirectories {
    $results = New-Object System.Collections.Generic.List[string]
    foreach ($drive in [System.IO.DriveInfo]::GetDrives()) {
        if (-not $drive.IsReady -or $drive.DriveType -notin @('Fixed', 'Removable')) { continue }

        $direct = Join-Path $drive.RootDirectory.FullName $script:MovieRelativePath
        if (Test-Path -LiteralPath $direct) {
            $results.Add($direct)
        }

        try {
            Get-ChildItem -LiteralPath $drive.RootDirectory.FullName -Directory -ErrorAction Stop | ForEach-Object {
                $candidate = Join-Path $_.FullName $script:MovieRelativePath
                if (Test-Path -LiteralPath $candidate) {
                    $results.Add($candidate)
                }
            }
        }
        catch {
            Write-AppLog "Laufwerk konnte nicht vollständig durchsucht werden: $($drive.Name)"
        }
    }
    return $results | Select-Object -Unique
}

function Select-MovieDirectory {
    $found = @(Find-HllMovieDirectories)
    if ($found.Count -eq 1) { return $found[0] }

    $dialog = New-Object System.Windows.Forms.FolderBrowserDialog
    $dialog.Description = 'Wähle den Ordner Hell Let Loose\HLL\Content\Movies aus.'
    $dialog.ShowNewFolderButton = $false
    if ($dialog.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) {
        $selected = $dialog.SelectedPath
        if ((Split-Path -Leaf $selected) -ne 'Movies') {
            $candidate = Join-Path $selected $script:MovieRelativePath
            if (Test-Path -LiteralPath $candidate) { return $candidate }
        }
        return $selected
    }
    return $null
}

function Disable-HllMovies {
    try {
        $movieDirectory = Select-MovieDirectory
        if (-not $movieDirectory) { return }
        if (-not (Test-Path -LiteralPath $movieDirectory)) { throw 'Der ausgewählte Movies-Ordner existiert nicht.' }

        $movies = Get-ChildItem -LiteralPath $movieDirectory -Filter '*.mp4' -File
        if (-not $movies) {
            Show-Info 'Es wurden keine aktiven MP4-Introdateien gefunden.'
            return
        }

        if (-not (Confirm-Action "$($movies.Count) MP4-Datei(en) werden durch die Endung .disabled deaktiviert. Es werden keine Dateien gelöscht.`n`nFortfahren?")) { return }

        foreach ($movie in $movies) {
            $target = "$($movie.FullName).disabled"
            if (Test-Path -LiteralPath $target) {
                throw "Zieldatei existiert bereits:`n$target"
            }
            Rename-Item -LiteralPath $movie.FullName -NewName ($movie.Name + '.disabled')
        }

        Write-AppLog "Intro-Videos deaktiviert: $movieDirectory"
        Show-Info "$($movies.Count) Introdatei(en) wurden deaktiviert."
    }
    catch {
        Write-AppLog "Video-Deaktivierung fehlgeschlagen: $($_.Exception.Message)"
        Show-ErrorMessage $_.Exception.Message
    }
}

function Restore-HllMovies {
    try {
        $movieDirectory = Select-MovieDirectory
        if (-not $movieDirectory) { return }
        if (-not (Test-Path -LiteralPath $movieDirectory)) { throw 'Der ausgewählte Movies-Ordner existiert nicht.' }

        $disabled = Get-ChildItem -LiteralPath $movieDirectory -Filter '*.mp4.disabled' -File
        if (-not $disabled) {
            Show-Info 'Es wurden keine deaktivierten Introdateien gefunden.'
            return
        }

        foreach ($file in $disabled) {
            $originalName = $file.Name -replace '\.disabled$', ''
            $target = Join-Path $movieDirectory $originalName
            if (Test-Path -LiteralPath $target) {
                throw "Die Originaldatei existiert bereits:`n$target"
            }
            Rename-Item -LiteralPath $file.FullName -NewName $originalName
        }

        Write-AppLog "Intro-Videos wiederhergestellt: $movieDirectory"
        Show-Info "$($disabled.Count) Introdatei(en) wurden wiederhergestellt."
    }
    catch {
        Write-AppLog "Video-Wiederherstellung fehlgeschlagen: $($_.Exception.Message)"
        Show-ErrorMessage $_.Exception.Message
    }
}

function Open-BackupFolder {
    if (-not (Test-Path -LiteralPath $script:BackupRoot)) {
        New-Item -ItemType Directory -Path $script:BackupRoot -Force | Out-Null
    }
    Start-Process explorer.exe $script:BackupRoot
}

$form = New-Object System.Windows.Forms.Form
$form.Text = "$script:AppName v3.0"
$form.Size = New-Object System.Drawing.Size(560, 400)
$form.StartPosition = 'CenterScreen'
$form.FormBorderStyle = 'FixedDialog'
$form.MaximizeBox = $false

$iconPath = Join-Path $PSScriptRoot 'logo.ico'
if (Test-Path -LiteralPath $iconPath) {
    try { $form.Icon = New-Object System.Drawing.Icon($iconPath) } catch { Write-AppLog 'Logo konnte nicht geladen werden.' }
}

$title = New-Object System.Windows.Forms.Label
$title.Text = 'Hell Let Loose – Einstellungen & Intro-Videos'
$title.Font = New-Object System.Drawing.Font('Segoe UI', 13, [System.Drawing.FontStyle]::Bold)
$title.Location = New-Object System.Drawing.Point(40, 25)
$title.Size = New-Object System.Drawing.Size(480, 35)
$title.TextAlign = 'MiddleCenter'
$form.Controls.Add($title)

$description = New-Object System.Windows.Forms.Label
$description.Text = 'Erstelle datierte Backups, stelle ein ausgewähltes Backup wieder her oder deaktiviere die HLL-Introdateien reversibel.'
$description.Location = New-Object System.Drawing.Point(40, 65)
$description.Size = New-Object System.Drawing.Size(480, 45)
$description.TextAlign = 'MiddleCenter'
$form.Controls.Add($description)

$buttons = @(
    @{ Text = 'Backup erstellen'; X = 55; Y = 125; Action = { New-HllBackup } },
    @{ Text = 'Backup wiederherstellen'; X = 285; Y = 125; Action = { Restore-HllBackup } },
    @{ Text = 'Intro-Videos deaktivieren'; X = 55; Y = 175; Action = { Disable-HllMovies } },
    @{ Text = 'Intro-Videos wiederherstellen'; X = 285; Y = 175; Action = { Restore-HllMovies } },
    @{ Text = 'Backup-Ordner öffnen'; X = 55; Y = 225; Action = { Open-BackupFolder } },
    @{ Text = 'Beenden'; X = 285; Y = 225; Action = { $form.Close() } }
)

foreach ($definition in $buttons) {
    $button = New-Object System.Windows.Forms.Button
    $button.Text = $definition.Text
    $button.Location = New-Object System.Drawing.Point($definition.X, $definition.Y)
    $button.Size = New-Object System.Drawing.Size(220, 36)
    $button.Add_Click($definition.Action)
    $form.Controls.Add($button)
}

$footer = New-Object System.Windows.Forms.LinkLabel
$footer.Text = 'Fw.Schultz · fwschultz.de'
$footer.Location = New-Object System.Drawing.Point(160, 300)
$footer.Size = New-Object System.Drawing.Size(240, 30)
$footer.TextAlign = 'MiddleCenter'
$footer.Add_LinkClicked({ Start-Process 'https://fwschultz.de' })
$form.Controls.Add($footer)

[void]$form.ShowDialog()
