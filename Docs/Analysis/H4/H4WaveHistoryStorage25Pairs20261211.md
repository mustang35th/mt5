# H4波動履歴：残り25ペアの正式DB登録

完了：2026-12-11 23:53（日本時間）。25ペア・894,424観測すべての69か月正式DB保存・読戻し検証と、共通64か月のNONE／EXCLUDE集計が完了した。AUDJPYで旧DB専用コネクターによる停止が発生したため、修正後に残り24ペアを別バッチで再開した。[再開後の進捗JSON](../../../output/h4-registration-24pairs-20261211-resume/status.json)はDONE。全体の完了件数は、初回のEURJPYの1件と再開バッチの24件の合計。

## 完了結果

2026-12-12に25件の保存検証レポートと50件の追加集計レポートを確認した。保存は全件OK／SOURCE_REPLAY、元DBハッシュ不変、全観測の読戻し一致。追加集計は全件OK、元の集計を保持した。

共通64か月・NONE条件の[全28ペアのH4値幅一覧](H4WavePips28Pairs20210601To20260930.md)も作成した。親波の第1・3・5波、副次波の形状i・iii・v・ラベル変更、連続完了i・iii・vの計280行に、件数・中央値・平均・P75・P90を表示する。採用件数は親波2,282、副次波の形状3,763、連続完了930（種別間は合算しない）。丸め前の値・参照ID・検証情報は[一覧JSON](../../../output/h4-28pair-pips-64months-20261212/result.json)に保存した。

[全28ペアの欠測追加除外比較](H4WaveGapComparison28Pairs20210601To20260930.md)も完了した。親波・副次波の連続完了は全保存統計が不変。副次波の形状は3,763→2,905件となり、858件（22.8%）を除外した。全280波番号区分の前後差と858件の除外根拠は[比較JSON](../../../output/h4-28pair-gap-comparison-20261212/result.json)に保存した。EXCLUDEを形状の主表示候補、NONEを比較用とする提案を記録したが、パネル・メール・閾値の実装変更は行っていない。

[年別の偏り確認](H4WaveYears28Pairs20210601To20260930.md)も完了した。EXCLUDEの全280波番号区分中147区分が64か月全体でも20件未満。20件以上の133区分中41区分では、一つの終点年を外すと中央値またはP90が20%以上変わった（20件・20%は結果整理用で、統計的な合格基準ではない）。両条件・全体区分を含む4,368行の年別統計、各年除外時の統計と参照元を[年別JSON](../../../output/h4-28pair-years-20261212/result.json)に保存した。年末時点の再分析ではなく、最終採用・分類を固定した事後集計。次の表示追加では、集計条件・期間・件数を併記し、閾値への自動採用とは分ける。

その後、[波動パネル・メールへのH4参考統計表示](../../Indicator/Study/ZigZagElliotH4WaveStatistics.md)を追加した。EXCLUDEの親波・副次波形状を組み込みデータで参照し、H1／H4切替と表示中のH4親値幅・参考P50差を表示する。売買条件・H1注意・保存時の閾値は変更していない。

2026-12-12 01:32（日本時間）、[H4 DBの保管・容量整理](H4WaveHistoryStorageMigration20261212.md)を完了した。全28ペアのDBと検証記録159ファイル・123.24 GBを`D:\MT5Research\elliot-frame-wave-history`へ移し、従来の`output/elliot-frame-wave-history`はジャンクションで維持した。ハッシュ、SQLite検査、切替後の168集計の照合後にC側の重複コピーを削除。C空きは実測123.25 GB増加し405.98 GBになった。以下の容量表は移行前の記録。

| 容量（2026-12-12 00:25確認） | bytes | GB（10進） |
|---|---:|---:|
| 今回追加した25ペアのDB | 107,142,774,784 | 107.14 |
| 既存3ペアを含む全28ペアのH4 DB | 123,236,225,024 | 123.24 |
| Cドライブ空き | 176,639,483,904 | 176.64 |

開始時からのCドライブ使用量増加は約120.17 GB。DB以外の成果物や他処理の増減も含む。DB付随のジャーナル等は確認時点で0 bytes。

バッチ側で計測した25ペアの合計は、再構成8,553.622秒、正式保存23,709.478秒、NONE追加集計125.500秒、EXCLUDE追加集計125.187秒。子プロセスの終了確認は5秒間隔のため、特に短い追加集計では待機時間を含む。段階そのものの詳細時間は各保存・集計レポートを参照する。

## 初回停止と再開

初回バッチは日本時間2026-12-11 14:36開始、14:56停止。EURJPYの35,783観測は69か月保存と64か月のNONE／EXCLUDE集計まで完了した。再構成320.142秒、正式保存865.329秒（バッチ側計測）。

AUDJPYは再構成の元DB検証時に`foreign or unsupported database schema`で停止した。元データの破損が確認されたわけではなく、`study_h4_from_saved_points.py`が基本V1のみを受け付ける関数を参照していたことが原因。事前監査・正式保存では既に対応していた識別拡張DBを、再構成処理だけが拒否していた。

