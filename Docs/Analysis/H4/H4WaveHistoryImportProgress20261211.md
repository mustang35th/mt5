# H4波動履歴：段階別の進捗・処理時間

実施日：2026-12-11。残り25ペアの正式DB登録に先立ち、Pythonインポーターの進捗と段階別計測を追加した。USDJPY・2026年7〜9月の1,584観測で中断・再開・READY再利用を検証した。

## 表示と保存

対象は[persist_elliot_frame_wave_history.py](../../../Scripts/Mstng/Analysis/WaveHistory/persist_elliot_frame_wave_history.py)。実行ターミナルへ表示し、JSONLへ逐次保存する。MT5のツールボックス表示は対象外。

- 成果物・元DBのハッシュ、元観測検証、保存前再計算、参照・キー登録、観測保存、追跡・集計保存、読戻し・元価格再照合を区別する。
- 開始・終了は毎回出力し、処理中は既定5秒間隔。`--progress-seconds`で変更できる。
- 件数が分かる段階では処理済み／総数・割合を表示する。ハッシュはバイト数。割合は各段階の進捗であり、インポート全体の完了率ではない。
- 総量が分からないSQL検証は割合を表示せず、経過時間を記録する。SQLiteのVM実行中に通知するため、I/Oやロック待機中の定期出力は保証しない。通常のループも処理単位の完了時に出力する。
- 終了状態は`DONE`、意図的な途中保存は`CHECKPOINT`、例外は`ERROR`、Ctrl+Cは`INTERRUPTED`。例外時もCLIのレポートに失敗段階・エラー・それまでの計測を残し、異常終了する。強制終了や電源断では最終レポートは保証されない。

```text
[INFO] H4 observations_save START 300/1584 observations (18.9%) stage=0.0s total=12.1s
```

JSONLには`parent_id`で段階の親子関係、件数、状態、段階・全体の経過秒を記録する。最終レポートの`timings`は子処理を含む`elapsed_seconds`と、直接の子段階を差し引いた`exclusive_seconds`を持つ。親子の`elapsed_seconds`を単純合計すると二重計上になる。

進捗の実装は[elliot_frame_wave_progress.py](../../../Scripts/Mstng/Analysis/WaveHistory/elliot_frame_wave_progress.py)。計測情報をRunの判定設定・検証内容へ混ぜず、ログ間隔を変更しても同一Runを再利用できる。

## 実行方法

例は検証用DBを使う。レポートとログには未使用のパスを指定する。

```powershell
python -X utf8 -B Scripts/Mstng/Analysis/WaveHistory/persist_elliot_frame_wave_history.py `
  --bundle output/h4-saved-points-USDJPY-20260701-20260930-verified `
  --database output/h4-progress-pilot-20261211/elliot-frame-wave-history.sqlite `
  --report output/h4-progress-pilot-20261211/next-check.json `
  --progress-seconds 5
```

上記は`next-check.progress.jsonl`を自動作成する。任意の保存先は`--progress-log`で指定する。別のPowerShellから確認する場合：

```powershell
Get-Content -LiteralPath output/h4-progress-pilot-20261211/next-check.progress.jsonl -Tail 10 -Wait
```

## 実データ検証

既存3ペアの正式DBと分けた検証用DBで実施。元DBのSHA-256は各処理前後で一致した。

| 実行 | 結果 | 全体時間 |
|---|---|---:|
| 300観測で途中保存 | Run 1、BUILDING、300／1,584、CHECKPOINT | 14.762秒 |
| 同じRunの再開 | 1,584観測、SOURCE_REPLAY、読戻し一致 | 36.664秒 |
| ログ間隔を1秒から2秒へ変更して再実行 | Run 1を再利用、DBファイルのSHA-256不変 | 23.438秒 |

採用件数は親波5、副次波の形状5、副次波の連続追跡1。親キー43・副次波キー34、イベント583・342が再現された。再開・再利用の実装ハッシュも現在のコードと一致した。

再開時の主要段階（子処理込み。表の「最終処理」とその内訳は重複する）：

| 段階 | 秒 |
|---|---:|
| 元観測の検証 | 2.489 |
| 保存前の再計算・照合 | 8.640 |
| 保存済み300観測の読戻し | 0.730 |
| 残り1,284観測の保存 | 12.961 |
| 最終処理全体 | 11.621 |
| 最終処理内：DB整合性・関係検証 | 0.616 |
| 最終処理内：読戻し・元価格再照合 | 10.698 |

各実行で全段階の排他的時間の合計と全体時間が一致することを確認した。これは3か月の計測結果であり、69か月の所要時間や高速化効果の評価ではない。

回帰テストは計26件成功（進捗7件、期間集計・既存保存19件）。通知間隔、親子計測、失敗・中断、途中保存・再開件数、SQL通知解除、SHA-256、CLI失敗記録、および既存の保存・集計仕様を確認した。MQL5の変更はなく、MetaEditorコンパイルは対象外。

検証記録：

- [途中保存](../../../output/h4-progress-pilot-20261211/checkpoint.json)／[再開](../../../output/h4-progress-pilot-20261211/resumed.json)／[再利用](../../../output/h4-progress-pilot-20261211/reuse.json)
- [再開時の進捗JSONL](../../../output/h4-progress-pilot-20261211/resumed.progress.jsonl)／[DB不変・計測整合性確認](../../../output/h4-progress-pilot-20261211/progress-verification.json)

## 次の作業

この計測検証時点では25ペアの登録は開始していない。その後、[残り25ペアの正式DB登録](H4WaveHistoryStorage25Pairs20261211.md)も完了した。次は記録した段階別時間の比較と全28ペアの集計結果の確認を行う。

実装ハッシュはRunの識別に含まれるため、旧実装の正式3ペアDBへ今回のインポーターを実行すると新しいRunになる。正式3ペアの69か月再登録は行っていない。計測間隔だけの変更ではRunは増えない。
