# 常駐本体: 聞こえないほど小さく低い音を、選んだスピーカーに流し続ける。
# 15 秒ずつ鳴らし直すので、設定の変更・スピーカーの再接続・既定デバイスの切り替えに自動で追従する。
# スピーカーが見つからない（切れている）あいだは何も鳴らさずに待つ。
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

$stamp = $null; $settings = $null; $pcm = $null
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
