# GMO対象追加15ペア：2021年初のH1履歴事前確認

作成日：2026-12-06

## 現在の状態

**追加15ペアすべて短期確認・DB取込・照合が完了（15/15ペア）。**

2021-01-04 01:00〜2021-01-16 00:00未満の各239観測、合計3,585観測がすべて正常。MN1〜H1の分析とOHLC照合は各17,925件すべて正常。欠落・想定外時刻・許容遅延超過・分析失敗は0件。15ペアのDB整合性と実行ログも照合済み。

| ペア | 正常観測 | 失敗 | 時刻欠落 | DB・実行ログ照合 |
|---|---:|---:|---:|---|
| EURJPY | 239 | 0 | 0 | 正常 |
| AUDJPY | 239 | 0 | 0 | 正常 |
| NZDJPY | 239 | 0 | 0 | 正常 |
| CADJPY | 239 | 0 | 0 | 正常 |
| CHFJPY | 239 | 0 | 0 | 正常 |
| GBPUSD | 239 | 0 | 0 | 正常 |
| AUDUSD | 239 | 0 | 0 | 正常 |
| NZDUSD | 239 | 0 | 0 | 正常 |
| USDCHF | 239 | 0 | 0 | 正常 |
| EURGBP | 239 | 0 | 0 | 正常 |
| GBPAUD | 239 | 0 | 0 | 正常 |
| GBPCHF | 239 | 0 | 0 | 正常 |
| EURAUD | 239 | 0 | 0 | 正常 |
| EURCHF | 239 | 0 | 0 | 正常 |
| AUDNZD | 239 | 0 | 0 | 正常 |

最終結果：`output/elliot-gmo15-year-start-readiness-2021/final-summary.json`。この確認は2021年初の短期間に限る。2021年以降の全期間収集・値幅集計は追加15ペアについて未実施。価格データはOANDAの履歴を使用した。

### 開始時の経緯

画面操作環境が `failed to write kernel assets: 指定されたパスが見つかりません。 (os error 3)` で起動せず、初期化し直しても復旧しなかった。
検証用「OANDA MetaTrader 5-Codex」は起動中。端末を終了・再起動せず、最初のEURJPYの開始操作をユーザーへ依頼した。
監査スクリプトの初回実行では15ペアすべて `PENDING`、完了0件。設定検証の成功を履歴確認の成功とは扱わない。

2026-12-06 23:09のテスターログでEURJPY・H1・1分足OHLCの開始を確認。ただし `probeTime=1609459200`（2021-01-01）、`probeEndTime=1790812800`（2026-10-01）であり、以前の長期間入力が残っていた。今回の短期設定とは異なるため結果を混在させない。停止、共通SETの読込、再開始をユーザーへ依頼した。開始条件の証跡は `output/elliot-gmo15-year-start-readiness-2021/EURJPY-first-start-input-mismatch.json` に保存。

2026-12-06 23:13にEURJPYを再開始。ログで `probeTime=1609722000`、`probeEndTime=1610755200`、H1・1分足OHLC・最大本数200000・許容遅延60秒を照合し、今回の短期設定と一致した。実行接頭辞は `elliot-series-EURJPY-1609722000-254847937-`。証跡は `output/elliot-gmo15-year-start-readiness-2021/EURJPY-tester-log-evidence.json`。

### EURJPYの確認結果

23:14:34にテスター正常終了（実行約49秒）を確認。239観測すべて正常、対象時刻の欠落・想定外時刻・許容遅延超過は0件。MN1・W1・D1・H4・H1の各239件は分析 `OK`、M1履歴によるOHLC照合 `MATCH`。履歴状態はMN1が `NOT_REQUIRED`、W1〜H1が `READY`。専用DBへの取込と読取再検証も完了した。

保存先：`output/elliot-gmo15-year-start-readiness-2021/EURJPY/readiness.sqlite`、同フォルダーの `audit.json`。先に停止した長期間設定の結果は含めていない。短期確認の成功であり、全期間の欠測有無は今後の収集で確認する。

