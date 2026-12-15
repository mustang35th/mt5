# MT5のプロセス別負荷とWindowsの待ちを、端末のタイマーと独立した単調時計で記録する。
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$OutputDirectory,
    [ValidateRange(2,1209600)][int]$DurationSeconds=259200,
    [ValidateRange(1,300)][int]$FlushSeconds=60
)
$ErrorActionPreference='Stop'
[System.Threading.Thread]::CurrentThread.CurrentCulture=[Globalization.CultureInfo]::InvariantCulture
$folder=[IO.Directory]::CreateDirectory($OutputDirectory).FullName
$lock=[IO.File]::Open((Join-Path $folder 'recorder.lock'),'OpenOrCreate','ReadWrite','None')
$counters=[ordered]@{}
$pending=@{}
$previous=@{}
$cpuCount=[Environment]::ProcessorCount
$encoding=[Text.UTF8Encoding]::new($false)
$clock=[Diagnostics.Stopwatch]::StartNew()
$stopPath=Join-Path $folder 'STOP'

function Add-SampleCounter([string]$key,[string]$category,[string]$name,[string]$instance='') {
    $counter=[Diagnostics.PerformanceCounter]::new($category,$name,$instance,$true)
    [void]$counter.NextValue()
    $counters[$key]=$counter
}

function Add-SampleRow([string]$file,[string]$header,[string]$line) {
    if (!$pending.ContainsKey($file)) {
        $pending[$file]=[Text.StringBuilder]::new()
        if (![IO.File]::Exists($file)) {
            [void]$pending[$file].AppendLine($header)
        }
    }
    [void]$pending[$file].AppendLine($line)
}

function Write-SampleRows {
    foreach ($file in @($pending.Keys)) {
        [IO.File]::AppendAllText($file,$pending[$file].ToString(),$encoding)
        $pending.Remove($file)
    }
}

try {
    Add-SampleCounter 'cpuPct' 'Processor' '% Processor Time' '_Total'
    Add-SampleCounter 'cpuQueue' 'System' 'Processor Queue Length'
    Add-SampleCounter 'availableMB' 'Memory' 'Available MBytes'
    Add-SampleCounter 'pagesInSec' 'Memory' 'Pages Input/sec'
    for ($i=0;$i -lt $cpuCount;$i++) {
        Add-SampleCounter "core$i" 'Processor' '% Processor Time' "$i"
    }
    foreach ($drive in 'C:','D:') {
        $prefix=$drive.Substring(0,1)
        foreach ($metric in @(@('readBps','Disk Read Bytes/sec'),@('writeBps','Disk Write Bytes/sec'),
                @('readSec','Avg. Disk sec/Read'),@('writeSec','Avg. Disk sec/Write'),
                @('queue','Current Disk Queue Length'),@('idlePct','% Idle Time'))) {
            Add-SampleCounter ($prefix+'_'+$metric[0]) 'LogicalDisk' $metric[1] $drive
        }
    }
    $systemHeader='localTime,elapsedMs,intervalMs,lateMs,missed,mt5Count,collectMs,'+($counters.Keys -join ',')
    $processHeader='localTime,elapsedMs,pid,terminal,cpuPct,workingMB,privateMB'
    # 初回の差分値は約1秒後に採取する。遅延後に過去の標本は作らない。
    $last=$clock.ElapsedMilliseconds
    $next=$last+1000
    $lastFlush=0
    $first=$true
    $deadline=$DurationSeconds*1000L
    while ($clock.ElapsedMilliseconds -lt $deadline -and ![IO.File]::Exists($stopPath)) {
        $sleep=$next-$clock.ElapsedMilliseconds
        if ($sleep -gt 0) { Start-Sleep -Milliseconds ([int]$sleep) }
        $now=$clock.ElapsedMilliseconds
        $stamp=[DateTime]::Now
        $day=$stamp.ToString('yyyyMMdd')
        $local=$stamp.ToString('yyyy-MM-ddTHH:mm:ss.fff')
        $late=[Math]::Max(0L,($now-$next))
        $missed=[long][Math]::Floor($late/1000)
        $next+=1000*($missed+1)
        $values=foreach ($counter in $counters.Values) {
            $counter.NextValue().ToString('0.######')
        }
        $current=@{}
        foreach ($proc in [Diagnostics.Process]::GetProcessesByName('terminal64')) {
            try {
                $id=$proc.Id
                $key="$id-$($proc.StartTime.Ticks)"
                $cpuTime=$proc.TotalProcessorTime.TotalMilliseconds
                $cpu=''
                $label='unknown'
                if ($previous.ContainsKey($key)) {
                    $old=$previous[$key]
                    if ($now -gt $old.time) {
                        $cpu=[Math]::Round(100*($cpuTime-$old.cpu)/($now-$old.time)/$cpuCount,3)
                    }
                    $label=$old.label
                } else {
                    try {
                        $label=([IO.DirectoryInfo]::new([IO.Path]::GetDirectoryName($proc.MainModule.FileName))).Name -replace '[,"\r\n]','_'
                    } catch { $label='unknown' }
                }
                $current[$key]=@{time=$now;cpu=$cpuTime;label=$label}
                $line=$local,$now,$id,$label,$cpu,[Math]::Round($proc.WorkingSet64/1MB,1),[Math]::Round($proc.PrivateMemorySize64/1MB,1) -join ','
                Add-SampleRow (Join-Path $folder "mt5-$day.csv") $processHeader $line
            } catch [System.InvalidOperationException],[System.ComponentModel.Win32Exception] {
                # 標本取得中に終了したプロセスは次回の一覧で再確認する。
                continue
            } finally { $proc.Dispose() }
        }
        $previous=$current
        $line=(@($local,$now,($now-$last),$late,$missed,$current.Count,($clock.ElapsedMilliseconds-$now))+$values) -join ','
        Add-SampleRow (Join-Path $folder "windows-$day.csv") $systemHeader $line
        $last=$now
        if ($first -or $now-$lastFlush -ge 1000*$FlushSeconds) {
            Write-SampleRows
            $lastFlush=$now
            $first=$false
        }
    }
} catch {
    [IO.File]::AppendAllText((Join-Path $folder 'recorder-error.log'),"$(Get-Date -Format o) $_ [line $($_.InvocationInfo.ScriptLineNumber)]"+[Environment]::NewLine,$encoding)
    throw
} finally {
    try { Write-SampleRows } finally {
        foreach ($counter in $counters.Values) { $counter.Dispose() }
        $lock.Dispose()
    }
}
