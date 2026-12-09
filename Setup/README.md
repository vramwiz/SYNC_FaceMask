# SYNC_Apron の配布ZIP

`make_release_zip.bat` を実行すると、このフォルダーに `SYNC_Apron.zip` ができます。標準では `C:\ProgramData\aviutl2\Plugin\SYNC_Apron\SYNC_Apron.auf2` を取り込みます。

別のフォルダーの本体を使う場合は `-ReleaseDirectory` で指定します。

```bat
Setup\make_release_zip.bat -ReleaseDirectory "D:\Packages\SYNC_Apron"
```

ZIPの最上位は `SYNC_Apron` フォルダーです。本体、説明と画像、ライセンス、対応するソースとプロジェクト、配布ZIP作成用のスクリプトを同梱します。
