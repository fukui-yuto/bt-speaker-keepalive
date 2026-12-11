# アンインストール（設定画面・「インストールされているアプリ」から呼ばれる）
#   -Quiet: 確認画面を出さない（自動テスト用。省電力の設定は戻さない）
param([switch]$Quiet)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'common.ps1')
Add-Type -AssemblyName System.Windows.Forms
[System.Windows.Forms.Application]::EnableVisualStyles()

# 導入先の中から動いているなら、一時フォルダに写して、そちらで動かし直す（自分のフォルダを消すため）
$tmpDir = Join-Path $env:TEMP "$AppName-uninstall"
$here = (Resolve-Path -LiteralPath $PSScriptRoot).Path.TrimEnd('\')
if ($here -ieq $AppDir.TrimEnd('\')) {
    if (Test-Path -LiteralPath $tmpDir) { Remove-Item -LiteralPath $tmpDir -Recurse -Force }
    New-Item -ItemType Directory -Path $tmpDir -Force | Out-Null
    Get-ChildItem -LiteralPath $AppDir -File | Copy-Item -Destination $tmpDir -Force
    $argList = "-NoProfile -ExecutionPolicy Bypass -STA -WindowStyle Hidden -File `"$(Join-Path $tmpDir 'uninstall.ps1')`""
    if ($Quiet) { $argList += ' -Quiet' }
    Start-Process -FilePath $PowerShellExe -ArgumentList $argList -WindowStyle Hidden -WorkingDirectory $env:TEMP
    exit 0
}
Set-Location $env:TEMP

function Say([string]$Text, [string]$Icon = 'Information') {
    if (-not $Quiet) { Show-TopMessage $Text 'OK' $Icon | Out-Null }
}

# 一時フォルダに写した自分自身を、終わったあとで消す
function Remove-SelfCopy {
    if ($here -ieq $tmpDir.TrimEnd('\')) {
        Start-Process -FilePath "$env:WINDIR\System32\cmd.exe" -WindowStyle Hidden -WorkingDirectory $env:TEMP `
            -ArgumentList "/c ping -n 4 127.0.0.1 >nul & rmdir /s /q `"$tmpDir`""
    }
}

if (-not $Quiet) {
    $ok = Show-TopMessage "「$DisplayName」をアンインストールしますか？`n`nスピーカーは、また無音のときに切れるようになります。" 'YesNo' 'Question'
    if ($ok -ne 'Yes') { Remove-SelfCopy; exit 0 }
}

try {
    # 設定画面と常駐を閉じる
    foreach ($p in Get-PanelProcess) { Stop-Process -Id $p.ProcessId -Force -ErrorAction SilentlyContinue }
    Stop-KeepAlive
    Unregister-ScheduledTask -TaskName $TaskName -Confirm:$false -ErrorAction SilentlyContinue

    # 省電力対策を戻す（このアプリが変えた場合だけ）
    $powerKept = $false
    if (Test-Path -LiteralPath $PowerStatePath) {
        $revert = (-not $Quiet) -and ((Show-TopMessage ("PC の省電力の設定を、導入前の状態に戻しますか？（おすすめ）`n`n" +
            "管理者の確認画面が出るので「はい」を押してください。`n「いいえ」を選ぶと、今の設定のまま残ります。") 'YesNo' 'Question') -eq 'Yes')
        if ($revert) {
            if (-not (Invoke-PowerSettings 'Revert')) {
                $powerKept = $true
                Say ("省電力の設定は戻せませんでした（今の設定のまま残ります）。`n`n" +
                    "戻したいときは、デバイス マネージャーで Bluetooth アダプターの「電源の管理」と、" +
                    "電源オプションの「USB のセレクティブ サスペンド」を元に戻してください。") 'Warning'
            }
        } else { $powerKept = $true }
    }

    foreach ($p in @($StartMenuLink, $DesktopLink)) { if (Test-Path -LiteralPath $p) { Remove-Item -LiteralPath $p -Force } }
    if (Test-Path $UninstallKey) { Remove-Item $UninstallKey -Recurse -Force }

    # フォルダを消す（使用中ならしばらく待ってやり直す）
    $removed = $false
    for ($i = 0; $i -lt 10 -and -not $removed; $i++) {
        try {
            if (Test-Path -LiteralPath $InstallRoot) { Remove-Item -LiteralPath $InstallRoot -Recurse -Force }
            $removed = $true
        } catch { Start-Sleep -Seconds 1 }
    }

    $msg = 'アンインストールしました。'
    if ($powerKept) { $msg += "`n`n（PC の省電力の設定は今のまま残しました）" }
    if (-not $removed) { $msg += "`n`n一部のファイルを消せませんでした。PC を再起動してから、次のフォルダを手で削除してください。`n$InstallRoot" }
    Say $msg $(if ($removed) { 'Information' } else { 'Warning' })
    Remove-SelfCopy
    exit 0
} catch {
    Say "アンインストールの途中で失敗しました。`n`n$($_.Exception.Message)" 'Error'
    Remove-SelfCopy
    exit 1
}
