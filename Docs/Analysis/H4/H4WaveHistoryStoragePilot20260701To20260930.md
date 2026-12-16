# H4保存処理の実装・USDJPY 3か月再現検証

確認日：2026-12-11

## 結果

[保存仕様V1](H4WaveHistoryStorageSpec.md)のスキーマ、元観測参照登録、H4候補・追跡・初回完了・採否・統計の保存と読戻しを実装した。USDJPY・2026年7〜9月の全1,584観測について、DBから復元した内容を元価格で再分析し、既存の検証済み結果と一致した。

元のH1観測DB・追跡実装・インジケーターには変更を加えていない。今回の実データ検証は3か月のみで、69か月・3ペア・残り25ペアの正式DB登録はまだ実行していない。

| 項目 | 検証済みRunの保存件数 |
|---|---:|
| 元観測参照／H4観測 | 1,584／1,584 |
| 親波キー | 43 |
| 親候補／識別解決 | 35,623／35,623 |
| 副次波キー | 34 |
| 副次波候補 | 39,163 |
| 追跡イベント | 親583＋副次波342＝925 |
| 初回完了 | 親28＋副次波33＝61 |
| 集計Run | 親連続完了・副次波形状・副次波連続完了の3種類 |
| 採否明細 | 親43＋副次波連続34＋形状33＝110 |
| 統計行 | 57 |

## DBから再現した採用標本

通常pips。小数第1位表示。副次波の形状と連続完了は合算しない。

| 区分 | 波動 | 採用件数 | 中央値 |
|---|---|---:|---:|
| 親波 | 第1波 | 3 | 750.3 |
| 親波 | 第3波 | 2 | 445.6 |
| 親波 | 第5波 | 0 | — |
| 副次波・形状 | i | 2 | 273.7 |
| 副次波・形状 | iii | 2 | 168.5 |
| 副次波・形状 | v | 1 | 117.6 |
| 副次波・形状 | CHANGED | 0 | — |
| 副次波・連続完了 | iii | 1 | 238.0 |

全識別・イベント・初回完了の種類と時刻・値幅・採否・全除外理由・形状構成員を元成果物と照合した。さらにDBの候補表から観測JSONを復元し、元DBのH4ポイントから抽出・追跡を再実行して一致を確認した。入力JSONの要約を保存して返すだけの検証ではない。

統計は採用明細の始終点価格・保存pipサイズからDecimalで再計算する。DBの中央値・平均・百分位は丸め前の10進文字列、0件の統計はNULL。親第5波の件数0も確認した。

## 保存・再開・再利用

- DB：`output/elliot-frame-wave-history/USDJPY/elliot-frame-wave-history.sqlite`
- 公開対象：**tracking Run 2、READY、SOURCE_REPLAY**。元データ品質はREADY。
- 修正版Run 2を300観測で中断し、同じRunを再開して1,584観測まで保存した。
- 再実行は`reused=true`となり、全17テーブルの件数と派生DBのSHA-256が変わらなかった。
- 開発中のRun 1は読戻しSQLの修正前に中断した未公開試行。FAILED／INTERNALとして残し、表示・集計対象にしない。Run番号が最小・最大という理由だけで公開対象を選ばず、状態と設定で指定する。
- 元DBのSHA-256は処理前後とも`cd4687e7ccde67625b496de78da7aa8ec54bad227333dbbfb0b36b69624b8a37`で一致。

初回完了はUPDATE・DELETE禁止。READYの参照・候補・イベント・集計は変更禁止。別Run・別時間足・別観測の誤った参照は複合外部キーで拒否する。親候補が見つからない副次波は親番号・起点・元親キーを残し、親FKをNULLにする。架空の親標本を作らない。

親の完了根拠は元H4ポイント行一覧と完了証拠の行参照、区間値を保存し、後続点の詳細は元DBから照合する。副次波は既存出力の始終点・後続点等の証拠を保存する。全価格payloadは複製しないため、元ポイントの再照合には元DBが必要。保存済み採否・統計は派生DBから取得できる。

## 容量・処理時間

| 測定 | 結果 |
|---|---:|
| Run 2の300観測からの再開〜公開 | 35.759秒 |
| 同じ入力の再検証・再利用 | 23.393秒 |
| 派生DBの実ファイル（開発中Run 1も含む） | 375,672,832 bytes（約375.7 MB） |
| READY Runのみの一時バックアップをVACUUMした容量 | 188,329,984 bytes（約188.3 MB） |

処理時間は元DB再検証・価格再照合・追跡再計算を含む実測で、純粋なINSERT時間ではない。最初の300観測の処理時間は再開時間に含めていない。

