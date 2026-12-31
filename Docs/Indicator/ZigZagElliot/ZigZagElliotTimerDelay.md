# ZigZagElliot タイマー遅延と補完の計測

## 年をまたぐ計測

`CollectTimerDelay.py` は従来のAlert DBと `2027` 以降の年別DBを確認し、ファイル別に最終IDを管理します。計測中に追加された年のDBや前年への遅延保存も対象です。`--first-year 0` で従来のファイルだけに限定できます。

再開時は `--start` とともに、元のDBには `--after-id`、各年には `--after-year 年 最終ID` を指定します。例は `--start 2027-01-01T00:00:00 --after-id 850 --after-year 2027 12` です。年ごとに `--after-year` を追加できます。

## 2026年12月15日の計測

作業用MT5-Codexで、GBPUSD M1のZigZagElliotと同じチャートに100msと1秒の計測指標を追加した。比較用に同端末のUSDJPY M5（通貨強弱表示あり）にも100msを追加した。通常版の分析試行はGBPUSD・EURUSD・USDCHFのM1とUSDJPY H1で記録する。

- Windowsの収集と通常版の集計対象は12月15日16時44分31秒から12月18日16時44分31秒（JST）。Windowsは約1秒ごとに採取し、初回と以後約60秒ごとに書き込む。集計は15秒ごとに更新する。MT5ログのファイル反映には遅れがあるため、集計終了時に最大2分間追読する。
- 3つの計測指標が揃ったのは16時48分49秒。比較時は対象のすべての計測が有効な区間を使う。別端末用の専用プロファイル名は `TimerDelayPilot`。端末が起動しても `PROBE_WINDOW` と価格更新が確認できるまでは比較実績に含めない。
- 計測用指標はチャートに直接追加する。[MQL5のタイマー仕様](https://www.mql5.com/en/book/applications/timer/timer_ontimer)により、iCustomで作った従属指標ではタイマーが動かない。
- 通常版の定期ログの末尾に `regular`、`fallback` などの集計が出ることを確認する。旧版のログは `legacyWindows` に分ける。時間足の切り替え・再初期化によって最後の定期出力後の未出力分が失われる場合がある。

### 最初の補完例

16時49分の価格更新中に、GBPUSD M1の100msと1秒でそれぞれ7.692秒と7.863秒、USDJPY M5の100msで7.279秒のタイマー間隔を観測した。GBPUSDとEURUSDのM1は補完で各1件の新規足判定を完了した。分析の所要時間はそれぞれ1,046msと1,458ms。16時49分01秒から08秒までのWindows標本は間隔989〜1,013msで、全体CPU使用率は11〜33%、C・Dのディスク待ち行列は各標本で0だった。これだけでは端末内の待ちや短い負荷集中の原因は特定できない。

## 出力の読み方

今回の保存先は `D:\MT5Research\TimerDelay\20261215-Pilot`。起動中のプロセス番号は `processes.json` にある。初回接続試験の集計は `initial` に退避済み。開始時点から再集計した `analysis` だけを参照する。

| ファイル | 内容 |
| --- | --- |
| `windows-YYYYMMDD.csv` | ローカル時刻、単調時計の経過・前回間隔・予定超過・欠測数、収集処理時間、全体と論理コア別CPU使用率、CPU待ち、空きメモリ、ページ入力、C・Dの読書量・待ち時間・待ち行列・アイドル率。readSec、writeSecは秒単位 |
| `mt5-YYYYMMDD.csv` | 端末名・PIDごとのCPU使用率（論理コア総数で正規化）、ワーキングセット・プライベートメモリ（MiB）。初回のCPUは空欄 |
| `analysis/events-YYYYMMDD.csv` | 計測と判定に必要なイベントを抜粋。metricsはJSON。メール本文、口座番号、ログイン情報は出力しない |
| `analysis/summary.json` | 端末・銘柄・時間足ごとの集計、計測指標別の欠落時間帯の件数と最大間隔、DB・メールの重複候補、エラー、最終読込時刻 |

- `PROBE_GAP` は入口間隔が5秒以上のときの個別記録。計算回数はその間のOnCalculate呼出数で、受信ティック総数と一致するとは限らない。`PROBE_WINDOW` は約60秒ごとの集計で、重複加算しない。Usはマイクロ秒単位。処理時間最大値は次のログ出力で反映される。
- 通常版の `regular`、`fallback` は分析試行数。平均処理時間は合計時間を試行数で割ったミリ秒。補完の `processed` は新規足の判定完了数で、アラート件数と区別する。`expired` は補完での期限切れ、`waiting` は順位・補正待ち、`retry` は分析再試行、`preparing` は準備待ち。既に処理済みの足の通常更新はこれらの内訳に含まない。`fallbackLogs` は状態変更時のログ行数。判定を飛ばした中間足は `skippedBars`、本数不明は `unknown`。未出現の計数キーは省略される。
- `duplicateDbCandidates` は共通のLIVEアラートDBを読取専用で開き、開始後に追加された通常版のレコードをチャートID・銘柄・時間足・足時刻・方向で比較する。別端末のID衝突・同一行への上書きは個別確認が必要。`duplicateMailCandidates` は送信有効ログのM1・M5時間枠別候補。実際の送信成功や受信の証明には使えない。DBとメールの件数は通常版全体の対象分で、補完との関係は時刻で照合する。
- `errors`、`dbError`、各チャートの `last`、CSVの `missed` を先に確認する。計測できていない時間を「遅延なし」と扱わない。

## LIVE M1の期限切れ診断

通常版はM1の期限切れ時に既存の `BAR_DECISION` に次の項目を追加する。時刻はサーバー時刻で、端末の推定時刻を取得できない場合は直近の配信時刻を使う。ログ行の先頭は端末のローカル時刻。未取得の時刻は「-」で示す。

| 項目 | 内容 |
| --- | --- |
| firstSeenSrv / firstSeenBy | 対象足を端末で最初に確認した時刻と処理。CALCULATEはチャート入力、ANALYSISは分析開始、ANALYSIS_ENDは分析中の足交代。配信元の最初のティック時刻は特定できない |
| firstAnalysisSrv | 対象足で最初に波動分析を開始した時刻。再試行では上書きしない |
| decisionSrv / barAgeSec | 期限判定に使用した時刻と、対象足開始からの経過秒数 |
| rankWaits / refreshWaits / correctionWaits | 対象足での順位データ待ち、足交代・時刻不一致等による更新待ち、補正待ちの各回数 |
| expiryReason | 期限切れまでに観測した状況。待機と遅延の因果関係やエントリーの成否は示さない |

60秒未満で順位差の対象枠を失った場合は「M5枠変更」。60秒以上では「初回検知時」「初回分析開始時」を優先し、次に順位・補正・更新の待機履歴を確認する。該当しなければ「分析開始後」または「記録不足」とする。両時刻を比較するときは初回検知が分析から始まっていないか確認する。

集計側では events の metrics に各値を残し、summary.json の各チャートの expiryReasons に理由別件数を記録する。旧ログやM1以外の期限切れも allExpired に含め、理由のない記録には分類を補わない。

## 再計測

1. `Indicators/TimerDelayMonitor.mq5` と通常版を対象端末でコンパイルし、計測指標を直接追加する。`intervalMs` は100または1000。`stopAtLocal` はローカル終了日時で、0なら初期化から72時間。再初期化で再計算されるため終了を固定したい場合は日時を明示する。終了後はタイマーを解除し、指標自体はチャートに残る。
2. 新規フォルダーを用意し、次の例をMQL5直下の別々のPowerShellで起動する。Pythonは標準ライブラリだけを使う。別端末も使う場合は集計に `--control 別端末のMQL5\Logsの絶対パス` を付ける。
3. 途中停止はWindows記録の出力先と集計の出力先それぞれに空の `STOP` ファイルを作成する。MT5側の計測を早く止める場合は計測用指標だけを外す。再起動後の自動再開・データの自動削除は行わない。保管の目安は14日間。

```powershell
.\Scripts\Mstng\Performance\RecordMt5Performance.ps1 -OutputDirectory D:\MT5Research\TimerDelay\NewRun
```

```powershell
python -B -X utf8 .\Scripts\Mstng\Performance\CollectTimerDelay.py D:\MT5Research\TimerDelay\NewRun\analysis
```

## Windowsのメモリ上位を追加記録する場合

既存の記録を止めず、集計の終了予定時刻まで別プロセスで採取する。計測フォルダーを指定し、MQL5直下から実行する。

```powershell
$run = 'D:\MT5Research\TimerDelay\NewRun'
$summary = Get-Content -LiteralPath "$run\analysis\summary.json" -Encoding UTF8 -Raw | ConvertFrom-Json
.\Scripts\Mstng\Performance\RecordProcessMemory.ps1 -OutputDirectory "$run\process-memory" -EndAt ([datetime]$summary.end)
```

- 空きメモリを約1秒ごとに確認する。通常は約30秒ごとに記録し、2 GiB未満になったら即時、以後は回復後2分まで約5秒ごとに記録する。モードは順に `normal`、`low`、`recovery`。追加計測だけを途中停止するには `process-memory\STOP` を作成する。
- `process-memory\memory-YYYYMMDD.csv` は同名合計（`scope=name`）と個別（`scope=pid`）の各区分で、常駐量と専用メモリのそれぞれ上位10件を保存する。両方で上位の行は1件にまとめる。順位の空欄は上位外。メモリ量はMiB。実行パス、引数、ウィンドウ名は記録しない。
- `localTime` が近いWindows側の記録と対応付け、`skipped`（取得できなかった件数）も確認する。同名合計と個別は同じメモリを含む。常駐量は共有ページの重複があり、上位外や採取間の変化もあるため、空きメモリの減少と一致するとは限らない。