`connect_database`と`verify_collection`を既存の`elliot_wave_identity_database`から取得する最小修正を行った。全25元DBが同共通コネクターで読み取り専用接続できること、H4再構成・保存の回帰テスト計22件の成功を確認した。未知のDB形式を許可する変更や元DBの書換えは行っていない。

AUDJPYは成果物・正式DBの作成前に停止しており、残り24ペアを新規保存先のまま再開できた。EURJPYを再登録せず、[初回の進捗・停止記録](../../../output/h4-registration-25pairs-20261211/status.json)を保持する。実装ハッシュは修正に伴って更新され、再開バッチでは更新後のコードを固定している。

## 実行内容

[事前検査済み25ペア](H4SourceAudit25Pairs20261211.md)の既存観測DBを読み取り専用で参照し、各ペアについて次を順番に実行する。

1. 保存価格ポイントからH4親波・副次波を再構成し、全価格・値幅・追跡結果を検証して成果物へ出力する。
2. 69か月（2021-01-01以上〜2026-10-01未満）を正式DBへ保存し、読戻し・元価格再照合まで実施する。成功したRunはREADY／SOURCE_REPLAYとなる。
3. 共通64か月（2021-06-01以上〜2026-10-01未満）のNONEとEXCLUDEを別集計として追加する。元69か月の追跡・集計は保持する。

時刻はMT5サーバー時刻。元の分析失敗や遅延は欠測として引き継ぎ、補完しない。READYは保存・検証完了を示し、欠測なしを意味しない。追加64か月集計の検証区分はINTERNAL、参照する追跡RunはSOURCE_REPLAY。

順序：EURJPY、AUDJPY、NZDJPY、CADJPY、CHFJPY、GBPUSD、AUDUSD、NZDUSD、USDCHF、EURGBP、GBPAUD、GBPCHF、EURAUD、EURCHF、AUDNZD、USDCAD、EURCAD、GBPCAD、AUDCAD、NZDCAD、CADCHF、EURNZD、GBPNZD、AUDCHF、NZDCHF。

既存3ペア（USDJPY・EURUSD・GBPJPY）は今回のキューに含めない。MT5での再収集やパネル・メールへの反映も行わない。

## 保存先と進捗確認

| 内容 | パス |
|---|---|
| 再開24ペアの状態・完了件数・現在の段階・実行PID | `output/h4-registration-24pairs-20261211-resume/status.json` |
| 再開後のペア・段階別コンソールログ | `output/h4-registration-24pairs-20261211-resume/<SYMBOL>-<stage>.log` |
| H4再構成成果物 | `output/h4-saved-points-<SYMBOL>-20210101-20260930-verified/` |
| 正式DB | `output/elliot-frame-wave-history/<SYMBOL>/elliot-frame-wave-history.sqlite` |
| 保存検証と段階別時間 | 同フォルダーの`persistence-69months-verification.json` |
| 保存中の詳細進捗 | 同フォルダーの`persistence-69months-verification.progress.jsonl` |
| 共通64か月の集計 | 同フォルダーの`aggregation-64months-NONE.json`／`aggregation-64months-EXCLUDE.json` |

```powershell
$batchStatus = Get-Content -Raw -LiteralPath output/h4-registration-24pairs-20261211-resume/status.json | ConvertFrom-Json
$batchStatus | Select-Object status, total, current, elapsed_seconds, free_bytes
$batchStatus.completed | Select-Object symbol, run_id, observations, database_bytes
```

進捗JSONは約5秒ごとと段階の切替時に更新する。最初の再構成処理には既存の観測件数ログを使い、正式DB保存では[段階別の進捗・時間](H4WaveHistoryImportProgress20261211.md)も残す。件数が未確定の段階に推測の進捗率は表示しない。

## 実行制御

[順次実行スクリプト](../../../Scripts/Mstng/Analysis/WaveHistory/run_h4_wave_history_batch.py)から既存CLIを呼び出す。集計ルールは変更していない。

- 全25ペアの入力・事前検査結果と新規保存先を確認してから開始する。
- 元DB・既存成果物・既存ペア保存先を上書きしない。再実行する場合は、停止状態を確認して再開対象を明示的に決める。
- 解析コードのハッシュを固定し、段階の開始前に変化があれば停止する。実行中は分析用Python・SQLを編集しない。
- 各段階の開始前に空き40 GiB、実行中は空き20 GiBを下限として確認する。下限に達した場合は停止し、途中成果物を残す。
- 子処理の失敗・照合不一致でキュー全体を停止し、エラーと現在の段階を進捗JSONへ記録する。中途のDBを完了件数に含めない。
- バッチの`completed`には69か月保存と64か月の両条件集計まで完了したペアだけを追加する。各バッチの指定ペアすべてが成功すると`status=DONE`となる。今回の初回バッチはERROR記録を保持し、再開24ペアのバッチがDONEとなった。

開始時のCドライブ空きは約296.8 GB。初回開始14:36から全件完了23:53までは約9時間17分で、初回停止後の修正・再開待ち時間も含む。

起動時に、子処理失敗で後続へ進まないこと、空き容量不足で開始しないこと、既存保存先を保護することの3項目を模擬確認した。新たなMQL5変更はない。
