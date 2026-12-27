# 共通の名前・場所・関数。ほかのスクリプトから「. common.ps1」で読み込む。
# 文字コード: BOM 付き UTF-8（Windows PowerShell 5.1 が日本語を正しく読むため）

$AppVersion  = '1.1.0'
$AppName     = 'BtSpeakerKeepAlive'
$DisplayName = 'スピーカーつなぎっぱなし'
$TaskName    = 'BtSpeakerKeepAlive'

# 導入先（テスト時は環境変数 BTKA_HOME で差し替えられる）
$InstallRoot = if ($env:BTKA_HOME) { $env:BTKA_HOME } else { Join-Path $env:LOCALAPPDATA $AppName }
$AppDir         = Join-Path $InstallRoot 'app'
$SettingsPath   = Join-Path $InstallRoot 'settings.json'
$StatusPath     = Join-Path $InstallRoot 'status.json'
$LogPath        = Join-Path $InstallRoot 'keepalive.log'
$PowerStatePath = Join-Path $InstallRoot 'power-original.json'

$PowerShellExe = Join-Path $env:WINDIR 'System32\WindowsPowerShell\v1.0\powershell.exe'
$WScriptExe    = Join-Path $env:WINDIR 'System32\wscript.exe'
$IconSource    = Join-Path $env:WINDIR 'System32\SndVol.exe'

$UninstallKey  = "HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\$AppName"
$ShortcutName  = "$DisplayName.lnk"
$StartMenuLink = Join-Path ([Environment]::GetFolderPath('Programs')) $ShortcutName
$DesktopLink   = Join-Path ([Environment]::GetFolderPath('Desktop')) $ShortcutName

# 強さの段階（振幅: 0〜32767。100 で約 -50dBFS）
$Levels = [ordered]@{
    weak   = @{ Label = '弱';   Amplitude = 30 }
    normal = @{ Label = '標準'; Amplitude = 100 }
    strong = @{ Label = '強';   Amplitude = 400 }
    max    = @{ Label = '最強'; Amplitude = 1500 }
}

$SampleRate   = 44100
$ChunkSeconds = 15   # 1 回に流す長さ。設定の変更はこの間隔で反映される

# スピーカーによっては、つながってから一定時間（E-350BS は約 12 時間）で自分から切れる。
# その少し前にこちらからつなぎ直して、スピーカー側の時間を数え直させる。
$DefaultRefreshHours = 11.5
# 切れているあいだ、PC 側からつなぎ直しを頼む間隔（秒）
$ReconnectSeconds = 30

# USB のセレクティブ サスペンド（電源オプションの GUID）
$UsbSubGroup   = '2a737441-1930-4402-8d77-b2bebba308a3'
$UsbSuspendKey = '48e6b7a6-50f5-4782-a5d4-53bb8f07e226'

function Write-AppLog([string]$Message) {
    try {
        if (-not (Test-Path $InstallRoot)) { New-Item -ItemType Directory -Path $InstallRoot -Force | Out-Null }
        if ((Test-Path $LogPath) -and (Get-Item $LogPath).Length -gt 512KB) {
            Move-Item $LogPath "$LogPath.old" -Force
        }
        Add-Content -Path $LogPath -Value ('{0:yyyy-MM-dd HH:mm:ss} {1}' -f (Get-Date), $Message) -Encoding UTF8
    } catch { }
}

function Get-LastLogLine {
    if (-not (Test-Path $LogPath)) { return '' }
    try { return (Get-Content $LogPath -Tail 1 -Encoding UTF8) } catch { return '' }
}

function Read-Settings {
    $s = [pscustomobject]@{ deviceName = ''; level = 'normal'; freqHz = 20; refreshHours = $DefaultRefreshHours }
    if (Test-Path $SettingsPath) {
        try {
            $j = Get-Content $SettingsPath -Raw -Encoding UTF8 | ConvertFrom-Json
            if ($null -ne $j.deviceName) { $s.deviceName = [string]$j.deviceName }
            if ($j.level -and $Levels.Contains([string]$j.level)) { $s.level = [string]$j.level }
            if ($j.freqHz -and [double]$j.freqHz -ge 5 -and [double]$j.freqHz -le 20000) { $s.freqHz = [double]$j.freqHz }
            # 0 = 定期のつなぎ直しをしない。1〜48 時間で指定できる
            if ($null -ne $j.refreshHours -and ([double]$j.refreshHours -eq 0 -or ([double]$j.refreshHours -ge 1 -and [double]$j.refreshHours -le 48))) { $s.refreshHours = [double]$j.refreshHours }
        } catch {
            Write-AppLog "設定ファイルが読めないので既定値で動きます: $($_.Exception.Message)"
        }
    }
    return $s
}

