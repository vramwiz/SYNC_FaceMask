# ライセンスと共通基盤の由来

フェイスマスク（SYNC_FaceMask）  
Copyright (c) 2026 VRAMの魔術師

本体と対応ソースのライセンスは GNU General Public License v3.0（SPDX 識別子 `GPL-3.0-only`）です。ライセンス全文は [LICENSE](LICENSE) を参照してください。

| 部品 | 由来 |
| --- | --- |
| AviUtl2 との連携・フィルターテーブル | SYNC_Apron の Delphi 用 ABI 定義と標準 UI の登録処理 |
| メッシュ生成・描画 | SYNC_Glasses を基にした SYNC_Apron のベクトル演算、断面スイープ、法線付き頂点と奥行き順での描画 |
| `Setup` | SYNC_Apron の配布用フォルダーをそのまま複製。スクリプトと既存の ZIP は SYNC_Apron 用 |
