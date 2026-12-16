# GMO対象外ペア：2021年初のH1履歴確認

作成日：2026-12-08

## 現在の状態

USDCADの短期確認は完了。239観測すべて正常で、基準時刻との差・許容遅延超過・分析失敗・価格照合不一致は0件。Dドライブの専用DBへの保存・読み戻し・整合性確認も完了した。

EURCAD・GBPCAD・AUDCAD・GBPNZD・AUDCHFも、収集済み長期CSVの2021年初部分を確認し、各239観測・合計1,195観測すべて正常だった。この5ペアは独立した短期テストの再実行ではなく、保存済み観測の部分検証として区別する。

開始時は画面操作環境の初期化が`failed to write kernel assets (os error 3)`で失敗したため、ユーザーが検証用MT5で実行した。以下の開始手順は再実行用として保持する。

対象区分はリポジトリーの`SymbolNameInfoAll::setGmo()`に基づく。価格ソースはOANDA MT5。既存GMO対象ペアのDB検証キューとは別の実行計画・出力先を使用し、進行中のキューを変更しない。

## 確認条件

| 項目 | 設定 |
|---|---|
| 銘柄 | USDCAD |
| EA | `Analysis\ElliotAsOfProbeTiming.ex5` v1.13 |
| 時間足・モデル | H1・1分足OHLC |
| テスター期間 | 2011.01.01〜2026.10.01 |
| 保存対象 | 2021-01-04 01:00以上〜2021-01-16 00:00未満、サーバー時刻 |
| 比較基準 | 既存EURUSDの239観測の時刻集合 |
| 最大取得本数・Wave数 | 200000・5 |
| 許容遅延・時間計測 | 60秒・有効 |
| 最適化・ビジュアル | なし |

テスター開始を2011年とするのはMN1など上位足の履歴準備のため。長期収集用SETのままでは保存期間が異なるため、必ず短期確認用SETを読み込む。銘柄はSETとは別に設定する。

EAのSHA-256は`bc3757fd9bacf7290d30df24ff0d68134e70cb9f04b24011c77abd02b998b55f`で、69か月収集に使用した検証済みバイナリーと一致。製品コードの変更・再コンパイルは行っていない。専用SETはUTF-16で保存し、INIとの全6入力の一致を確認した。

## 開始手順

1. 検証用「OANDA MetaTrader 5-Codex」のストラテジーテスターで、EAを`ElliotAsOfProbeTiming`、銘柄をUSDCADへ設定する。
2. H1・1分足OHLC・2011.01.01〜2026.10.01・最適化なし・ビジュアルなしを確認する。
3. パラメーターで[USDCAD.readiness2021.set](../../../output/elliot-nongmo-year-start-readiness-2021/USDCAD.readiness2021.set)を読み込む。
4. スタートを押す。完了後、実行ログ・出力索引・完了記録を照合する。

## 完了後の検証

開始・入力・終了ログから実行を特定する。239件という件数だけで合格にせず、期待する観測時刻との差、MN1・W1・D1・H4・H1の履歴状態・分析結果・OHLC照合、DB保存後の読み戻し・整合性・外部キーを確認する。許容遅延超過や履歴不足は別に記録し、条件を緩めて成功扱いにしない。この短期確認だけで69か月全体の欠測なしとは判断しない。

研究DB・検証結果の実体は`D:\MT5Research\elliot-nongmo-year-start-readiness-2021\USDCAD`に保存する。C側の`output/elliot-nongmo-year-start-readiness-2021/USDCAD`はジャンクションで維持する。元CSVはMT5 Common Files、処理スクリプトと実行計画はリポジトリー側に保持する。

- [実行計画・基準時刻・開始前ログ位置](../../../output/elliot-nongmo-year-start-readiness-2021/plan.json)
- [USDCAD用INI](../../../Scripts/Mstng/Analysis/BacktestPresets/Readiness/ElliotAsOfProbe.USDCAD.readiness2021.ini)
- [既存15ペアの短期確認](H1GmoHistoryReadiness2021.md)

USDCADの短期確認準備時点では他9ペアは候補のみだった。その後、10ペアの長期収集が完了し、うち5ペアの2021年初部分を以下のとおり確認した。他4ペアの初期分析失敗は[長期収集記録](H1NonGmoWaveHistory20210101To20260930.md)へ記録している。

## USDCADの確認結果（2026-12-08）

実行接頭辞は`elliot-series-USDCAD-1609722000-388137750-`。準備時に記録したログ位置以降から実行を一意に特定し、EA v1.13・USDCAD・H1・1分足OHLC・テスター期間・全6入力を確認した。12:15:18.892の正常終了と`TIMING END observations=239 valid=true`が一致した。テスター報告の所要時間は4.047秒で、DB検証時間は別。

