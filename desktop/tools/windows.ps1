$ErrorActionPreference = 'Stop'
New-Item -ItemType Directory -Force out, out/portable | Out-Null
Copy-Item native/target/release/rpdf.exe out/portable/RPDF.exe
Copy-Item dist/notices.txt out/portable/NOTICES.txt
Copy-Item ../LICENSE out/portable/LICENSE
Compress-Archive -Path out/portable/* -DestinationPath out/RPDF-2.6.0-preview.1-Windows-x64-Portable.zip -Force
$builder = Join-Path ([Environment]::GetFolderPath('ProgramFilesX86')) 'NSIS\makensis.exe'
if (!(Test-Path $builder)) {
    choco install nsis -y --no-progress
    if ($LASTEXITCODE -ne 0) { throw 'Missing NSIS' }
}
& $builder /V2 tools/setup.nsi
if ($LASTEXITCODE -ne 0) { throw 'NSIS failed' }
if ($env:GITHUB_ACTIONS -eq 'true') {
    $install = Start-Process -FilePath (Resolve-Path out/*-Setup.exe) -ArgumentList '/S' -Wait -PassThru
    $path = Join-Path $env:LOCALAPPDATA 'Programs\RPDF'
    if ($install.ExitCode -ne 0 -or (Get-FileHash "$path\RPDF.exe").Hash -ne (Get-FileHash out/portable/RPDF.exe).Hash) { throw 'Installation failed' }
    $app = Start-Process "$path\RPDF.exe" -PassThru
    Start-Sleep -Seconds 6
    $app.Refresh()
    if ($app.HasExited -or $app.MainWindowHandle -eq 0) { throw 'Installed app did not open a window' }
    Write-Output "Installed RPDF window: $($app.MainWindowTitle)"
    python tools/window-check.py "$($app.MainWindowHandle)"
    if ($LASTEXITCODE -ne 0) { throw 'Window check failed' }
    $null = $app.CloseMainWindow()
    if (!$app.WaitForExit(12000)) { Stop-Process -Id $app.Id }
    Start-Process "$path\Uninstall.exe" -ArgumentList '/S' -Wait
}
