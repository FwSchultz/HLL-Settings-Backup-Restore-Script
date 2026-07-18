#requires -Version 5.1
param(
    [string]$OutputDirectory = (Join-Path $PSScriptRoot 'dist')
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

if (-not (Get-Module -ListAvailable -Name ps2exe)) {
    throw "Das Modul ps2exe fehlt. Installiere es mit: Install-Module ps2exe -Scope CurrentUser"
}

New-Item -ItemType Directory -Path $OutputDirectory -Force | Out-Null
$inputFile = Join-Path $PSScriptRoot 'HLL_BackupVideoManager.ps1'
$outputFile = Join-Path $OutputDirectory 'HLL-Settings-Backup-Video-Manager.exe'
$iconFile = Join-Path $PSScriptRoot 'logo.ico'

Invoke-ps2exe -InputFile $inputFile -OutputFile $outputFile -IconFile $iconFile -NoConsole -Title 'HLL Settings Backup & Video Manager' -Product 'HLL Settings Backup & Video Manager' -Version '3.0.0.0'
Write-Host "EXE erstellt: $outputFile"
