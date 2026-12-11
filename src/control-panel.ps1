# 設定画面（スタートメニュー・デスクトップの「スピーカーつなぎっぱなし」から開く）
#   -Screenshot <png>: 画面を描いて PNG に保存し、すぐ閉じる（確認用）
param([string]$Screenshot)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'common.ps1')
Set-Location $env:TEMP   # 導入先フォルダを使用中にしない（アンインストールで消せるように）
Add-Type -AssemblyName System.Windows.Forms, System.Drawing

Add-Type -Namespace Btk -Name Dpi -MemberDefinition '[DllImport("user32.dll")] public static extern bool SetProcessDPIAware();'
[void][Btk.Dpi]::SetProcessDPIAware()
[System.Windows.Forms.Application]::EnableVisualStyles()

# 二重に開かない
$panelMutex = New-Object System.Threading.Mutex($false, "Local\$AppName-Panel")
if (-not $Screenshot -and -not $panelMutex.WaitOne(0)) {
    Show-TopMessage '設定画面はすでに開いています（開くまで数秒かかることがあります）。タスクバーを確認してください。' | Out-Null
    exit 0
}

$g = [System.Drawing.Graphics]::FromHwnd([IntPtr]::Zero)
$scale = $g.DpiX / 96.0; $g.Dispose()
function S([int]$px) { [int]($px * $scale) }

$fontName = 'Yu Gothic UI'
$font      = New-Object System.Drawing.Font($fontName, 10)
$fontSmall = New-Object System.Drawing.Font($fontName, 9)
$fontBig   = New-Object System.Drawing.Font($fontName, 14, [System.Drawing.FontStyle]::Bold)
$gray  = [System.Drawing.Color]::FromArgb(90, 90, 90)
$innerWidth = S 500

function New-Label([string]$Text, $Font = $font, $Color = $null) {
    $l = New-Object System.Windows.Forms.Label
    $l.Text = $Text; $l.Font = $Font; $l.AutoSize = $true
    $l.MaximumSize = New-Object System.Drawing.Size($innerWidth, 0)
    $l.Margin = New-Object System.Windows.Forms.Padding((S 3), (S 3), (S 3), (S 3))
    if ($Color) { $l.ForeColor = $Color }
    return $l
}
function New-Button([string]$Text) {
    $b = New-Object System.Windows.Forms.Button
    $b.Text = $Text; $b.Font = $font; $b.AutoSize = $true
    $b.AutoSizeMode = 'GrowAndShrink'
    $b.Padding = New-Object System.Windows.Forms.Padding((S 8), (S 2), (S 8), (S 2))
    return $b
}
function New-Row {
    $f = New-Object System.Windows.Forms.FlowLayoutPanel
    $f.FlowDirection = 'LeftToRight'; $f.WrapContents = $true
    $f.AutoSize = $true; $f.AutoSizeMode = 'GrowAndShrink'
    $f.Margin = New-Object System.Windows.Forms.Padding(0)
    $f.MaximumSize = New-Object System.Drawing.Size($innerWidth, 0)
    foreach ($c in $args) { $f.Controls.Add($c) }
    return $f
}
function New-Group([string]$Title) {
    $gb = New-Object System.Windows.Forms.GroupBox
    $gb.Text = $Title; $gb.Font = $font
    $gb.AutoSize = $true; $gb.AutoSizeMode = 'GrowAndShrink'
    $gb.Padding = New-Object System.Windows.Forms.Padding((S 10), (S 6), (S 10), (S 8))
    $gb.Margin = New-Object System.Windows.Forms.Padding(0, 0, 0, (S 10))
    $gb.MinimumSize = New-Object System.Drawing.Size(($innerWidth + (S 24)), 0)
    $inner = New-Object System.Windows.Forms.FlowLayoutPanel
    $inner.FlowDirection = 'TopDown'; $inner.WrapContents = $false
    $inner.AutoSize = $true; $inner.AutoSizeMode = 'GrowAndShrink'
    $inner.Dock = 'Fill'
    $gb.Controls.Add($inner)
    return @($gb, $inner)
}

