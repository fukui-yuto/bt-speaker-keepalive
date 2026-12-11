# PC の省電力対策（管理者として実行される作業用スクリプト。直接は common.ps1 の Invoke-PowerSettings から呼ぶ）
#   Apply : Bluetooth アダプター（と USB ルートハブ）の「電源をオフにできる」を OFF、USB のセレクティブ サスペンドを無効。
#           変更前の値を StatePath に控える（すでに控えがあれば上書きしない）
#   Revert: 控えた値に戻して控えを消す。控えが無ければ Windows の既定（ON / 有効）に戻す
# 管理者の別アカウントで UAC を通すと %LOCALAPPDATA% が変わるので、控えと記録の場所は引数で受け取る。
param(
    [ValidateSet('Apply', 'Revert')][string]$Action = 'Apply',
    [Parameter(Mandatory)][string]$StatePath,
    [Parameter(Mandatory)][string]$LogPath
)
$ErrorActionPreference = 'Stop'
$argState = $StatePath; $argLog = $LogPath
. (Join-Path $PSScriptRoot 'common.ps1')
# common.ps1 が同じ名前の変数を上書きするので、引数の値に戻す
$StatePath = $argState; $LogPath = $argLog

function Log([string]$m) {
    try { Add-Content -Path $LogPath -Value ('{0:yyyy-MM-dd HH:mm:ss} [省電力] {1}' -f (Get-Date), $m) -Encoding UTF8 } catch { }
}

try {
    $targets = Get-PowerTargets
    $schemes = Get-PowerSchemes   # 電源プランを切り替えても効くよう、全プランに反映する
    if ($Action -eq 'Apply') {
        if (-not (Test-Path -LiteralPath $StatePath)) {
            $stateDir = Split-Path $StatePath -Parent
            if (-not (Test-Path -LiteralPath $stateDir)) { New-Item -ItemType Directory -Path $stateDir -Force | Out-Null }
            Write-JsonFile $StatePath ([pscustomobject]@{
                devices = @($targets | ForEach-Object { [pscustomobject]@{ InstanceName = $_.InstanceName; Enable = [bool]$_.Enable } })
                usb = @($schemes | ForEach-Object { $v = Get-UsbSuspendValues $_; [pscustomobject]@{ scheme = $_; ac = $v[0]; dc = $v[1] } })
            })
        }
        foreach ($t in $targets) { Set-CimInstance -InputObject $t -Property @{ Enable = $false } }
        foreach ($s in $schemes) {
            powercfg /setacvalueindex $s $UsbSubGroup $UsbSuspendKey 0 | Out-Null
            powercfg /setdcvalueindex $s $UsbSubGroup $UsbSuspendKey 0 | Out-Null
        }
        powercfg /setactive SCHEME_CURRENT | Out-Null
        Log "適用しました（アダプター等 $($targets.Count) 件、電源プラン $($schemes.Count) 件で USB サスペンド無効）"
    } else {
        $orig = $null
        if (Test-Path -LiteralPath $StatePath) { $orig = Get-Content -LiteralPath $StatePath -Raw -Encoding UTF8 | ConvertFrom-Json }
        foreach ($t in $targets) {
            $want = $true
            if ($orig) {
                $o = @($orig.devices) | Where-Object { $_.InstanceName -eq $t.InstanceName } | Select-Object -First 1
                if ($o) { $want = [bool]$o.Enable }
            }
            Set-CimInstance -InputObject $t -Property @{ Enable = $want }
        }
        foreach ($s in $schemes) {
            $ac = 1; $dc = 1   # 控えが無ければ Windows の既定（有効）
            if ($orig) {
                $o = @($orig.usb) | Where-Object { $_.scheme -eq $s } | Select-Object -First 1
                if ($o -and $null -ne $o.ac) { $ac = [int]$o.ac }
                if ($o -and $null -ne $o.dc) { $dc = [int]$o.dc }
            }
            powercfg /setacvalueindex $s $UsbSubGroup $UsbSuspendKey $ac | Out-Null
            powercfg /setdcvalueindex $s $UsbSubGroup $UsbSuspendKey $dc | Out-Null
        }
        powercfg /setactive SCHEME_CURRENT | Out-Null
        if (Test-Path -LiteralPath $StatePath) { Remove-Item -LiteralPath $StatePath -Force }
        Log "元に戻しました（アダプター等 $($targets.Count) 件、電源プラン $($schemes.Count) 件）"
    }
    exit 0
} catch {
    Log "失敗しました: $($_.Exception.Message)"
    exit 1
}
