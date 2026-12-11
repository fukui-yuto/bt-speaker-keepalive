# 2026-12-11 初版の作成

- 目的: Bluetooth スピーカー（E-350BS）が無音で切断されるのを防ぐ。誰でも導入・操作できる形にする。
- 作ったもの: セットアップ.cmd → src/setup.ps1（%LOCALAPPDATA% に導入、タスク・ショートカット・アプリ一覧登録）、常駐 keepalive.ps1 + WaveOut.cs、設定画面 control-panel.ps1、省電力 power-settings.ps1、uninstall.ps1、tests/smoke.ps1。
- 別エージェントのレビューで 15 件指摘 → 主なもの（設定画面が導入先を使用中にしてアンインストールが失敗、窓が出るまで無反応、Disabled タスクに Start できない、UI スレッドでの重い処理・UAC 待ち、電源プランが現在のものだけ）を修正。
- 実機確認で見つけたバグ: `Start-Hidden([switch]$Sta)` の中で `$sta = ...` と書き、PowerShell の変数名が大文字小文字を区別しないため switch 型への代入エラー。smoke テストでは呼ばない経路だった。
- 同種: power-settings.ps1 で param の `$LogPath` が dot-source した common.ps1 の `$LogPath` に上書きされた（書いた直後に気づいて退避・復元で対処）。