# ---------- 画面 ----------
$form = New-Object System.Windows.Forms.Form
$form.Text = "$DisplayName（v$AppVersion）"
$form.Font = $font
$form.FormBorderStyle = 'FixedSingle'; $form.MaximizeBox = $false
$form.StartPosition = 'CenterScreen'
$form.AutoSize = $true; $form.AutoSizeMode = 'GrowAndShrink'
$form.BackColor = [System.Drawing.SystemColors]::Window
try { $form.Icon = [System.Drawing.Icon]::ExtractAssociatedIcon($IconSource) } catch { }

$main = New-Object System.Windows.Forms.FlowLayoutPanel
$main.FlowDirection = 'TopDown'; $main.WrapContents = $false
$main.AutoSize = $true; $main.AutoSizeMode = 'GrowAndShrink'
$main.Padding = New-Object System.Windows.Forms.Padding((S 14))
$form.Controls.Add($main)

$intro = New-Label 'Bluetooth スピーカーに耳では聞こえない小さな音を流し続けて、「音が出ていない」と判断されて切断されるのを防ぎます。' $fontSmall $gray
$intro.Margin = New-Object System.Windows.Forms.Padding(0, 0, 0, (S 10))
$main.Controls.Add($intro)

# 状態
$grp, $box = New-Group '状態'
$lblState = New-Label '読み込み中…' $fontBig
$lblDetail = New-Label '' $fontSmall $gray
$btnStart = New-Button '開始'
$btnStop = New-Button '停止'
$box.Controls.AddRange(@($lblState, $lblDetail, (New-Row $btnStart $btnStop)))
$main.Controls.Add($grp)

# 出力先
$grp, $box = New-Group '音を送るスピーカー'
$cmbDevice = New-Object System.Windows.Forms.ComboBox
$cmbDevice.DropDownStyle = 'DropDownList'; $cmbDevice.Font = $font
$cmbDevice.Width = S 340
$btnReload = New-Button '一覧を更新'
$btnTest = New-Button 'テスト音を鳴らす'
$lblDeviceHint = New-Label '切れて困るスピーカーを選んでください。「テスト音を鳴らす」で 1 秒だけ聞こえる音が出るので、選んだスピーカーで合っているか確かめられます。' $fontSmall $gray
$box.Controls.AddRange(@((New-Row $cmbDevice $btnReload), $btnTest, $lblDeviceHint))
$main.Controls.Add($grp)

# 強さ
$grp, $box = New-Group '強さ（聞こえない音の大きさ）'
$radios = [ordered]@{}
$rowLevel = New-Row
foreach ($k in $Levels.Keys) {
    $r = New-Object System.Windows.Forms.RadioButton
    $r.Text = $Levels[$k].Label; $r.Tag = $k; $r.AutoSize = $true; $r.Font = $font
    $r.Margin = New-Object System.Windows.Forms.Padding((S 3), (S 3), (S 18), (S 3))
    $radios[$k] = $r; $rowLevel.Controls.Add($r)
}
$lblLevelHint = New-Label 'ふつうは「標準」で十分です。それでも切れるときは「強」「最強」に上げてください。かすかに音が聞こえるときは下げてください。' $fontSmall $gray
$box.Controls.AddRange(@($rowLevel, $lblLevelHint))
$main.Controls.Add($grp)

# そのほか
$grp, $box = New-Group 'そのほか'
$chkAuto = New-Object System.Windows.Forms.CheckBox
$chkAuto.Text = 'Windows にサインインしたら自動で開始する'; $chkAuto.AutoSize = $true; $chkAuto.Font = $font
$lblPower = New-Label ''
$btnPower = New-Button ''
$lblPowerHint = New-Label 'PC が省電力のために Bluetooth アダプターを止めないようにします。変更には管理者の確認が出ます。' $fontSmall $gray
$lblLog = New-Label '' $fontSmall $gray
$btnLog = New-Button '記録を開く'
$box.Controls.AddRange(@($chkAuto, (New-Row $lblPower $btnPower), $lblPowerHint, $lblLog, $btnLog))
$main.Controls.Add($grp)