function Save-Settings($Settings) {
    if (-not (Test-Path $InstallRoot)) { New-Item -ItemType Directory -Path $InstallRoot -Force | Out-Null }
    $tmp = "$SettingsPath.tmp"
    $Settings | ConvertTo-Json | Set-Content -Path $tmp -Encoding UTF8
    Move-Item $tmp $SettingsPath -Force
}

function Get-Amplitude($Settings) { return [int]$Levels[$Settings.level].Amplitude }

function Get-DeviceLabel([string]$DeviceName) {
    if ([string]::IsNullOrEmpty($DeviceName)) { return '既定の再生デバイス' }
    return $DeviceName
}

function Import-WaveOut {
    if (-not ('BtkWaveOut' -as [type])) {
        Add-Type -Path (Join-Path $PSScriptRoot 'WaveOut.cs')
    }
    if (-not ('BtkReconnect' -as [type])) {
        Add-Type -Path (Join-Path $PSScriptRoot 'BtReconnect.cs')
    }
}

# 常駐プロセス（keepalive.ps1 を動かしている powershell.exe）
function Get-KeepAliveProcess {
    $pattern = '*' + [Management.Automation.WildcardPattern]::Escape((Join-Path $AppDir 'keepalive.ps1')) + '*'
    @(Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" -ErrorAction SilentlyContinue |
        Where-Object { $_.CommandLine -like $pattern })
}

function Stop-KeepAlive {
    Stop-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue
    foreach ($p in Get-KeepAliveProcess) { Stop-Process -Id $p.ProcessId -Force -ErrorAction SilentlyContinue }
}

function Get-KeepAliveTask { Get-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue }

# 窓なしで PowerShell スクリプトを起動する（run-hidden.vbs 経由）
function Start-Hidden([string]$Script, [switch]$Sta) {
    $vbs = Join-Path $AppDir 'run-hidden.vbs'
    # 注意: PowerShell は変数名の大文字小文字を区別しないので、$Sta と別の名前にする
    $staArg = if ($Sta) { ' -STA' } else { '' }
    Start-Process -FilePath $WScriptExe -WorkingDirectory $env:TEMP `
        -ArgumentList "//B //Nologo `"$vbs`" `"$PowerShellExe`" -NoProfile -ExecutionPolicy Bypass$staArg -File `"$Script`""
}

# 常駐を開始する。自動開始が無効（タスクが Disabled）でも動かせるよう、そのときは直接起動する
function Start-KeepAlive {
    $task = Get-KeepAliveTask
    if ($task -and $task.State -ne 'Disabled') { Start-ScheduledTask -TaskName $TaskName }
    else { Start-Hidden (Join-Path $AppDir 'keepalive.ps1') }
}

# 開いている設定画面のプロセス
function Get-PanelProcess {
    $pattern = '*' + [Management.Automation.WildcardPattern]::Escape((Join-Path $AppDir 'control-panel.ps1')) + '*'
    @(Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" -ErrorAction SilentlyContinue |
        Where-Object { $_.CommandLine -like $pattern -and $_.ProcessId -ne $PID })
}

# 読み途中で壊れないよう、一時ファイルに書いてから置き換える
function Write-JsonFile([string]$Path, $Object) {
    $tmp = "$Path.tmp"
    $Object | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $tmp -Encoding UTF8
    Move-Item -LiteralPath $tmp -Destination $Path -Force
}

# 前面に出るメッセージ（窓なしのプロセスから出しても後ろに隠れない）
function Show-TopMessage([string]$Text, [string]$Buttons = 'OK', [string]$Icon = 'Information') {
    Add-Type -AssemblyName System.Windows.Forms, System.Drawing
    $owner = New-Object System.Windows.Forms.Form
    $owner.TopMost = $true; $owner.ShowInTaskbar = $false
    $owner.StartPosition = 'CenterScreen'; $owner.Size = New-Object System.Drawing.Size(1, 1)
    $owner.Opacity = 0
    $owner.Show(); $owner.Activate()
    try { return [System.Windows.Forms.MessageBox]::Show($owner, $Text, $DisplayName, $Buttons, $Icon) }
    finally { $owner.Close(); $owner.Dispose() }
}

# 接続中の Bluetooth 音声機器の名前（例: E-350BS）
function Get-BluetoothAudioNames {
    @(Get-PnpDevice -Class MEDIA -PresentOnly -ErrorAction SilentlyContinue |
        Where-Object { $_.InstanceId -like 'BTHENUM\{0000110B*' } |
        ForEach-Object { $_.FriendlyName } | Where-Object { $_ })
}

# 再生デバイスの一覧。IsBluetooth は名前に Bluetooth 機器名を含むか
function Get-OutputDevices {
    Import-WaveOut
    $bt = Get-BluetoothAudioNames
    foreach ($name in [BtkWaveOut]::GetDeviceNames()) {
        $isBt = $false
        $short = $name.TrimEnd()
        foreach ($b in $bt) {
            # 名前に [ ] が入っても誤判定しないよう、ワイルドカードではなく文字列で比べる
            if ($name.IndexOf($b, [StringComparison]::OrdinalIgnoreCase) -ge 0 -or
                ($short.Length -gt 0 -and $b.StartsWith($short, [StringComparison]::OrdinalIgnoreCase))) { $isBt = $true }
        }
        [pscustomobject]@{ Name = $name; IsBluetooth = $isBt }
    }
}

# ---- PC の省電力対策 ----

# 対象: Bluetooth アダプター本体と、それが USB なら USB ルートハブ
function Get-PowerTargets {
    $radios = @(Get-PnpDevice -Class Bluetooth -PresentOnly -ErrorAction SilentlyContinue |
        Where-Object { $_.InstanceId -match '^(USB|PCI)\\' })
    $ids = @($radios | ForEach-Object { $_.InstanceId })
    if ($radios | Where-Object { $_.InstanceId -like 'USB\*' }) {
        $ids += @(Get-PnpDevice -PresentOnly -ErrorAction SilentlyContinue |
            Where-Object { $_.InstanceId -like 'USB\ROOT_HUB*' } | ForEach-Object { $_.InstanceId })
    }
    @(Get-CimInstance -Namespace root\wmi -ClassName MSPower_DeviceEnable -ErrorAction SilentlyContinue |
        Where-Object { $ids -contains ($_.InstanceName -replace '_\d+$', '') })
}

# 電源プランの USB セレクティブ サスペンド値（AC, DC）。言語に依存しないよう 0x の行だけ読む
function Get-UsbSuspendValues([string]$Scheme = 'SCHEME_CURRENT') {
    $out = powercfg /query $Scheme $UsbSubGroup $UsbSuspendKey 2>$null
    $vals = @($out | ForEach-Object { if ($_ -match ':\s*0x([0-9a-fA-F]+)\s*$') { [Convert]::ToInt32($Matches[1], 16) } })
    if ($vals.Count -ge 2) { return @($vals[-2], $vals[-1]) }
    return @($null, $null)
}

# すべての電源プランの GUID
function Get-PowerSchemes {
    @(powercfg /list 2>$null | ForEach-Object {
        if ($_ -match '([0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12})') { $Matches[1] }
    })
}

# 'applied'（対策済み）/ 'partial' / 'none'。対象のアダプターが見つからないときは USB 側だけで判定する
function Get-PowerStatus {
    $targets = Get-PowerTargets
    $usb = Get-UsbSuspendValues
    $devOff = -not ($targets | Where-Object { $_.Enable })
    $usbOff = ($usb[0] -eq 0) -and ($usb[1] -eq 0)
    if ($devOff -and $usbOff) { return 'applied' }
    if ($devOff -or $usbOff) { return 'partial' }
    return 'none'
}

# 管理者として power-settings.ps1 を走らせる（UAC の確認が出る）。
#   既定: 終わるまで待って、成功なら $true
#   -NoWait: 待たずにプロセスを返す（設定画面が固まらないように）。UAC で「いいえ」なら $null
function Invoke-PowerSettings([ValidateSet('Apply', 'Revert')][string]$Action, [switch]$NoWait) {
    $worker = Join-Path $PSScriptRoot 'power-settings.ps1'
    $argList = "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$worker`" -Action $Action -StatePath `"$PowerStatePath`" -LogPath `"$LogPath`""
    try {
        $p = Start-Process -FilePath $PowerShellExe -Verb RunAs -ArgumentList $argList -WindowStyle Hidden -PassThru
    } catch {
        if ($NoWait) { return $null } else { return $false }   # UAC で「いいえ」
    }
    if ($NoWait) { return $p }
    $p.WaitForExit()
    return ($p.ExitCode -eq 0)
}
