# ZigZagElliot アラートのマッピング定義

[Alert](Alert/) の5つのCSVから、[Entity](../../../../Include/Mstng/Database/Entity/Alert/) と [Mapper](../../../../Include/Mstng/Database/Mapper/Alert/) を生成します。Pythonは開発時だけ使用します。MT5の実行中に定義ファイルを読み込む処理はありません。

[AlertTimeFrame.csv](Alert/AlertTimeFrame.csv) は、アラートと観測が継承する[時間足の共通Entity](../../../../Include/Mstng/Database/Entity/ZigZagElliotTimeFrameEntity.mqh) と [共通Mapper](../../../../Include/Mstng/Database/Mapper/ZigZagElliotTimeFrameMapper.mqh) の生成にも使用します。生成対象は合計12ファイルです。

## 変更手順

1. 対象のCSVを編集します。通常分析と補正後分析の時間足・ポイントは同じ定義を使用します。
2. リポジトリのルートから次のコマンドを実行します。Pythonの標準ライブラリだけで動作します。

   ```powershell
   python -B Scripts/Mstng/Database/Mapping/generate_alert_mappings.py
   python -B Scripts/Mstng/Database/Mapping/generate_alert_mappings.py --check
   ```

3. CSVと生成された `.mqh` の差分を確認します。通常実行は変更のあるファイルだけをUTF-8 BOM付きで書き出します。`--check` は書き込まず、定義と異なるファイルや不足しているファイルがあると終了コード1を返します。
4. 列を追加した場合はDAOのテーブル作成、既存DBの移行、スナップショットへの値設定、旧DBの読込、Viewerへの影響も確認します。これらは生成の対象外です。
5. 列数や仕様を変えた場合はテストの期待値も確認し、関連するインジケーターをMetaEditorでコンパイルします。CSV、生成コード、必要な移行処理を同じ変更に含めます。

   ```powershell
   python -B -m unittest discover -s Scripts/Mstng/Database/Tests/Alert
   python -B -m unittest discover -s Scripts/Mstng/Database/Tests/Common -p test_sqlite_insert_builder.py
   ```

## 観測と共有する時間足項目

生成スクリプトの `FRAME_GROUPS` は、両方の保存先で同じ順序となる9グループを定義します。共通項目の追加・並べ替え時は、[観測DAO](../../../../Include/Mstng/Database/Dao/Observation/ZigZagElliotObservationTimeFrameDao.mqh) のINSERT列順と、M5・H1それぞれの保存対象も確認してください。親波は未設定時のNULL条件が異なるためバインドを分けています。

```powershell
python -B -m unittest discover -s Scripts/Mstng/Database/Tests/Observation/Persistence -p test_m5_observation_guard_contract.py
```

## CSVの読み方

各Entityの中ではCSVの行順が宣言順です。時間足は共通項目とアラート固有項目を分けて宣言します。`bind` が `skip` の行を除いた順序でINSERT列とバインド処理を生成します。SELECTの順序は独立しています。

| 項目 | 意味 |
|---|---|
| field | MQL5のフィールド名 |
| type | `int`、`long`、`double`、`datetime`、`string`。本体の付随情報には `H1RangeWarning` も使用 |
| column | SQLiteの列名。DB列を持たない論理項目は空欄 |
| bind | `value` は通常保存、`epoch` は日時をlongに変換、`skip` は採番IDや別保存の項目 |
| selectOrder | 履歴SELECTの0始まりの連番。履歴で読まない項目は空欄 |
| reader | `value` は型に応じて復元、`flag` は0と1に限定。読まない項目は空欄 |
| comment | Entityに付ける日本語のフィールド説明 |

## 時間足の例外

[AlertTimeFrame.csv](Alert/AlertTimeFrame.csv) には親波の条件付き保存があります。`parent` は親情報が取得済み、`ratioType` は比率種別が空文字以外、`ratio` は比率が取得済みの場合だけバインドします。対象外の列は新規リクエストで未バインドのままにし、SQL NULLを保持します。

読込時の `movement` と `parent` は [TimeFrameReaders.mqh.in](Alert/TimeFrameReaders.mqh.in) の手書き判定を使用します。判定を変更する場合はこのテンプレートを編集し、再生成します。テンプレートでは生成された列番号定数を使用します。旧DBで列自体が不足する場合の補完は引き続き履歴Readerが担当します。