# 下のボタン
$btnHelp = New-Button '使い方'
$btnUninstall = New-Button 'アンインストール'
$btnClose = New-Button '閉じる'
$main.Controls.Add((New-Row $btnHelp $btnUninstall $btnClose))
$form.CancelButton = $btnClose

# ---------- 動き ----------
$script:loading = $true
$script:settings = Read-Settings
$script:deviceValues = @()

function Load-Devices {
    $script:loading = $true
    $cmbDevice.Items.Clear(); $script:deviceValues = @()
    $cmbDevice.Items.Add('（既定の再生デバイス）') | Out-Null; $script:deviceValues += ''
    $found = $false
    foreach ($d in Get-OutputDevices) {
        $text = if ($d.IsBluetooth) { "$($d.Name)  [Bluetooth]" } else { $d.Name }
        $cmbDevice.Items.Add($text) | Out-Null; $script:deviceValues += $d.Name
        if ($d.Name -eq $script:settings.deviceName) { $found = $true }
    }
    if ($script:settings.deviceName -and -not $found) {
        $cmbDevice.Items.Add("$($script:settings.deviceName)（今はつながっていません）") | Out-Null
        $script:deviceValues += $script:settings.deviceName
    }
    $idx = [array]::IndexOf($script:deviceValues, [string]$script:settings.deviceName)
    $cmbDevice.SelectedIndex = [Math]::Max(0, $idx)
    $script:loading = $false
}

function Save-Now {
    Save-Settings $script:settings
}

function Refresh-Power {
    $st = Get-PowerStatus
    switch ($st) {
        'applied' { $lblPower.Text = 'PC の省電力対策: 適用済み'; $btnPower.Text = '元に戻す' }
        'partial' { $lblPower.Text = 'PC の省電力対策: 一部だけ'; $btnPower.Text = '適用する' }
        default   { $lblPower.Text = 'PC の省電力対策: 未適用'; $btnPower.Text = '適用する' }
    }
    $btnPower.Tag = $st
}

$script:task = $null
$script:keepAlivePid = 0
$script:powerProc = $null

# 重い確認（タスクとプロセスの検索）。読み込み時と操作の後だけ
function Refresh-Full {
    $script:task = Get-KeepAliveTask
    $p = @(Get-KeepAliveProcess)
    $script:keepAlivePid = if ($p.Count) { [int]$p[0].ProcessId } else { 0 }
    Refresh-State
}

