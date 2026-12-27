# 動作確認（導入はしない）。一時フォルダを BTKA_HOME にして部品を確かめる。失敗があれば終了コード 1。
$ErrorActionPreference = 'Stop'
$src = Join-Path (Split-Path $PSScriptRoot -Parent) 'src'
$env:BTKA_HOME = Join-Path $env:TEMP ("btka-test-" + [guid]::NewGuid().ToString('N').Substring(0, 8))
$fail = 0
function Check([string]$Name, [scriptblock]$Test) {
    try {
        $r = & $Test
        if ($r -eq $false) { throw 'false' }
        Write-Host "OK   $Name"
    } catch {
        Write-Host "FAIL $Name : $($_.Exception.Message)" -ForegroundColor Red
        $script:fail++
    }
}

Check '全 .ps1 の構文と BOM' {
    foreach ($f in Get-ChildItem (Split-Path $PSScriptRoot -Parent) -Recurse -Filter *.ps1) {
        $e = $null
        [void][Management.Automation.Language.Parser]::ParseFile($f.FullName, [ref]$null, [ref]$e)
        if ($e.Count) { throw "$($f.Name): $($e[0].Message)" }
        $b = [IO.File]::ReadAllBytes($f.FullName)
        if (-not ($b[0] -eq 0xEF -and $b[1] -eq 0xBB -and $b[2] -eq 0xBF)) { throw "$($f.Name) に BOM がない" }
    }
}
Check '.cmd/.vbs/.cs が ASCII のみ' {
    foreach ($f in Get-ChildItem (Split-Path $PSScriptRoot -Parent) -Recurse -Include *.cmd, *.vbs, *.cs) {
        if ([IO.File]::ReadAllBytes($f.FullName) | Where-Object { $_ -gt 127 }) { throw "$($f.Name) に非 ASCII" }
    }
}

. (Join-Path $src 'common.ps1')
Check 'WaveOut.cs のコンパイル' { Import-WaveOut; [bool]('BtkWaveOut' -as [type]) }
Check '再生デバイスの列挙' { $n = [BtkWaveOut]::GetDeviceNames(); Write-Host "     デバイス: $($n -join ' / ')"; $n.Count -ge 0 }
Check '空の名前は既定デバイス' { [BtkWaveOut]::FindDevice('') -eq -1 }
Check '無い名前は NotFound' { [BtkWaveOut]::FindDevice('no-such-device-xyz') -eq -2 }
Check '正弦波の長さ' { ([BtkWaveOut]::MakeSine(20, 100, 44100, 1.0, 0)).Length -eq 88200 }
Check '正弦波の振幅' {
    $p = [BtkWaveOut]::MakeSine(20, 100, 44100, 1.0, 0)
    $max = 0; for ($i = 0; $i -lt $p.Length; $i += 2) { $v = [BitConverter]::ToInt16($p, $i); if ([Math]::Abs($v) -gt $max) { $max = [Math]::Abs($v) } }
    $max -eq 100
}
Check '無音を既定デバイスで 0.3 秒再生' {
    $r = [BtkWaveOut]::Play(-1, [BtkWaveOut]::MakeSine(20, 0, 44100, 0.3, 0), 44100, 5000)
    if ($r -ne 'ok') { throw $r }
}
Check '設定の既定値' { $s = Read-Settings; $s.level -eq 'normal' -and $s.deviceName -eq '' -and $s.freqHz -eq 20 }
Check '設定の保存と読み込み' {
    Save-Settings ([pscustomobject]@{ deviceName = 'テスト (E-350BS)'; level = 'strong'; freqHz = 20 })
    $s = Read-Settings; $s.deviceName -eq 'テスト (E-350BS)' -and (Get-Amplitude $s) -eq 400
}
Check '壊れた設定は既定値' { Set-Content $SettingsPath '{ broken' -Encoding UTF8; (Read-Settings).level -eq 'normal' }
Check '不正な強さは標準' { Set-Content $SettingsPath '{"level":"huge"}' -Encoding UTF8; (Read-Settings).level -eq 'normal' }
Check 'つなぎ直しの間隔の既定値' { Remove-Item $SettingsPath -ErrorAction SilentlyContinue; (Read-Settings).refreshHours -eq 11.5 }
Check 'つなぎ直しの間隔（0 は無効、範囲外は既定）' {
    Set-Content $SettingsPath '{"refreshHours":0}' -Encoding UTF8; $a = (Read-Settings).refreshHours
    Set-Content $SettingsPath '{"refreshHours":100}' -Encoding UTF8; $b = (Read-Settings).refreshHours
    $a -eq 0 -and $b -eq 11.5
}
Check 'BtReconnect.cs のコンパイル' { [bool]('BtkReconnect' -as [type]) }
Check '再生エンドポイントの列挙' { $e = [BtkReconnect]::ListEndpoints(); Write-Host "     エンドポイント: $($e.Count) 件"; $e.Count -ge 0 }
Check '無い名前のつなぎ直しは失敗を返す' { [BtkReconnect]::Send('no-such-device-xyz', $true) -eq 'endpoint not found' }
Check '記録の書き込み' { Write-AppLog 'テスト'; (Get-LastLogLine) -like '*テスト' }
Check '省電力の状態を読める' { $st = Get-PowerStatus; Write-Host "     省電力: $st"; $st -in 'applied', 'partial', 'none' }
Check 'USB サスペンド値を読める' { $v = Get-UsbSuspendValues; $null -ne $v[0] -and $null -ne $v[1] }
Check '出力デバイス一覧（Bluetooth 判定つき）' {
    $d = @(Get-OutputDevices); Write-Host "     Bluetooth: $(@($d | Where-Object IsBluetooth | ForEach-Object Name) -join ' / ')"; $true
}

Remove-Item $env:BTKA_HOME -Recurse -Force -ErrorAction SilentlyContinue
Write-Host ''
if ($fail) { Write-Host "失敗 $fail 件" -ForegroundColor Red; exit 1 } else { Write-Host 'すべて OK'; exit 0 }