| 確認項目 | 結果 |
|---|---|
| 観測・内容検証 | 239件中239件正常、失敗0件 |
| 期待時刻との比較 | 欠落0件・想定外0件 |
| 許容遅延超過 | 0件 |
| MN1・W1・D1・H4・H1の分析 | 各239件すべて`OK` |
| 同5時間足のOHLC照合 | 各239件すべて`MATCH` |
| 履歴状態 | W1〜H1は各239件`READY`、MN1は既存仕様上`NOT_REQUIRED` |
| DB読み戻し・整合性 | `OK`・`ok`、外部キー違反0件 |
| 保存形式 | `MONTHLY_V1`、月別CSV4ファイルと管理・計測記録 |
| 元CSV・基準DB | 検証前後のハッシュ不変を確認 |

DB整合性の初回判定では、`sqlite3.Row`をタプルと直接比較した検証スクリプトの誤りで停止した。タプルへ変換して比較するよう修正し、既存DBのsource hashと全manifestが同一であることを確認して再検証した。DB・収集データの不整合ではなく、再収集や既存観測の上書きは行っていない。

この結果でUSDCADの2021年初の分析準備を確認できた。次は同じ分析条件で69か月収集へ進める。全期間の欠測・採用波動数は長期データで別途検証する。

- [検証結果](../../../output/elliot-nongmo-year-start-readiness-2021/USDCAD/audit.json)
- [実行ログ](../../../output/elliot-nongmo-year-start-readiness-2021/USDCAD/tester-evidence.log)
- [入力ファイルmanifest](../../../output/elliot-nongmo-year-start-readiness-2021/USDCAD/source-manifest.json)
- [計測結果](../../../output/elliot-nongmo-year-start-readiness-2021/USDCAD/collection-timing.json)

## 分析失敗のない5ペア：長期CSVの2021年初部分を確認（2026-12-08）

対象期間は既存短期確認と同じ2021-01-04 01:00以上〜2021-01-16 00:00未満（サーバー時刻）。選択済みの長期実行から期間内の観測をすべて取り出し、基準DBの239時刻と比較した。基準は時刻集合だけに使い、別通貨ペア同士の価格を比較していない。

| 通貨ペア | 対象観測 | 内容検証正常 | 欠測・想定外時刻 | 遅延超過・分析失敗 |
|---|---:|---:|---:|---:|
| EURCAD | 239 | 239 | 0 | 0 |
| GBPCAD | 239 | 239 | 0 | 0 |
| AUDCAD | 239 | 239 | 0 | 0 |
| GBPNZD | 239 | 239 | 0 | 0 |
| AUDCHF | 239 | 239 | 0 | 0 |
| 合計 | 1,195 | 1,195 | 0 | 0 |

- 各ペア・各観測でMN1・W1・D1・H4・H1の分析がすべて`OK`、保存時のOHLC照合結果がすべて`MATCH`。計5,975時間足分を確認した。
- W1〜H1の履歴状態はすべて`READY`。MN1は既存仕様上`NOT_REQUIRED`で、MN1の分析・価格照合自体は正常。
- 銘柄・分析ハッシュ／版・Wave数5・最大取得本数200000・H1・1分足OHLCを確認。既存validatorで価格の上下関係、時刻、波動ポイント、H1親波区間・pips・確定足参照の整合性も検証した。
- 使用した2021年1月の月別CSV4ファイル、索引・完了記録と基準DBのハッシュが検証前後で一致した。再収集・元CSVの変更・価格履歴の追加取得はしていない。
- 結果はD側の各ペア出力フォルダーへ保存し、C側パスはジャンクションで参照する。

検証区分は`VERIFIED_COLLECTED_SUBSET`。独立した短期テストとの分析内容一致、全69か月の内容検証、DB保存後の再検証は今回の範囲に含まない。保存済み部分から作った同一データを、独立した比較基準DBとして扱わない。全期間の採用波動数・統計値は未確定で、この操作ではDB集計キューへ追加していない。

- [5ペアの確認総括](../../../output/elliot-wave-history-nongmo10-20210101-20260930/five-year-start-check.json)
- [EURCAD](../../../output/elliot-wave-history-nongmo10-20210101-20260930/EURCAD/year-start-from-long-audit.json)
- [GBPCAD](../../../output/elliot-wave-history-nongmo10-20210101-20260930/GBPCAD/year-start-from-long-audit.json)
- [AUDCAD](../../../output/elliot-wave-history-nongmo10-20210101-20260930/AUDCAD/year-start-from-long-audit.json)
- [GBPNZD](../../../output/elliot-wave-history-nongmo10-20210101-20260930/GBPNZD/year-start-from-long-audit.json)
- [AUDCHF](../../../output/elliot-wave-history-nongmo10-20210101-20260930/AUDCHF/year-start-from-long-audit.json)

この部分検証後、ユーザーの実行指示により5ペアの全期間検証キューを起動した。既存キュー・USDCAD完了後に順次実行する。[全期間検証の計画・待機状態](H1NonGmoWaveHistory20210101To20260930.md)を参照。独立した短期再実行を実施していない点は、全期間検証の結果にも明記する。