# 軽い確認（2〜3 秒ごと）。常駐プロセスの生存は PID で見る
function Refresh-State {
    $status = $null
    if (Test-Path -LiteralPath $StatusPath) {
        try { $status = Get-Content -LiteralPath $StatusPath -Raw -Encoding UTF8 | ConvertFrom-Json } catch { }
    }
    # 常駐が自分で再起動した（PID が変わった）ときも追えるよう、status の pid も見る
    if ($status -and $status.pid -and $status.pid -ne $script:keepAlivePid) {
        $sp = Get-Process -Id ([int]$status.pid) -ErrorAction SilentlyContinue
        if ($sp -and $sp.ProcessName -eq 'powershell') { $script:keepAlivePid = [int]$status.pid }
    }
    $running = $script:keepAlivePid -and (Get-Process -Id $script:keepAlivePid -ErrorAction SilentlyContinue)
    if (-not $running) { $script:keepAlivePid = 0 }
    $fresh = $status -and $status.pid -eq $script:keepAlivePid -and
        ((Get-Date) - [datetime]$status.updated).TotalSeconds -lt ($ChunkSeconds * 3)
    $task = $script:task

    if (-not $task) {
        $lblState.Text = '● 導入されていません'; $lblState.ForeColor = [System.Drawing.Color]::Firebrick
        $lblDetail.Text = '「セットアップ.cmd」を実行し直してください。'
    } elseif (-not $running) {
        $lblState.Text = '● 停止中'; $lblState.ForeColor = $gray
        $lblDetail.Text = '「開始」を押すと、スピーカーへの送信を始めます。'
    } elseif ($fresh -and $status.state -eq 'playing') {
        $lblState.Text = '● 動作中'; $lblState.ForeColor = [System.Drawing.Color]::SeaGreen
        $lblDetail.Text = "「$($status.device)」に聞こえない音を送っています。この画面は閉じて大丈夫です。"
    } elseif ($fresh -and $status.state -eq 'waiting') {
        $lblState.Text = '● 待機中'; $lblState.ForeColor = [System.Drawing.Color]::DarkOrange
        $lblDetail.Text = "「$($status.device)」が見つかりません。スピーカーの電源と Bluetooth の接続を確かめてください。つながれば自動で再開します。"
    } elseif ($fresh -and $status.state -eq 'error') {
        $lblState.Text = '● 問題があります'; $lblState.ForeColor = [System.Drawing.Color]::Firebrick
        $lblDetail.Text = "音を送れていません: $($status.message)（自動で再試行しています）"
    } else {
        $lblState.Text = '● 起動中…'; $lblState.ForeColor = $gray
        $lblDetail.Text = '少し待つと状態が表示されます。'
    }
    $btnStart.Enabled = [bool]$task -and -not $running
    $btnStop.Enabled = [bool]$running
    $script:loading = $true
    $chkAuto.Enabled = [bool]$task
    if ($task) { $chkAuto.Checked = ($task.State -ne 'Disabled') }
    $script:loading = $false
    $last = Get-LastLogLine
    $lblLog.Text = if ($last) { "最近の記録: $last" } else { '最近の記録: まだありません' }
}

function Show-Error([string]$Text) {
    [System.Windows.Forms.MessageBox]::Show($form, $Text, $DisplayName, 'OK', 'Warning') | Out-Null
}

# イベントの中身はすべてこれで包む（例外で WinForms のエラー画面が出ないように）
function Invoke-Busy([scriptblock]$Block) {
    $form.Cursor = [System.Windows.Forms.Cursors]::WaitCursor
    try { & $Block } catch { Show-Error "うまくいきませんでした。`n$($_.Exception.Message)" }
    finally { $form.Cursor = [System.Windows.Forms.Cursors]::Default }
}

