# H4保存DB：共通64か月の追加集計

確認日：2026-12-11

## 実装と結果

検証済みの全期間追跡Runを再利用し、2021.06.01 00:00以上〜2026.10.01 00:00未満（MT5サーバー時刻）の集計を別の`frame_aggregation_runs`へ追加した。元の69か月集計・波動・初回完了・分類は保持する。今回の実行条件は`gap_filter=NONE`。

| ペア | 親波：69→64か月 | 副次波・形状：69→64か月 | 副次波・連続完了：69→64か月 |
|---|---:|---:|---:|
| USDJPY | 96→90 | 123→113 | 35→33 |
| EURUSD | 93→85 | 127→115 | 38→35 |
| GBPJPY | 87→78 | 145→138 | 29→26 |

これは期間の絞込みによる差。副次波の形状と連続完了は合算しない。この記録の実行条件はNONE。その後、[欠測影響を追加除外した実データ比較](H4WaveHistoryGapComparison64Months20210601To20260930.md)も完了し、EXCLUDEを別集計として保存した。

## 期間と採否の扱い

- 元collection全期間の追跡結果を使い、2021年6月から追跡をやり直さない。
- 初回完了の値幅区間の**終点**と、**初回完了を観測した時刻**の両方が指定期間内であることを要求する。開始は含み、終了は含まない。
- 起点が指定期間より前でも、そのことだけでは除外しない。起点から初回完了確認までの欠測根拠は全期間のまま保持する。
- 元集計で除外された標本を採用へ戻さない。元の理由に`END_OUTSIDE_AGGREGATION_PERIOD`、`COMPLETION_OUTSIDE_AGGREGATION_PERIOD`を必要に応じて追加する。未完了は元の未完了理由を残す。
- `EXCLUDE`では`gap_exposed=1`の標本へ`GAP_EXPOSED_AGGREGATION_FILTER`を追加する。`NONE`も元の連続完了ルールの欠測除外は維持する。
- 同じ形状に属する副次波・解釈・ラベル変更・親番号・初回完了参照を複製して関連付ける。64か月内の解釈だけを拾って再分類しない。
- 分類時点は元の最終分類時点を保持する。年別は採用標本の終点年で分け、合計が64か月の採用件数に一致する。各年末時点で利用できた統計ではない。

## 保存条件と再実行

追加集計のポリシーは`FRAME_PERIOD_AGGREGATION_V1`。期間・欠測フィルター・元集計IDと内容ハッシュ・追跡Runハッシュ・source binding・実装ハッシュを設定へ保存する。元の採用ポリシーと分類時点も残す。

スキーマV1と既存のREADY保護トリガーは変更しない。3標本種別の追加は1トランザクションとし、途中失敗時は全追加分をロールバックする。読戻し・参照・統計が一致した後にREADYとする。同じ設定の再実行は既存集計を検証して再利用し、更新・二重登録しない。

追加集計の検証区分は`INTERNAL`。元の追跡Runは`SOURCE_REPLAY`済みだが、追加集計時に元価格DBの再分析を行ったとは扱わない。

元のインポーターには「各標本種別の集計は1件」という前提があったため、`initial_parameters()`／`initial_aggregations()`で元の全期間設定を特定するよう修正した。`restore_result()`／`verify_relations()`は元集計を対象とし、追加集計は新ツール自身で検証する。インポート実装のハッシュは変わるため、既存Runへの追加には下記の新CLIと明示的なRun IDを使用する。全観測の再インポートは不要。

## 実行方法と参照ID

```powershell
python -X utf8 -B Scripts/Mstng/Analysis/WaveHistory/aggregate_elliot_frame_wave_history.py --database output/elliot-frame-wave-history/USDJPY/elliot-frame-wave-history.sqlite --run-id 3 --start 2021-06-01 --end-exclusive 2026-10-01 --gap-filter NONE --report output/elliot-frame-wave-history/USDJPY/recheck-64months.json
```