### AUDJPYの確認結果

23:16:00開始、23:16:49正常終了（実行約49秒）。テスターログでEURJPYと同じ短期入力・H1・1分足OHLCを確認した。239観測すべて正常、対象時刻の欠落・想定外時刻・許容遅延超過は0件。MN1〜H1の各239件は分析 `OK`、OHLC照合 `MATCH`。履歴状態はMN1が `NOT_REQUIRED`、W1〜H1が `READY`。専用DBへの取込・読取再検証・整合性確認も完了した。

保存先：`output/elliot-gmo15-year-start-readiness-2021/AUDJPY/readiness.sqlite` と `audit.json`。実行接頭辞は `elliot-series-AUDJPY-1609722000-254983578-`。ログ証跡は同実験フォルダーの `AUDJPY-tester-log-evidence.json`。

### NZDJPYの確認結果

23:20:29開始、23:21:20正常終了（実行約50秒）。テスターログで同じ短期入力・H1・1分足OHLCを確認した。239観測すべて正常、対象時刻の欠落・想定外時刻・許容遅延超過は0件。MN1〜H1の各239件は分析 `OK`、OHLC照合 `MATCH`。履歴状態はMN1が `NOT_REQUIRED`、W1〜H1が `READY`。専用DBへの取込・読取再検証・整合性確認も完了した。

保存先：`output/elliot-gmo15-year-start-readiness-2021/NZDJPY/readiness.sqlite` と `audit.json`。実行接頭辞は `elliot-series-NZDJPY-1609722000-255253015-`。ログ証跡は同実験フォルダーの `NZDJPY-tester-log-evidence.json`。

### CADJPYの確認結果

23:22:23開始、23:23:12正常終了（実行約49秒）。テスターログで同じ短期入力・H1・1分足OHLCを確認した。239観測すべて正常、対象時刻の欠落・想定外時刻・許容遅延超過は0件。MN1〜H1の各239件は分析 `OK`、OHLC照合 `MATCH`。履歴状態はMN1が `NOT_REQUIRED`、W1〜H1が `READY`。専用DBへの取込・読取再検証・整合性確認も完了した。

保存先：`output/elliot-gmo15-year-start-readiness-2021/CADJPY/readiness.sqlite` と `audit.json`。実行接頭辞は `elliot-series-CADJPY-1609722000-255366703-`。ログ証跡は同実験フォルダーの `CADJPY-tester-log-evidence.json`。

### CHFJPYの確認結果

23:24:08開始、23:25:03正常終了（実行約55秒）。テスターログで同じ短期入力・H1・1分足OHLCを確認した。239観測すべて正常、対象時刻の欠落・想定外時刻・許容遅延超過は0件。MN1〜H1の各239件は分析 `OK`、OHLC照合 `MATCH`。履歴状態はMN1が `NOT_REQUIRED`、W1〜H1が `READY`。専用DBへの取込・読取再検証・整合性確認も完了した。

保存先：`output/elliot-gmo15-year-start-readiness-2021/CHFJPY/readiness.sqlite` と `audit.json`。実行接頭辞は `elliot-series-CHFJPY-1609722000-255471812-`。ログ証跡は同実験フォルダーの `CHFJPY-tester-log-evidence.json`。

CADJPYは23:23:40に再実行され、23:23:51に手動停止された記録が追加された。短期監査では `plan.json` の `selected_indexes` に先の検証済み `elliot-series-CADJPY-1609722000-255366703-index.csv` を明示し、停止した再実行を混在させない。

### GBPUSDの確認結果

23:27:05開始、23:28:00正常終了（実行約54秒）。テスターログで同じ短期入力・H1・1分足OHLCを確認した。239観測すべて正常、対象時刻の欠落・想定外時刻・許容遅延超過は0件。MN1〜H1の各239件は分析 `OK`、OHLC照合 `MATCH`。履歴状態はMN1が `NOT_REQUIRED`、W1〜H1が `READY`。専用DBへの取込・読取再検証・整合性確認も完了した。

