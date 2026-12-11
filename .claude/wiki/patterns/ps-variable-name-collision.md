# PowerShell の変数名の衝突（大文字小文字・dot-source）

- 種別: バグ
- 問題: 引数の値が勝手に変わる／`Cannot convert the "" value ... to type SwitchParameter` で落ちる。
- 原因:
  1. PowerShell の変数名は大文字小文字を区別しない。`param([switch]$Sta)` の中で `$sta = ''` と書くと、引数そのもの（switch 型）への代入になる。
  2. `. common.ps1` で読み込むと、common.ps1 のトップレベル変数（`$LogPath` など）が呼び出し側の param を上書きする。
- 対処:
  - 関数内の作業用変数は引数と違う名前にする（`$staArg` など）。
  - param を受けてから common.ps1 を dot-source するスクリプトは、読み込み前に退避して読み込み後に戻す（power-settings.ps1 参照）。
- 根拠: raw/2026-12-11-initial-build.md（2 件）
- 確認: 呼ばれる経路をすべて実際に動かす。smoke テストに無い経路（Start-Hidden）で見つかった。
