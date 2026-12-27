# プロジェクトWiki 目次

WikiSkillループ: raw/（生ログ）→ patterns/（パターン）→ ../skills/（スキル）。詳しくはグローバルの `project-wiki` スキルを参照。

| パターン | 種別 | 問題 | 原因 | 対処 |
|---|---|---|---|---|
| [ps-variable-name-collision](patterns/ps-variable-name-collision.md) | バグ | 引数が勝手に変わる・switch 型への代入エラー | 変数名の大文字小文字無視、dot-source の上書き | 作業用変数は別名、param は退避して戻す |
| [bt-fixed-time-disconnect](patterns/bt-fixed-time-disconnect.md) | 機器の癖 | 音を流しても決まった時間で切れる | スピーカー側の接続時間切れ（約12時間） | 時間切れ前に PC からつなぎ直す |
