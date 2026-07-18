$ErrorActionPreference = "Stop"

$projectDir = Split-Path -Parent $PSScriptRoot
$publishDir = Join-Path $projectDir "publish"

dotnet publish (Join-Path $projectDir "ReadingGlow.Windows.csproj") `
    -c Release `
    -r win-x64 `
    --self-contained true `
    -o $publishDir

Write-Host "Reading Glow Windows 已构建：$publishDir\ReadingGlow.Windows.exe"