$cmbDevice.Add_SelectedIndexChanged({
    if ($script:loading -or $cmbDevice.SelectedIndex -lt 0) { return }
    Invoke-Busy {
        $script:settings.deviceName = $script:deviceValues[$cmbDevice.SelectedIndex]
        Save-Now
    }
})
foreach ($r in $radios.Values) {
    $r.Add_CheckedChanged({
        param($sender)
        if ($script:loading -or -not $sender.Checked) { return }
        Invoke-Busy {
            $script:settings.level = [string]$sender.Tag
            Save-Now
        }
    })
}
$btnReload.Add_Click({ Invoke-Busy { Load-Devices } })
$btnTest.Add_Click({
    Invoke-Busy {
        $name = $script:deviceValues[$cmbDevice.SelectedIndex]
        $dev = [BtkWaveOut]::FindDevice($name)
        if ($dev -eq [BtkWaveOut]::NotFound) { Show-Error "「$name」が見つかりません。スピーカーがつながっているか確かめてください。"; return }
        $btnTest.Enabled = $false
        try {
            $pcm = [BtkWaveOut]::MakeSine(440, 6000, $SampleRate, 1.0, 50)
            $r = [BtkWaveOut]::Play($dev, $pcm, $SampleRate, 5000)
            if ($r -ne 'ok') { Show-Error "テスト音を鳴らせませんでした: $r" }
        } finally { $btnTest.Enabled = $true }
    }
})
$btnStart.Add_Click({
    Invoke-Busy {
        Start-KeepAlive
        Start-Sleep -Milliseconds 1500
        Refresh-Full
    }
})
$btnStop.Add_Click({
    Invoke-Busy {
        Stop-KeepAlive
        Start-Sleep -Milliseconds 500
        Refresh-Full
    }
})
$chkAuto.Add_CheckedChanged({
    if ($script:loading) { return }
    Invoke-Busy {
        if ($chkAuto.Checked) { Enable-ScheduledTask -TaskName $TaskName | Out-Null }
        else { Disable-ScheduledTask -TaskName $TaskName | Out-Null }
        $script:task = Get-KeepAliveTask
    }
})
$btnPower.Add_Click({
    Invoke-Busy {
        $action = if ($btnPower.Tag -eq 'applied') { 'Revert' } else { 'Apply' }
        $p = Invoke-PowerSettings $action -NoWait
        if (-not $p) { Show-Error '変更しませんでした（管理者の確認で「いいえ」が選ばれました）。'; return }
        # 終わるのはタイマーで待つ（その間も画面は固まらない）
        $script:powerProc = $p
        $btnPower.Enabled = $false
        $lblPower.Text = 'PC の省電力対策: 変更中…'
    }
})
$btnLog.Add_Click({
    Invoke-Busy {
        if (Test-Path -LiteralPath $LogPath) { Start-Process notepad.exe -ArgumentList "`"$LogPath`"" }
        else { Show-Error 'まだ記録はありません。' }
    }
})
$btnHelp.Add_Click({
    Invoke-Busy {
        $readme = Join-Path $AppDir '使い方.txt'
        if (-not (Test-Path -LiteralPath $readme)) { $readme = Join-Path (Split-Path $PSScriptRoot -Parent) '使い方.txt' }
        if (Test-Path -LiteralPath $readme) { Start-Process notepad.exe -ArgumentList "`"$readme`"" }
        else { Show-Error '使い方.txt が見つかりません。' }
    }
})
$btnUninstall.Add_Click({
    Invoke-Busy {
        $timer.Stop()
        Start-Process -FilePath $PowerShellExe -WindowStyle Hidden -WorkingDirectory $env:TEMP `
            -ArgumentList "-NoProfile -ExecutionPolicy Bypass -STA -File `"$(Join-Path $AppDir 'uninstall.ps1')`""
        $form.Close()
    }
})
$btnClose.Add_Click({ $form.Close() })

$timer = New-Object System.Windows.Forms.Timer
$timer.Interval = 3000
$timer.Add_Tick({
    try {
        if ($script:powerProc -and $script:powerProc.HasExited) {
            $ok = $script:powerProc.ExitCode -eq 0
            $script:powerProc = $null
            $btnPower.Enabled = $true
            Refresh-Power
            if (-not $ok) { Show-Error '省電力の設定を変更できませんでした。「記録を開く」で理由を確かめてください。' }
        }
        Refresh-State
    } catch { }   # 一時的な読み取り失敗は次の回に任せる
})

# 窓を先に出してから、時間のかかる読み込みをする
$form.Add_Shown({
    $form.Refresh()
    $form.Cursor = [System.Windows.Forms.Cursors]::WaitCursor
    try {
        Import-WaveOut
        # 初回: Bluetooth スピーカーを自動で選ぶ
        if (-not (Test-Path -LiteralPath $SettingsPath)) {
            $bt = @(Get-OutputDevices | Where-Object IsBluetooth)
            if ($bt.Count -gt 0) { $script:settings.deviceName = $bt[0].Name }
            Save-Now
        }
        Load-Devices
        $script:loading = $true
        $radios[$script:settings.level].Checked = $true
        $script:loading = $false
        Refresh-Full
        Refresh-Power
    } catch {
        Show-Error "読み込みに失敗しました。`n$($_.Exception.Message)"
    } finally { $form.Cursor = [System.Windows.Forms.Cursors]::Default }

    if ($Screenshot) {
        $form.Refresh()
        $bmp = New-Object System.Drawing.Bitmap($form.Width, $form.Height)
        $form.DrawToBitmap($bmp, (New-Object System.Drawing.Rectangle(0, 0, $form.Width, $form.Height)))
        $bmp.Save($Screenshot, [System.Drawing.Imaging.ImageFormat]::Png)
        $form.Close()
        return
    }
    $timer.Start()
})
[void]$form.ShowDialog()
$timer.Stop()
