# Windows全体のメモリ上位を、既存のMT5計測とは独立して日別CSVに記録する。
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$OutputDirectory,
    [Parameter(Mandatory)][datetime]$EndAt,
    [ValidateRange(1,1048576)][int]$LowMemoryMB=2048
)
$ErrorActionPreference='Stop'
[System.Threading.Thread]::CurrentThread.CurrentCulture=[Globalization.CultureInfo]::InvariantCulture
if ($EndAt -le [datetime]::Now) { throw 'EndAt must be in the future.' }
$folder=[IO.Directory]::CreateDirectory($OutputDirectory).FullName
$stopPath=Join-Path $folder 'STOP'
$encoding=[Text.UTF8Encoding]::new($false)
$clock=[Diagnostics.Stopwatch]::StartNew()

function Add-MemoryLeaders($buffer,$items,$scope) {
    # 常駐量と専用メモリを別々に順位付けし、両方に入った行は一度だけ出力する。
    $leaders=[ordered]@{}
    foreach ($metric in 'working','private') {
        $rank=0
        foreach ($item in ($items | Sort-Object -Property { $_[$metric] } -Descending | Select-Object -First 10)) {
            $rank++
            $item[$metric+'Rank']=$rank
            $leaders[$item.key]=$item
        }
    }
    foreach ($item in $leaders.Values) {
        $line=$scope,$item.processId,$item.name,$item.instances,$item.workingRank,$item.privateRank,
            [Math]::Round($item.working/1MB,1),[Math]::Round($item.private/1MB,1)
        [void]$buffer.Add(($line -join ','))
    }
}

function Write-MemorySnapshot([datetime]$stamp,[long]$available,[string]$mode) {
    $started=$clock.ElapsedMilliseconds
    $groups=@{}
    $skipped=0
    $rows=foreach ($proc in [Diagnostics.Process]::GetProcesses()) {
        try {
            $id=$proc.Id
            $name=$proc.ProcessName -replace '[,"\r\n]','_' -replace '^[=+@-]','_'
            $working=$proc.WorkingSet64
            $privateBytes=$proc.PrivateMemorySize64
            if (!$groups.ContainsKey($name)) {
                $groups[$name]=@{key=$name;name=$name;instances=0;working=0L;private=0L}
            }
            $group=$groups[$name]
            $group.instances++
            $group.working+=$working
            $group.private+=$privateBytes
            @{key="$id";processId=$id;name=$name;instances=1;working=$working;private=$privateBytes}
        } catch [System.InvalidOperationException],[System.ComponentModel.Win32Exception] {
            $skipped++
        } finally { $proc.Dispose() }
    }
    $lines=[Collections.Generic.List[string]]::new()
    Add-MemoryLeaders $lines $groups.Values 'name'
    Add-MemoryLeaders $lines $rows 'pid'

    $path=Join-Path $folder ("memory-{0:yyyyMMdd}.csv" -f $stamp)
    $buffer=[Text.StringBuilder]::new()
    if (![IO.File]::Exists($path)) {
        [void]$buffer.AppendLine('localTime,availableMB,mode,collectMs,processCount,skipped,scope,pid,name,instances,workingRank,privateRank,workingMB,privateMB')
    }
    $prefix=$stamp.ToString('yyyy-MM-ddTHH:mm:ss.fff'),$available,$mode,($clock.ElapsedMilliseconds-$started),$rows.Count,$skipped -join ','
    foreach ($line in $lines) {
        [void]$buffer.AppendLine("$prefix,$line")
    }
    [IO.File]::AppendAllText($path,$buffer.ToString(),$encoding)
}

$lock=[IO.File]::Open((Join-Path $folder 'memory.lock'),'OpenOrCreate','ReadWrite','None')
$counter=$null
try {
    $counter=[Diagnostics.PerformanceCounter]::new('Memory','Available MBytes','',$true)
    $next=0L
    $fastUntil=0L
    $wasLow=$false
    while ([datetime]::Now -lt $EndAt -and ![IO.File]::Exists($stopPath)) {
        $now=$clock.ElapsedMilliseconds
        $available=[long]$counter.NextValue()
        $low=$available -lt $LowMemoryMB
        if ($low) { $fastUntil=$now+120000 }
        # 閾値を下回った瞬間も採取し、回復後2分まで短い間隔を維持する。
        if ($now -ge $next -or ($low -and !$wasLow)) {
            $mode='normal'
            $next=$now+30000
            if ($now -lt $fastUntil) {
                $mode='recovery'
                if ($low) { $mode='low' }
                $next=$now+5000
            }
            Write-MemorySnapshot ([datetime]::Now) $available $mode
        }
        $wasLow=$low
        Start-Sleep -Milliseconds ([int][Math]::Max(1L,1000L-($clock.ElapsedMilliseconds-$now)))
    }
} catch {
    [IO.File]::AppendAllText((Join-Path $folder 'memory-error.log'),"$(Get-Date -Format o) $_ [line $($_.InvocationInfo.ScriptLineNumber)]"+[Environment]::NewLine,$encoding)
    throw
} finally {
    if ($counter) { $counter.Dispose() }
    $lock.Dispose()
}