保存先：`output/elliot-gmo15-year-start-readiness-2021/GBPUSD/readiness.sqlite` と `audit.json`。実行接頭辞は `elliot-series-GBPUSD-1609722000-255648718-`。ログ証跡は同実験フォルダーの `GBPUSD-tester-log-evidence.json`。

### AUDUSDの確認結果

23:29:06開始、23:30:01正常終了（実行約55秒）。テスターログで同じ短期入力・H1・1分足OHLCを確認した。239観測すべて正常、対象時刻の欠落・想定外時刻・許容遅延超過は0件。MN1〜H1の各239件は分析 `OK`、OHLC照合 `MATCH`。履歴状態はMN1が `NOT_REQUIRED`、W1〜H1が `READY`。専用DBへの取込・読取再検証・整合性確認も完了した。

保存先：`output/elliot-gmo15-year-start-readiness-2021/AUDUSD/readiness.sqlite` と `audit.json`。実行接頭辞は `elliot-series-AUDUSD-1609722000-255769437-`。ログ証跡は同実験フォルダーの `AUDUSD-tester-log-evidence.json`。

### NZDUSDの確認結果

23:31:30開始、23:32:22正常終了（実行約51秒）。テスターログで同じ短期入力・H1・1分足OHLCを確認した。239観測すべて正常、対象時刻の欠落・想定外時刻・許容遅延超過は0件。MN1〜H1の各239件は分析 `OK`、OHLC照合 `MATCH`。履歴状態はMN1が `NOT_REQUIRED`、W1〜H1が `READY`。専用DBへの取込・読取再検証・整合性確認も完了した。

保存先：`output/elliot-gmo15-year-start-readiness-2021/NZDUSD/readiness.sqlite` と `audit.json`。実行接頭辞は `elliot-series-NZDUSD-1609722000-255913546-`。ログ証跡は同実験フォルダーの `NZDUSD-tester-log-evidence.json`。

### USDCHFの確認結果

23:33:23開始、23:34:17正常終了（実行約54秒）。テスターログで同じ短期入力・H1・1分足OHLCを確認した。239観測すべて正常、対象時刻の欠落・想定外時刻・許容遅延超過は0件。MN1〜H1の各239件は分析 `OK`、OHLC照合 `MATCH`。履歴状態はMN1が `NOT_REQUIRED`、W1〜H1が `READY`。専用DBへの取込・読取再検証・整合性確認も完了した。

保存先：`output/elliot-gmo15-year-start-readiness-2021/USDCHF/readiness.sqlite` と `audit.json`。実行接頭辞は `elliot-series-USDCHF-1609722000-256026812-`。ログ証跡は同実験フォルダーの `USDCHF-tester-log-evidence.json`。

### EURGBPの確認結果

23:35:55開始、23:36:48正常終了（実行約53秒）。テスターログで同じ短期入力・H1・1分足OHLCを確認した。239観測すべて正常、対象時刻の欠落・想定外時刻・許容遅延超過は0件。MN1〜H1の各239件は分析 `OK`、OHLC照合 `MATCH`。履歴状態はMN1が `NOT_REQUIRED`、W1〜H1が `READY`。専用DBへの取込・読取再検証・整合性確認も完了した。

保存先：`output/elliot-gmo15-year-start-readiness-2021/EURGBP/readiness.sqlite` と `audit.json`。実行接頭辞は `elliot-series-EURGBP-1609722000-256178703-`。ログ証跡は同実験フォルダーの `EURGBP-tester-log-evidence.json`。

### GBPAUDの確認結果

23:41:23開始、23:42:22正常終了（実行約58秒）。テスターログで同じ短期入力・H1・1分足OHLCを確認した。239観測すべて正常、対象時刻の欠落・想定外時刻・許容遅延超過は0件。MN1〜H1の各239件は分析 `OK`、OHLC照合 `MATCH`。履歴状態はMN1が `NOT_REQUIRED`、W1〜H1が `READY`。専用DBへの取込・読取再検証・整合性確認も完了した。