`--report`には未作成のファイルを指定する。期間の初期値は上記64か月。既存DB・検証済みREADY Runが必須で、元collectionを超える期間、空期間、不明な欠測フィルターは拒否する。任意のサーバー時刻期間を指定でき、64か月以外も別設定として扱う。

| ペア | 追跡Run | 親波集計ID | 副次波・形状集計ID | 副次波・連続完了集計ID |
|---|---:|---:|---:|---:|
| USDJPY | 3 | 7 | 8 | 9 |
| EURUSD | 1 | 4 | 5 | 6 |
| GBPJPY | 1 | 4 | 5 | 6 |

集計IDは各ペアDB内の値。表示側は追跡Runだけで全集計を合算せず、集計IDまたは設定ハッシュで選択する。

## 親波の中央値

通常pips、小数第1位に四捨五入。詳細の平均・P25・P75・P90・最小・最大・副次波統計はDBと実行レポートに保存する。

| ペア | 第1波：件数／中央値 | 第3波：件数／中央値 | 第5波：件数／中央値 |
|---|---:|---:|---:|
| USDJPY | 50／306.3 | 27／329.9 | 13／475.8 |
| EURUSD | 44／199.4 | 28／187.8 | 13／184.7 |
| GBPJPY | 46／369.9 | 21／463.1 | 11／354.3 |

GBPJPYの副次波・連続完了iは0件で統計値NULL。値幅0ではない。

## 容量・時間・検証

| ペア | 追加処理の所要時間 | DB増加量 |
|---|---:|---:|
| USDJPY | 0.252秒 | 2,646,016 bytes |
| EURUSD | 0.201秒 | 2,113,536 bytes |
| GBPJPY | 0.208秒 | 2,396,160 bytes |

追加量は合計7,155,712 bytes（約7.16 MB）。観測・候補・追跡を再保存せず、採否・形状関連・統計だけを追加する。上記時間は元価格の再分析や、別途行った全期間読戻し・DBファイルハッシュ検証の時間を含まない。

- 追加後も元69か月の`restore_result()`が既存`result.json`と全件一致した。
- 別の検証処理で元成果物の採用標本を終点・初回完了時刻から絞り、採用キー集合が完全一致した。
- 始終点価格からDecimal値幅を再計算し、中央値・P75・P90、終点年別件数の合計が一致した。
- 3ペアとも同じ条件の再実行で同じ集計IDを再利用し、DBファイルのSHA-256が変わらなかった。
- 追加8テスト＋既存11テスト、計19件成功。開始／終了境界、既存除外・未完了・ラベル変更の保持、欠測追加除外の分離、0件NULL、初期集計との併存、再利用、未検証Run拒否、途中失敗の全件ロールバックを確認した。

```powershell
python -X utf8 -B Scripts/Mstng/Analysis/Tests/Aggregate/test_aggregate_elliot_frame_wave_history.py
```

記録：

- USDJPY：[追加集計](../../../output/elliot-frame-wave-history/USDJPY/aggregation-64months-NONE.json)／[独立照合・再利用](../../../output/elliot-frame-wave-history/USDJPY/aggregation-64months-verification.json)
- EURUSD：[追加集計](../../../output/elliot-frame-wave-history/EURUSD/aggregation-64months-NONE.json)／[独立照合・再利用](../../../output/elliot-frame-wave-history/EURUSD/aggregation-64months-verification.json)
- GBPJPY：[追加集計](../../../output/elliot-frame-wave-history/GBPJPY/aggregation-64months-NONE.json)／[独立照合・再利用](../../../output/elliot-frame-wave-history/GBPJPY/aggregation-64months-verification.json)

MQL5変更はなくMetaEditorコンパイルは対象外。EXCLUDEの保存・比較は[別記録](H4WaveHistoryGapComparison64Months20210601To20260930.md)を参照。[段階別の進捗・所要時間](H4WaveHistoryImportProgress20261211.md)も実装・検証済み。[残り25ペアの正式DB登録](H4WaveHistoryStorage25Pairs20261211.md)も完了し、次は全28ペアの集計結果を比較する。
