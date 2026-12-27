# Use only a fresh Windows hosted runner. Never touch a developer's library.
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
if ($env:GITHUB_ACTIONS -ne 'true' -or $env:RUNNER_ENVIRONMENT -ne 'github-hosted' -or $env:RUNNER_OS -ne 'Windows') {
    throw 'This benchmark requires a disposable GitHub-hosted Windows runner.'
}
$root = Join-Path $env:LOCALAPPDATA 'studio.zhijian.rpdf.desktop'
if (Test-Path $root) { throw 'Expected an unused application data directory' }
$bench = Join-Path $env:RUNNER_TEMP ('RPDF-' + [guid]::NewGuid())
New-Item -ItemType Directory -Path $bench, "$bench/candidate", 'out/memory' -Force | Out-Null
$zip = Join-Path $bench 'baseline.zip'
Invoke-WebRequest -Uri 'https://github.com/yiyabo/RPDF/releases/download/v2.6.2/RPDF-2.6.2-Windows-x64-Portable.zip' -OutFile $zip -MaximumRetryCount 2
if ((Get-FileHash $zip -Algorithm SHA256).Hash -ne '7f46d51c14e444aa02628777b1a4a4e0a73b701df32822fc9b84c81c0be561f4') {
    throw 'Unexpected baseline archive'
}
Expand-Archive $zip "$bench/baseline"
Copy-Item native/target/release/rpdf.exe "$bench/candidate/RPDF.exe"
$index = Join-Path $root 'library.json'
$measurements = [System.Collections.Generic.List[object]]::new()

function Measure-ReaderTree([int]$rootId) {
    # Query the OS counters for every PID in a single snapshot. Sum the private
    # working set, not RSS (which can count the same DLL once per process).
    $all = @(Get-CimInstance -ClassName Win32_PerfRawData_PerfProc_Process -Property IDProcess,CreatingProcessID,Name,WorkingSetPrivate,PrivateBytes)
    $ids = [System.Collections.Generic.HashSet[uint32]]::new()
    [void]$ids.Add($rootId)
    do {
        $old = $ids.Count
        foreach ($row in $all) {
            if ($row.IDProcess -gt 0 -and $ids.Contains($row.CreatingProcessID)) {
                [void]$ids.Add($row.IDProcess)
            }
        }
    } while ($old -lt $ids.Count)
    $processes = @($all | Where-Object { $ids.Contains($_.IDProcess) })
    $app = @($processes | Where-Object IDProcess -eq $rootId)
    $web = @($processes | Where-Object Name -like 'msedgewebview2*')
    if ($app.Count -ne 1 -or !$web.Count -or !$app[0].WorkingSetPrivate) { throw 'Incomplete process tree' }
    $sum = ($processes | Measure-Object WorkingSetPrivate -Sum).Sum
    $committed = ($processes | Measure-Object PrivateBytes -Sum).Sum
    return [ordered]@{
        privateMiB = [math]::Round($sum / 1MB, 2)
        hostMiB = [math]::Round($app[0].WorkingSetPrivate / 1MB, 2)
        webViewMiB = [math]::Round(($web | Measure-Object WorkingSetPrivate -Sum).Sum / 1MB, 2)
        committedMiB = [math]::Round($committed / 1MB, 2)
        processes = $processes.Count
        webViews = $web.Count
    }
}

function Test-Reader([string]$version, [int]$round, [string]$scene) {
    $exe = "$bench/$version/RPDF.exe"
    $params = @{FilePath=$exe; PassThru=$true}
    if ($scene -eq 'reading') { $params.ArgumentList = '"' + (Resolve-Path '../Resources/Sea.pdf').Path + '"' }
    $process = Start-Process @params
    try {
        $deadline = [datetime]::UtcNow.AddSeconds(45)
        do {
            Start-Sleep -Milliseconds 250
            $process.Refresh()
            if ($process.HasExited) { throw 'Application exited early' }
            if ([datetime]::UtcNow -gt $deadline) { throw "Timeout waiting for $version $scene" }
            if (!$process.MainWindowHandle -or !(Test-Path $index)) { continue }
            $state = Get-Content $index -Raw | ConvertFrom-Json
            if ($state.books.Count -ne 3) { throw 'Unexpected fixture library' }
            if ($scene -ne 'reading' -or $state.current -eq $state.books[2].id) { break }
        } while ($true)
        Start-Sleep -Seconds 6
        for ($i=1; $i -le 5; $i++) {
            $values = Measure-ReaderTree $process.Id
            $item = [pscustomobject](@{version=$version;round=$round;scene=$scene;sample=$i} + $values)
            $measurements.Add($item)
            Start-Sleep -Milliseconds 700
        }
        $median = @($measurements | Where-Object { $_.round -eq $round -and $_.version -eq $version -and $_.scene -eq $scene } | Sort-Object privateMiB)[2]
        Write-Host ($median | ConvertTo-Json -Compress)
        $measurements | Export-Csv 'out/memory/samples.csv' -NoTypeInformation
    } finally {
        if (!$process.HasExited) {
            [void]$process.CloseMainWindow()
            if (!$process.WaitForExit(12000)) { throw 'Application did not exit cleanly' }
        }
        Start-Sleep -Milliseconds 1200
    }
}

# Alternate the order. Both versions start with a fresh profile each round.
foreach ($round in 1,2) {
    $order = if ($round -eq 1) { 'baseline','candidate' } else { 'candidate','baseline' }
    foreach ($version in $order) {
        if (Test-Path $root) { throw 'Expected a fresh profile' }
        foreach ($scene in 'first','reopen','reading') {
            Test-Reader $version $round $scene
        }
        Move-Item $root "$bench/$round-$version"
    }
}
if ($measurements.Count -ne 60) { throw 'Incomplete comparison' }
$measurements | ConvertTo-Json | Set-Content out/memory/samples.json
Write-Host "60 process-group readings across two AB/BA rounds"