保存先：`output/elliot-gmo15-year-start-readiness-2021/GBPAUD/readiness.sqlite` と `audit.json`。実行接頭辞は `elliot-series-GBPAUD-1609722000-256506937-`。ログ証跡は同実験フォルダーの `GBPAUD-tester-log-evidence.json`。

### GBPCHFの確認結果

23:43:37開始、23:44:38正常終了（実行約60秒）。テスターログで同じ短期入力・H1・1分足OHLCを確認した。239観測すべて正常、対象時刻の欠落・想定外時刻・許容遅延超過は0件。MN1〜H1の各239件は分析 `OK`、OHLC照合 `MATCH`。履歴状態はMN1が `NOT_REQUIRED`、W1〜H1が `READY`。専用DBへの取込・読取再検証・整合性確認も完了した。

保存先：`output/elliot-gmo15-year-start-readiness-2021/GBPCHF/readiness.sqlite` と `audit.json`。実行接頭辞は `elliot-series-GBPCHF-1609722000-256640984-`。ログ証跡は同実験フォルダーの `GBPCHF-tester-log-evidence.json`。

### EURAUDの確認結果

23:47:35開始、23:48:35正常終了（実行約59秒）。テスターログで同じ短期入力・H1・1分足OHLCを確認した。239観測すべて正常、対象時刻の欠落・想定外時刻・許容遅延超過は0件。MN1〜H1の各239件は分析 `OK`、OHLC照合 `MATCH`。履歴状態はMN1が `NOT_REQUIRED`、W1〜H1が `READY`。専用DBへの取込・読取再検証・整合性確認も完了した。

保存先：`output/elliot-gmo15-year-start-readiness-2021/EURAUD/readiness.sqlite` と `audit.json`。実行接頭辞は `elliot-series-EURAUD-1609722000-256879062-`。ログ証跡は同実験フォルダーの `EURAUD-tester-log-evidence.json`。

### EURCHFの確認結果

23:49:44開始、23:50:46正常終了（実行約61秒）。テスターログで同じ短期入力・H1・1分足OHLCを確認した。239観測すべて正常、対象時刻の欠落・想定外時刻・許容遅延超過は0件。MN1〜H1の各239件は分析 `OK`、OHLC照合 `MATCH`。履歴状態はMN1が `NOT_REQUIRED`、W1〜H1が `READY`。専用DBへの取込・読取再検証・整合性確認も完了した。

保存先：`output/elliot-gmo15-year-start-readiness-2021/EURCHF/readiness.sqlite` と `audit.json`。実行接頭辞は `elliot-series-EURCHF-1609722000-257007625-`。ログ証跡は同実験フォルダーの `EURCHF-tester-log-evidence.json`。

### AUDNZDの確認結果

23:56:06開始、23:57:10正常終了（実行約64秒）。テスターログで同じ短期入力・H1・1分足OHLCを確認した。239観測すべて正常、対象時刻の欠落・想定外時刻・許容遅延超過は0件。MN1〜H1の各239件は分析 `OK`、OHLC照合 `MATCH`。履歴状態はMN1が `NOT_REQUIRED`、W1〜H1が `READY`。専用DBへの取込・読取再検証・整合性確認も完了した。

保存先：`output/elliot-gmo15-year-start-readiness-2021/AUDNZD/readiness.sqlite` と `audit.json`。実行接頭辞は `elliot-series-AUDNZD-1609722000-257389437-`。ログ証跡は同実験フォルダーの `AUDNZD-tester-log-evidence.json`。

## 対象と条件

対象は `SymbolNameInfoAll::setGmo()` で有効な18ペアから、収集・検証済みのUSDJPY・EURUSD・GBPJPYを除いた15ペア。
価格データはOANDA MT5の履歴を使用する。GMOの価格履歴を取得する作業ではない。

