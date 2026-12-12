# Sample a running Clock Phase process. Open the desired face before starting.
param(
    [Parameter(Mandatory)][string]$Serial,
    [ValidateRange(10,86400)][int]$Seconds = 60,
    [string]$Adb = 'adb'
)
$ErrorActionPreference = 'Stop'
$pkg = 'org.openclock.openclock'
function Read-Shell([string[]]$Arguments) {
    $response = & $Adb -s $Serial shell @Arguments
    if ($LASTEXITCODE -ne 0) { throw "ADB failed while reading $($Arguments[0])." }
    return $response
}
function Read-Sample {
    $appPid = (Read-Shell @('pidof','-s',$pkg)).Trim()
    if ($appPid -notmatch '^\d+$') { throw 'Open Clock Phase first.' }
    $stat, $uptime = Read-Shell @('cat',"/proc/$appPid/stat",'/proc/uptime')
    $fields = $stat.Substring($stat.LastIndexOf(')') + 2) -split '\s+'
    $mem = (Read-Shell @('dumpsys','meminfo',$appPid)) -join "`n"
    if ($mem -notmatch 'TOTAL PSS:\s*([\d,]+)') { throw 'Android did not report total PSS.' }
    [pscustomobject]@{
        Pid = $appPid
        Ticks = [long]$fields[11] + [long]$fields[12]
        Uptime = [double]::Parse(($uptime -split ' ')[0],[cultureinfo]::InvariantCulture)
        PssKiB = [long]($Matches[1] -replace ',','')
    }
}
function Read-Battery {
    $report = (Read-Shell @('dumpsys','battery')) -join "`n"
    if ($report -match '(?im)^\s*(AC|USB|Wireless|Dock) powered:\s*true' -or
        $report -notmatch '(?im)^\s*Charge counter:\s*(\d+)') { return }
    if ([long]$Matches[1] -gt 0) { return [long]$Matches[1] }
}
$hz = [int](Read-Shell @('getconf','CLK_TCK'))
$emulated = (Read-Shell @('getprop','ro.kernel.qemu')) -eq '1'
$before = Read-Battery
$first = Read-Sample
$last = $first
$pss = @($first.PssKiB)
$allUnplugged = $null -ne $before
do {
    $wait = [math]::Min(10,[math]::Max(1,[math]::Ceiling($Seconds - ($last.Uptime - $first.Uptime))))
    Start-Sleep -Seconds $wait
    $last = Read-Sample
    if ($last.Pid -ne $first.Pid) { throw 'The app restarted during sampling.' }
    $pss += $last.PssKiB
    $after = Read-Battery
    $allUnplugged = $allUnplugged -and ($null -ne $after)
} while ($last.Uptime - $first.Uptime -lt $Seconds)
$elapsed = $last.Uptime - $first.Uptime
$range = $pss | Measure-Object -Minimum -Maximum
[pscustomobject]@{
    Device = $Serial
    Seconds = [math]::Round($elapsed,1)
    MeanCpuPercentOfOneCore = [math]::Round(100 * ($last.Ticks - $first.Ticks) / $hz / $elapsed,2)
    PssMinMiB = [math]::Round($range.Minimum / 1024,1)
    PssMaxMiB = [math]::Round($range.Maximum / 1024,1)
    PssEndMiB = [math]::Round($last.PssKiB / 1024,1)
    MemorySamples = $pss.Count
    WholeDeviceDischargeMah = if (!$emulated -and $allUnplugged -and $before -gt $after) {
        ($before - $after) / 1000
    }
}
