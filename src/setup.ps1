# 導入・更新（「セットアップ.cmd」から呼ばれる）。管理者権限は不要。
#   -Quiet: 確認画面を出さず、設定画面も開かない（自動テスト用）
param([switch]$Quiet)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'common.ps1')
Add-Type -AssemblyName System.Windows.Forms
[System.Windows.Forms.Application]::EnableVisualStyles()

function Step([string]$m) { Write-Host "  - $m" }
function Ask([string]$Text) {
    if ($Quiet) { return $false }
    return ((Show-TopMessage $Text 'YesNo' 'Question') -eq 'Yes')
}

try {
    Write-Host ''
    Write-Host "$DisplayName v$AppVersion を導入します"
    Write-Host ''

    $isUpdate = [bool](Get-KeepAliveTask)

    # 1. ファイルをコピー（設定と記録は残す）
    Step 'ファイルをコピーしています'
    Stop-KeepAlive
    Start-Sleep -Milliseconds 500
    New-Item -ItemType Directory -Path $AppDir -Force | Out-Null
    Get-ChildItem -LiteralPath $AppDir -File | Remove-Item -Force
    Get-ChildItem -LiteralPath $PSScriptRoot -File | Copy-Item -Destination $AppDir -Force
    $docSrc = Join-Path (Split-Path $PSScriptRoot -Parent) '使い方.txt'
    if (Test-Path -LiteralPath $docSrc) { Copy-Item -LiteralPath $docSrc -Destination $AppDir -Force }
    Get-ChildItem -LiteralPath $AppDir -File | Unblock-File   # ダウンロードした ZIP 由来の「ブロック」を外す

    $vbs = Join-Path $AppDir 'run-hidden.vbs'
    $keepalive = Join-Path $AppDir 'keepalive.ps1'
    $panel = Join-Path $AppDir 'control-panel.ps1'
    $uninstall = Join-Path $AppDir 'uninstall.ps1'

    # 2. 常駐タスク（サインイン時に窓なしで起動。止まったら 1 分後に再起動）
    Step 'サインイン時の自動起動を登録しています'
    $user = "$env:USERDOMAIN\$env:USERNAME"
    $action = New-ScheduledTaskAction -Execute $WScriptExe `
        -Argument "//B //Nologo `"$vbs`" `"$PowerShellExe`" -NoProfile -ExecutionPolicy Bypass -File `"$keepalive`""
    $trigger = New-ScheduledTaskTrigger -AtLogOn -User $user
    $settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries `
        -ExecutionTimeLimit ([TimeSpan]::Zero) -RestartCount 999 -RestartInterval (New-TimeSpan -Minutes 1) `
        -MultipleInstances IgnoreNew -StartWhenAvailable
    $principal = New-ScheduledTaskPrincipal -UserId $user -LogonType Interactive -RunLevel Limited
    $wasDisabled = $isUpdate -and ((Get-KeepAliveTask).State -eq 'Disabled')
    Register-ScheduledTask -TaskName $TaskName -Action $action -Trigger $trigger -Settings $settings `
        -Principal $principal -Description "${DisplayName}: Bluetooth スピーカーの無音切断を防ぐ（$AppDir）" -Force | Out-Null
    if ($wasDisabled) { Disable-ScheduledTask -TaskName $TaskName | Out-Null }

    # 3. ショートカット（スタートメニューとデスクトップ）
    Step 'スタートメニューとデスクトップにショートカットを作っています'
    $shell = New-Object -ComObject WScript.Shell
    foreach ($path in @($StartMenuLink, $DesktopLink)) {
        $lnk = $shell.CreateShortcut($path)
        $lnk.TargetPath = $WScriptExe
        $lnk.Arguments = "//B //Nologo `"$vbs`" `"$PowerShellExe`" -NoProfile -ExecutionPolicy Bypass -STA -File `"$panel`""
        $lnk.IconLocation = "$IconSource,0"
        $lnk.Description = 'Bluetooth スピーカーの無音切断を防ぐ設定画面'
        $lnk.WorkingDirectory = $env:TEMP   # 導入先を使用中にしない
        $lnk.Save()
    }

    # 4. 「アプリと機能」に載せる（ここからアンインストールできる）
    Step '「インストールされているアプリ」に登録しています'
    New-Item -Path $UninstallKey -Force | Out-Null
    $props = @{
        DisplayName     = $DisplayName
        DisplayVersion  = $AppVersion
        Publisher       = $DisplayName
        DisplayIcon     = "$IconSource,0"
        InstallLocation = $InstallRoot
        UninstallString = "`"$PowerShellExe`" -NoProfile -ExecutionPolicy Bypass -STA -WindowStyle Hidden -File `"$uninstall`""
        NoModify        = 1
        NoRepair        = 1
        EstimatedSize   = 100
    }
    foreach ($k in $props.Keys) {
        $type = if ($props[$k] -is [int]) { 'DWord' } else { 'String' }
        New-ItemProperty -Path $UninstallKey -Name $k -Value $props[$k] -PropertyType $type -Force | Out-Null
    }

    # 5. 起動
    if (-not $wasDisabled) {
        Step '常駐を開始しています'
        Start-ScheduledTask -TaskName $TaskName
    }

    # 6. PC の省電力対策（任意）
    if ((Get-PowerStatus) -ne 'applied') {
        $yes = Ask ("PC の省電力対策もしますか？（おすすめ）`n`n" +
            "Bluetooth アダプターが省電力で止まって切れるのを防ぎます。`n" +
            "このあと管理者の確認画面が出るので「はい」を押してください。`n" +
            "あとから設定画面でいつでも元に戻せます。")
        if ($yes) {
            Step 'PC の省電力対策をしています'
            if (-not (Invoke-PowerSettings 'Apply')) {
                Show-TopMessage '省電力対策はできませんでした。あとで設定画面の「適用する」から試せます。' 'OK' 'Warning' | Out-Null
            }
        }
    }

    Write-AppLog ("{0}しました（バージョン $AppVersion）" -f $(if ($isUpdate) { '更新' } else { '導入' }))
    Write-Host ''
    Write-Host '完了しました。'

    if (-not $Quiet) {
        $msg = "導入が終わりました。`n`n" +
            "これから先は、Windows にサインインすると自動で動きます。`n" +
            "設定は、スタートメニューかデスクトップの「$DisplayName」から開けます。`n`n" +
            "このあと設定画面を開くので、音を送るスピーカーが正しいか確かめてください。"
        Show-TopMessage $msg | Out-Null
        Start-Hidden $panel -Sta
    }
    exit 0
} catch {
    Write-Host ''
    Write-Host "失敗しました: $($_.Exception.Message)" -ForegroundColor Red
    Write-AppLog "導入に失敗しました: $($_.Exception.Message)"
    if (-not $Quiet) {
        Show-TopMessage "導入に失敗しました。`n`n$($_.Exception.Message)" 'OK' 'Error' | Out-Null
    }
    exit 1
}