EURJPY、AUDJPY、NZDJPY、CADJPY、CHFJPY、GBPUSD、AUDUSD、NZDUSD、USDCHF、EURGBP、GBPAUD、GBPCHF、EURAUD、EURCHF、AUDNZD。

| 項目 | 設定 |
|---|---|
| EA | `Analysis\ElliotAsOfProbe` v1.10 |
| テスター時間足・モデル | H1・1分足OHLC |
| テスター期間 | 2011-01-01〜2026-10-01 |
| 観測期間 | 2021-01-04 01:00以上、2021-01-16 00:00未満（サーバー時刻） |
| 分析対象 | MN1・W1・D1・H4・H1、現在足OHLCをM1履歴で照合 |
| Wave数・最大取得本数 | 5・200000 |
| 許容ティック遅延 | 60秒 |
| 最適化・ビジュアル | なし |

テスター期間は上位足の古い価格履歴を含めるため、既存3ペアの短期検証と同じ期間を使う。実際の保存対象は2021年初の短期間だけ。
既存3ペアの2021年初検証は239観測だった。追加ペアも同じ対象時刻と比較し、足の欠落や想定外時刻を見逃さないようにする。
この短期確認だけで2021年以降の全期間に欠測がないとは判断しない。

## 準備したファイル

- 銘柄別設定：`Scripts/Mstng/Analysis/BacktestPresets/Readiness/ElliotAsOfProbe.<symbol>.readiness2021.ini`（15本）。
- 共通パラメーター：[2021.set](../../../output/elliot-gmo15-year-start-readiness-2021/2021.set)（UTF-16）。
- 実験計画：`output/elliot-gmo15-year-start-readiness-2021/plan.json`。
- 取込・照合：同フォルダーの `audit.py`。
- 進捗・監査結果：同フォルダーの `results.json`、完了したペアの `<symbol>/audit.json` と `<symbol>/readiness.sqlite`。

全15設定を照合し、銘柄・レポート名以外は同一、全入力は共通SETと一致することを確認した。
EAは再コンパイルせず、既存検証済みバイナリのSHA-256
`f66d1962322f5cab562d945f51bb40b5ff50c618c8f14f1c079447f2d50a5153` と一致することを確認した。

## 手動での開始

1. 検証用「OANDA MetaTrader 5-Codex」のストラテジーテスターを開く。
2. EAを `Analysis\ElliotAsOfProbe`、銘柄を最初はEURJPYにする。
3. H1・1分足OHLC・2011.01.01〜2026.10.01・最適化なし・ビジュアルなしを確認する。
4. パラメーターの読込で `MQL5\output\elliot-gmo15-year-start-readiness-2021\2021.set` を指定する。
5. スタートを押す。以後は1ペアずつ、完了と条件を確認して次の銘柄へ切り替える。

終了後の監査コマンド：

```powershell
python -X utf8 -B output/elliot-gmo15-year-start-readiness-2021/audit.py
```

未完了の収集は取り込まない。同一ペア・同一開始時刻の結果が複数あれば自動で最新を選ばず、`NEEDS_SELECTION` として実行を特定する。
保存CSVの条件だけでなく、テスターログの銘柄・期間・入力・完了も別途照合して実行証跡を残す。

## 確認する内容

- 正常観測・ティック遅延・履歴準備失敗・分析失敗・OHLC不一致を分けて保持する。
- MN1〜H1の履歴先頭、要求本数、準備本数、履歴状態、分析結果、M1からのOHLC照合結果を確認する。
- 既存インポーターで専用DBへ保存し、読取検証と観測時刻の一致を確認する。
- 遅延だけの場合も欠測を正常で埋めず、`VERIFIED_WITH_DELAY_GAPS` として記録する。その他の問題は `ISSUES_FOUND` とする。
- 成功した場合の意味は「この短期間・条件で分析できた」。通年収集の完了や、現在の売買条件の検証とは区別する。

`output` 配下はローカルの検証成果物でGit管理対象外。既存3ペアの記録は[保存仕様](../../Database/ElliotWaveHistoryDatabase.md)を参照。