容量測定はSQLite backup APIで一時コピーを作り、未公開FAILED Runだけをそのコピーから除いて測った。元の派生DBは変更せず、一時コピーは整合性・外部キー検査後に破棄した。公開Runの容量は圧縮JSONLより大きいため、69か月・全ペアの容量を推測だけで確定しない。次の期間拡張で実測する。

## 実装ファイル

| ファイル | 役割 |
|---|---|
| [elliot_frame_wave_history_schema.sql](../../../Scripts/Mstng/Analysis/WaveHistory/elliot_frame_wave_history_schema.sql) | ELFW・V1、17テーブル、複合FK、初回完了固定 |
| [elliot_frame_wave_database.py](../../../Scripts/Mstng/Analysis/WaveHistory/elliot_frame_wave_database.py) | スキーマ照合、READYの変更禁止、Decimal正規化 |
| [replay_elliot_frame_wave_history.py](../../../Scripts/Mstng/Analysis/WaveHistory/replay_elliot_frame_wave_history.py) | 成果物ハッシュ・元観測検証、元価格からの抽出と追跡の再実行 |
| [persist_elliot_frame_wave_history.py](../../../Scripts/Mstng/Analysis/WaveHistory/persist_elliot_frame_wave_history.py) | 登録、中断再開、候補・追跡・集計保存、DB読戻し、同一Run再利用 |
| [test_persist_elliot_frame_wave_history.py](../../../Scripts/Mstng/Analysis/Tests/Persistence/test_persist_elliot_frame_wave_history.py) | DB制約・改変拒否・正確な統計等の11テスト |

保存Runの識別には入力ハッシュ・元source binding・時間足・設定・実装ハッシュを含める。実装が変わった場合は別Runになり、READYを上書きしない。SQLの読戻し検索にはRun IDと観測IDの両方を渡して複合索引を使う。

初版CLIは、検証済み成果物の元期間全体を3標本種別に保存する。期間変更・欠測影響除外の追加集計CLI、パネル表示用出力はまだ実装していない。観測中断の検証用`stop_after`はPython関数の引数であり、通常CLIには公開しない。

## 再実行・DBの読取例

```powershell
python -X utf8 -B Scripts/Mstng/Analysis/WaveHistory/persist_elliot_frame_wave_history.py --bundle output/h4-saved-points-USDJPY-20260701-20260930-verified --database output/elliot-frame-wave-history/USDJPY/elliot-frame-wave-history.sqlite --report output/elliot-frame-wave-history/USDJPY/recheck.json
python -X utf8 -B Scripts/Mstng/Analysis/Tests/Persistence/test_persist_elliot_frame_wave_history.py
```

`--report`は未作成のファイルを指定する。元DBを移設した場合は`--source`で指定できるが、検証済み成果物に記録された元DBハッシュと一致する必要がある。元DBそのものを保存先に指定することは拒否する。

```sql
SELECT a.sample_type, s.group_json, s.sample_count, s.median, s.mean, s.p75, s.p90
FROM frame_statistics s
JOIN frame_aggregation_runs a ON a.id = s.aggregation_run_id
JOIN frame_tracking_runs r ON r.id = a.run_id
WHERE r.id = 2 AND r.status = 'READY' AND a.status = 'READY'
ORDER BY a.id, s.id;
```

## 検証記録

- [300観測での中断点](../../../output/elliot-frame-wave-history/USDJPY/checkpoint-verified.json)
- [保存・SOURCE_REPLAYの検証](../../../output/elliot-frame-wave-history/USDJPY/persistence-verification.json)
- [同一Runの再利用](../../../output/elliot-frame-wave-history/USDJPY/reuse-verification.json)
- [二重登録なし・派生DBハッシュ不変](../../../output/elliot-frame-wave-history/USDJPY/idempotency-verification.json)
- [容量・一時バックアップ整合性](../../../output/elliot-frame-wave-history/USDJPY/storage-measurement.json)

回帰テスト11件は、別Run・時間足の混入、別観測の完了根拠、初回完了固定、READY保護、元観測登録の不変性、親候補なしの副次波、トランザクション中断、Decimal統計と0件、改変成果物・異種DB・改変スキーマの拒否を確認した。実データでは中断再開・再利用・元価格再照合を別途確認した。

MQL5変更はないためMetaEditorコンパイルは対象外。その後、[3ペアの69か月成果物の登録・再現検証](H4WaveHistoryStorage3Pairs20210101To20260930.md)を完了した。次は共通64か月の追加集計、残り25ペアの順に展開する。
