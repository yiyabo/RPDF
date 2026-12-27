# This job runs on a brand new disposable machine. The only PDFs are the
# repository's three examples and ten clearly named copies of those examples.
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
if ($env:GITHUB_ACTIONS -ne 'true' -or $env:RUNNER_ENVIRONMENT -ne 'github-hosted' -or $env:RUNNER_OS -ne 'Windows') {
    throw 'Requires a fresh Windows hosted runner'
}
$root = Join-Path $env:LOCALAPPDATA 'studio.zhijian.rpdf.desktop'
$index = Join-Path $root 'library.json'
$prefs = Join-Path $env:LOCALAPPDATA 'RPDF-Native-Preview.ini'
if ((Test-Path $root) -or (Test-Path $prefs)) { throw 'Refusing a non-empty profile' }
New-Item -Type Directory -Path results,build/fixtures -Force | Out-Null
$ten = foreach ($i in 1..10) {
    $name = @('Hills','Space','Sea')[($i-1)%3]
    $dest = "build/fixtures/$i-$name.pdf"
    Copy-Item "build/assets/$name.pdf" $dest
    $dest
}
$rows = [System.Collections.Generic.List[object]]::new()

function Sample-Tree($app,$version,$scene,$round) {
    Start-Sleep -Seconds 4
    for ($sample = 1; $sample -le 5; $sample++) {
        $all = @(Get-CimInstance Win32_PerfRawData_PerfProc_Process -Property IDProcess,CreatingProcessID,Name,WorkingSetPrivate,PrivateBytes)
        $ids = [System.Collections.Generic.HashSet[uint32]]::new()
        $null = $ids.Add($app.Id)
        do {
            $old = $ids.Count
            foreach ($p in $all) {
                if ($p.IDProcess -and $ids.Contains($p.CreatingProcessID)) { $null = $ids.Add($p.IDProcess) }
            }
        } while ($old -lt $ids.Count)
        $tree = @($all | Where-Object { $ids.Contains($_.IDProcess) })
        $web = @($tree | Where-Object Name -like 'msedgewebview2*')
        if ($app.HasExited -or !$tree.Count -or ($version -eq 'native' -and $web.Count) -or ($version -eq 'web' -and !$web.Count)) { throw "Invalid $version process tree" }
        $rows.Add([pscustomobject]@{
            version=$version;scene=$scene;round=$round;sample=$sample
            processes=$tree.Count;webViews=$web.Count
            privateMiB=[math]::Round(($tree | Measure-Object WorkingSetPrivate -Sum).Sum / 1MB,2)
            committedMiB=[math]::Round(($tree | Measure-Object PrivateBytes -Sum).Sum / 1MB,2)
        })
        Start-Sleep -Milliseconds 500
    }
    $rows | Export-Csv results/samples.csv -NoTypeInformation
    $mid = @($rows | Select-Object -Last 5 | Sort-Object privateMiB)[2]
    Write-Host ($mid | ConvertTo-Json -Compress)
}
function Stop-Window($app) {
    if (!$app.HasExited) {
        $null = $app.CloseMainWindow()
        if (!$app.WaitForExit(12000)) { throw 'Window did not exit normally' }
    }
}
function Test-App($version,$scene,$round) {
    $native = $version -eq 'native'
    $exe = if ($native) { 'build/RPDF.Native.exe' } else { 'build/RPDF.exe' }
    $params = @{FilePath=$exe; PassThru=$true}
    if ($scene -eq 'reading') { $params.ArgumentList = 'build/assets/Sea.pdf' }
    if ($scene -eq 'ten') { $params.ArgumentList = $ten }
    $app = Start-Process @params
    try {
        $limit = [datetime]::UtcNow.AddSeconds(30)
        while ($true) {
            Start-Sleep -Milliseconds 250
            $app.Refresh()
            if ($app.HasExited -or [datetime]::UtcNow -gt $limit) { throw "No $scene window. $($app.MainWindowTitle)" }
            if (!$app.MainWindowHandle) { continue }
            if ($native) {
                if ($scene -eq 'reading' -and $app.MainWindowTitle -notlike '*Sea*1/1*1/1)') { continue }
            } else {
                if (!(Test-Path $index)) { continue }
                $state = Get-Content $index -Raw | ConvertFrom-Json
                $count = if ($scene -eq 'large') { 155 } else { 3 }
                if ($state.books.Count -ne $count) { throw 'Expected the three examples' }
                if ($scene -eq 'reading' -and $state.current -ne $state.books[2].id) { continue }
            }
            break
        }
        if ($scene -in 'ui','reopen','ten' -or ($native -and $scene -eq 'large')) {
            python test_ui.py $app.MainWindowHandle $scene
            if ($LASTEXITCODE -ne 0) { throw "$scene checks failed" }
        }
        if ($round) { Sample-Tree $app $version $scene $round }
        if ($native -and $scene -eq 'large') {
            python test_ui.py $app.MainWindowHandle large-check
            if ($LASTEXITCODE -ne 0) { throw 'Large library search did not open item 155' }
        }
        if ($scene -eq 'ui') {
            if ((Get-FileHash $index).Hash -ne $script:hash) { throw 'Preview modified the index' }
            python test_ui.py $app.MainWindowHandle handoff
            if ($LASTEXITCODE -ne 0) { throw 'Cannot start full reader' }
            Start-Sleep 7
            $full = @(Get-Process -Name RPDF -ErrorAction SilentlyContinue)
            if ($full.Count -ne 1 -or !$full[0].MainWindowHandle) { throw 'Full reader was not launched' }
            try {
                $lib = Get-Content $index -Raw | ConvertFrom-Json
                if ($lib.books.Count -ne 3 -or $lib.current -ne $lib.books[2].id) { throw 'Invalid handoff' }
            } finally { Stop-Window $full[0] }
        }
    } finally {
        Stop-Window $app
        Start-Sleep -Milliseconds 800
    }
}

# Warm up the existing full reader and create the shared sample index.
Test-App web home 0
Copy-Item $index build/fixtures/pristine.json
$hash = (Get-FileHash $index).Hash
Test-App native ui 0
Test-App native reopen 0
Move-Item $prefs build/fixtures/preview.ini
python sample_library.py
if ($LASTEXITCODE -ne 0) { throw 'Cannot build example library' }
foreach ($round in 1,2) {
    $order = if ($round -eq 1) { 'web','native' } else { 'native','web' }
    foreach ($version in $order) {
        foreach ($scene in 'home','reading') {
            Copy-Item build/fixtures/pristine.json $index -Force
            Test-App $version $scene $round
        }
        if ($version -eq 'native') { Test-App native ten $round }
        Copy-Item build/fixtures/large.json $index -Force
        Test-App $version large $round
    }
}
if ($rows.Count -ne 70) { throw 'Incomplete samples' }
$rows | ConvertTo-Json | Set-Content results/samples.json
