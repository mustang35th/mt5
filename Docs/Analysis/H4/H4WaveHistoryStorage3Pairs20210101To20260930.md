# H4保存DB：3ペア・69か月の登録完了

確認日：2026-12-11

## 結果

[USDJPYの登録・検証](H4WaveHistoryStorageUSDJPY20210101To20260930.md)に続き、EURUSD・GBPJPYの69か月成果物を通貨ペア別のELFW DBへ保存した。両ペアとも35,783観測について保存前の再計算とDB読戻し後の再計算が一致し、Run 1をREADY／SOURCE_REPLAYにした。

| ペア | 対象Run | 観測 | 採用親波 | 副次波・形状 | 副次波・連続完了 | GAP観測 |
|---|---:|---:|---:|---:|---:|---:|
| USDJPY（前回完了） | 3 | 35,783 | 96 | 123 | 35 | 8 |
| EURUSD（今回） | 1 | 35,783 | 93 | 127 | 38 | 13 |
| GBPJPY（今回） | 1 | 35,783 | 87 | 145 | 29 | 39 |

期間は2021.01.01 00:00以上〜2026.10.01 00:00未満（MT5サーバー時刻）、H4分析／H1観測。副次波の形状と連続完了は採用条件が異なるため合算しない。元観測の欠測等を保持するため、3ペアとも`data_quality=PARTIAL`。RunのREADYは保存・検証の完了を示し、欠測なしを意味しない。

今回USDJPYのインポートは再実行していない。表のUSDJPYは前回の検証記録による。MT5での再収集、インジケーター・パネル・メールへの反映は実施していない。

## 入出力

`<SYMBOL>`は`EURUSD`または`GBPJPY`。

- 入力成果物：`output/h4-saved-points-<SYMBOL>-20210101-20260930-verified/`
- 元DB：`output/elliot-parent-history-3pairs-20210101-20260930/<SYMBOL>/elliot-wave-history.sqlite`
- 保存先：`output/elliot-frame-wave-history/<SYMBOL>/elliot-frame-wave-history.sqlite`
- 対象Run：各DBのRun 1、READY／SOURCE_REPLAY。今回の2ペアは新規DBで、各DBに1 Runのみ存在することも確認した。

USDJPYのDBには3か月試行も残っているため、3ペアを扱う際はRun番号を一律にしない。

```sql
-- EURUSD・GBPJPY用。USDJPYの69か月結果は r.id = 3。
SELECT a.sample_type, s.group_json, s.sample_count, s.median, s.mean, s.p75, s.p90
FROM frame_statistics s
JOIN frame_aggregation_runs a ON a.id = s.aggregation_run_id
JOIN frame_tracking_runs r ON r.id = a.run_id
WHERE r.id = 1 AND r.status = 'READY' AND a.status = 'READY'
ORDER BY a.id, s.id;
```

## 保存件数

| 項目 | EURUSD | GBPJPY |
|---|---:|---:|
| 元観測参照／H4観測 | 35,783／35,783 | 35,783／35,783 |
| 正常観測 | 35,770 | 35,744 |
| 親波キー | 426 | 445 |
| 親候補／識別解決（各） | 1,139,280 | 1,091,259 |
| 副次波キー | 204 | 230 |
| 副次波候補 | 600,297 | 798,352 |
| 追跡イベント | 34,026 | 34,200 |
| 欠測履歴 | 26 | 78 |
| 波番号等の変更候補 | 278 | 229 |
| 初回完了 | 353 | 377 |
| 集計Run | 3 | 3 |
| 採否明細 | 768 | 835 |
| 形状と副次波キーの関連 | 146 | 170 |
| 統計行 | 107 | 107 |

追跡イベントの内訳はEURUSDが親24,555・副次波9,471、GBPJPYが親22,804・副次波11,396。欠測履歴は同じGAP観測を親・副次波でそれぞれ記録するため、GAP観測数の2倍になる。

親波・副次波の連続完了標本に欠測影響ありの採用は0件。形状標本は既存ルールを維持し、欠測影響ありをEURUSDで14件、GBPJPYで32件含む。今回、形状標本の追加除外や共通64か月への絞込みは実施していない。

## 親波の保存統計

通常pips。表示は小数第1位に四捨五入、DBにはDecimal値を保存。EURUSDのpipsとGBPJPYのpipsを同じ金額とは解釈しない。

