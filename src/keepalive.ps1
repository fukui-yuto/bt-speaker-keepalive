# 常駐本体: 聞こえないほど小さく低い音を、選んだスピーカーに流し続ける。
# 15 秒ずつ鳴らし直すので、設定の変更・スピーカーの再接続・既定デバイスの切り替えに自動で追従する。
# スピーカーが見つからない（切れている）あいだは、PC 側からつなぎ直しを頼みながら待つ。
# つながって一定時間（既定 11.5 時間）たったら、スピーカー側の時間切れより先にこちらからつなぎ直す。
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'common.ps1')

# 二重起動しない
$mutex = New-Object System.Threading.Mutex($false, "Local\$AppName")
if (-not $mutex.WaitOne(0)) { exit 0 }

function Set-Status([string]$State, [string]$Device, [string]$Message) {
    try {
        Write-JsonFile $StatusPath ([pscustomobject]@{
            state = $State; device = $Device; message = $Message
            updated = (Get-Date).ToString('o'); pid = $PID
        })
    } catch { }
}

$problem = ''
function Report-Problem([string]$Text) {
    # 同じ内容を何度も記録しない
    if ($Text -ne $script:problem) { Write-AppLog $Text; $script:problem = $Text }
}

Import-WaveOut
Write-AppLog "開始しました（バージョン $AppVersion）"

# Bluetooth のつなぎ直し（Windows の「接続」ボタンと同じ）。既定デバイス指定のときは相手が決まらないのでしない
function Request-Connect([string]$Name, [bool]$Connect) {
    if (-not $Name) { return 'no device' }
    try { return [BtkReconnect]::Send($Name, $Connect) } catch { return $_.Exception.Message }
}

$stamp = $null; $settings = $null; $pcm = $null
$connectedSince = $null   # 今のつながりが始まった時刻
$lastReconnect = [datetime]::MinValue
while ($true) {
    try {
        $now = if (Test-Path $SettingsPath) { (Get-Item $SettingsPath).LastWriteTimeUtc.Ticks } else { 0 }
        if ($now -ne $stamp) {
            $settings = Read-Settings
            $pcm = [BtkWaveOut]::MakeSine($settings.freqHz, (Get-Amplitude $settings), $SampleRate, $ChunkSeconds, 0)
            $stamp = $now
            Write-AppLog ("設定: 出力先={0} 強さ={1} 周波数={2}Hz" -f (Get-DeviceLabel $settings.deviceName), $Levels[$settings.level].Label, $settings.freqHz)
        }
        $label = Get-DeviceLabel $settings.deviceName
        $dev = [BtkWaveOut]::FindDevice($settings.deviceName)
        if ($dev -eq [BtkWaveOut]::NotFound) {
            Set-Status 'waiting' $label 'スピーカーが見つかりません'
            Report-Problem "「$label」が見つからないので待っています（電源が切れているか、Bluetooth がつながっていません）"
            $connectedSince = $null
            # スピーカーの電源が入っていれば、これでつながり直る（切れていれば何も起きない）
            if (((Get-Date) - $lastReconnect).TotalSeconds -ge $ReconnectSeconds) {
                [void](Request-Connect $settings.deviceName $true)
                $lastReconnect = Get-Date
            }
            Start-Sleep -Seconds 5
            continue
        }
        if (-not $connectedSince) { $connectedSince = Get-Date }

        # スピーカー側の時間切れで切られる前に、こちらからつなぎ直して数え直させる
        if ($settings.refreshHours -gt 0 -and $settings.deviceName -and
            ((Get-Date) - $connectedSince).TotalHours -ge $settings.refreshHours) {
            $r1 = Request-Connect $settings.deviceName $false
            Start-Sleep -Seconds 3
            $r2 = Request-Connect $settings.deviceName $true
            $connectedSince = Get-Date
            $lastReconnect = Get-Date
            Write-AppLog ("{0} 時間たったので、時間切れで切られる前につなぎ直しました（切断: {1} / 接続: {2}）" -f $settings.refreshHours, $r1, $r2)
            Start-Sleep -Seconds 5
            continue
        }
        Set-Status 'playing' $label ''
        $r = [BtkWaveOut]::Play($dev, $pcm, $SampleRate, ($ChunkSeconds + 10) * 1000)
        if ($r -eq 'ok') {
            if ($problem) { Write-AppLog "「$label」への送信を再開しました"; $problem = '' }
        } else {
            Set-Status 'error' $label $r
            Report-Problem "「$label」に音を送れませんでした: $r"
            Start-Sleep -Seconds 5
        }
    } catch {
        Set-Status 'error' '' $_.Exception.Message
        Report-Problem "エラー: $($_.Exception.Message)"
        Start-Sleep -Seconds 10
    }
}