| ペア | 波動 | 件数 | 中央値（P50） | 平均 | P75 | P90 |
|---|---|---:|---:|---:|---:|---:|
| EURUSD | 第1波 | 47 | 195.8 | 228.1 | 273.0 | 398.1 |
| EURUSD | 第3波 | 32 | 193.4 | 246.6 | 296.8 | 380.0 |
| EURUSD | 第5波 | 14 | 177.9 | 201.7 | 240.5 | 270.1 |
| GBPJPY | 第1波 | 51 | 371.8 | 482.6 | 592.7 | 882.9 |
| GBPJPY | 第3波 | 23 | 398.0 | 507.0 | 601.1 | 1,018.9 |
| GBPJPY | 第5波 | 13 | 338.5 | 344.0 | 439.8 | 487.6 |

既存`summary.json`の件数・平均・中央値・P25・P75・P90とも比較し、浮動小数点丸めの差を除いて一致した。統計行には副次波、親番号別、方向別、終点年別も含む。GBPJPYの副次波・連続完了iは0件で統計値NULL。値幅0として扱わない。

## 容量・処理時間

| ペア | インポート全体 | DBの実ファイル容量 |
|---|---:|---:|
| EURUSD | 979.303秒（約16分19秒） | 4,554,178,560 bytes（約4.55 GB） |
| GBPJPY | 1,076.138秒（約17分56秒） | 5,083,766,784 bytes（約5.08 GB） |
| 今回の2ペア合計 | 2,055.441秒（約34分15秒） | 9,637,945,344 bytes（約9.64 GB） |

EURUSD→GBPJPYの順に実行。時間は元DB検証・保存前再計算・登録・読戻し・元価格再照合を含む。合計は各インポートの計測値の和で、準備・追加確認・文書化の時間を含まない。段階別の厳密な計測は今回も行っていない。

両ペアは新規DBのため、ファイル容量がそのまま今回の増加量。USDJPYの前回DB（3か月試行を含む6,441,123,840 bytes）と合わせた3 DBの容量は16,079,069,184 bytes（約16.08 GB）。候補・証拠の数によって容量が変わるため、残り25ペアの容量はこの3ペアだけから確定しない。

## 検証記録

- 保存前と読戻し後の両方で元価格ポイントから再分析し、全観測・追跡・採否が一致した。
- DB整合性・外部キー、初回完了、前後のイベント候補、親子関係、欠測影響、形状関連、価格由来のDecimal統計を確認した。
- 元DBは読み取り専用で、各処理の前後でSHA-256が一致した。
- コード・SQLはUSDJPYの検証時から変更していない。保存時と追加確認時に実装ハッシュの一致を確認した。
- 今回は初回登録の実データ検証。中断再開・同一入力再利用・11件の回帰テストは[3か月検証](H4WaveHistoryStoragePilot20260701To20260930.md)の結果を参照し、今回の長期2ペアでは再実行していない。

| 元DB | 処理前後で一致したSHA-256 |
|---|---|
| EURUSD | `97c33c68c5f70c67628bea12ecacbd95ed7afc9f8ea707abd3db86cc5e04053f` |
| GBPJPY | `b353f2b7266bb7e0755a19f2f88ec383b84f6d7dbc354c9acb47c13d9b45e403` |

- EURUSD：[実行前](../../../output/elliot-frame-wave-history/EURUSD/before-69months.json)／[保存・SOURCE_REPLAY](../../../output/elliot-frame-wave-history/EURUSD/persistence-69months-verification.json)／[件数・統計・容量](../../../output/elliot-frame-wave-history/EURUSD/storage-69months-measurement.json)
- GBPJPY：[実行前](../../../output/elliot-frame-wave-history/GBPJPY/before-69months.json)／[保存・SOURCE_REPLAY](../../../output/elliot-frame-wave-history/GBPJPY/persistence-69months-verification.json)／[件数・統計・容量](../../../output/elliot-frame-wave-history/GBPJPY/storage-69months-measurement.json)

## 次の作業

[共通64か月の追加集計](H4WaveHistoryAggregation64Months20210601To20260930.md)と[欠測影響の追加除外比較](H4WaveHistoryGapComparison64Months20210601To20260930.md)は3ペアとも完了した。

[段階別の進捗・処理時間](H4WaveHistoryImportProgress20261211.md)の実装と3か月データでの再開・再利用検証、その後の[残り25ペアの正式DB登録](H4WaveHistoryStorage25Pairs20261211.md)も完了した。次は全28ペアの集計結果と処理時間を比較する。

MQL5変更はなく、MetaEditorコンパイルは対象外。
