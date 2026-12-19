# 指標・計測EA・Windowsのタイマー同時比較

[従来のタイマー遅延計測](ZigZagElliotTimerDelay.md)で見つかった、複数チャートに共通する空白を調べる。計測周期は3者でそろえる。

| 計測元 | 実装 | 記録 |
| --- | --- | --- |
| 指標 | `Indicators/TimerDelayMonitor.mq5` | `PROBE_WINDOW`、`PROBE_GAP`、OnCalculate回数 |
| EA | `Experts/Analysis/TimerDelayProbeEA.mq5` | `EA_TIMER_WINDOW`、`EA_TIMER_GAP`、OnTick回数 |
| Windows | `Scripts/Mstng/Performance/RecordWindowsTimer.py` | 別プロセスで起床間隔を測り、約1秒ごとにCSVへ集計 |

EAはタイマーを自分で登録し、指標の呼び出し、売買、価格参照、DB更新を行わない。指標とEAは約1分ごとにMT5のMQL5ログに出力する。Windowsは前回の起床を基準に次の待ち時間を決める。遅れた場合も連続実行で回数を補わない。CSVは通常約10秒ごと、5秒以上の空白が発生した場合はその都度フラッシュする。

## 2026年12月19日の計測

- MT5-CodexのGBPUSD・M1で100 msを指定。チャートIDは `128968169024912168`。
- Windowsは10時31分58秒、EAは10時33分58秒、指標は10時39分24秒に開始（JST）。
- 指標とEAの終了予定は12月22日10時33分58秒。WindowsはMT5ログの反映待ちを含めて同日11時31分58秒まで。EAは既定の72時間、指標は停止時刻を指定した。再初期化するとEAの既定期限は再計算される。
- 出力先は `D:\MT5Research\TimerDelay\20261219-ThreeTimers`。週末のティックがない区間と週明けの更新中の区間を分けて評価する。

## 起動と再集計

1. 同じPCでWindows計測を先に起動する。保存先には毎回新しいフォルダーを指定する。下記はPowerShellでMQL5プロジェクト直下から実行する例。
2. EAのないチャートに、コンパイルした指標とEAをそれぞれ直接追加する。アルゴリズム取引の有効化は不要。両方の `intervalMs` は100または1000とし、`stopAtLocal` はローカル日時を指定する。0の場合は初期化から72時間。期限切れの指標が残っている場合は終了日時を変更する。
3. MT5の `PROBE_START` と `EA_TIMER_START` で同じchartとintervalMsを確認し、別プロセスで比較を起動する。実行端末のMQL5ログを指定する。

```powershell
$tools = 'Scripts\Mstng\Performance'
$folder = 'D:\MT5Research\TimerDelay\新規計測フォルダー'
python -B "$tools\RecordWindowsTimer.py" $folder --interval 100 --seconds 262800
```

別のPowerShellでの比較例。ログのパスとチャートIDは計測ごとに合わせる。

```powershell
$tools = 'Scripts\Mstng\Performance'
$folder = 'D:\MT5Research\TimerDelay\新規計測フォルダー'
$logs = "$env:APPDATA\MetaQuotes\Terminal\2C64448102751B624655CC86784B4DF2\MQL5\Logs"
python -B "$tools\CompareTimers.py" --folder $folder --logs $logs --chart 128968169024912168 --watch
```

- `--watch` で30秒ごとに追記分を読み、WindowsのSTOP行または最大74時間で終了する。Windows側の計測時間は74時間未満で、MT5終了後もログの反映を待てる長さにする。再集計は監視終了後に `--watch` を外して実行する。
- 途中停止は出力先に空ファイル `STOP` を作り、MT5で計測EAと計測指標を外す。期限到達で計測は停止するがチャートには残る。次回の再初期化で再開させたくない場合も外す。
- OS再起動をまたぐ記録は別フォルダーで採り直す。ログのローテーション前に日別のMQL5ログと `windows-timer.csv` を保管する。

## 集計の読み方

`comparison.md` に共通時間、計測元別の回数、平均・最大到着間隔、処理最大時間、空白件数を表示する。`overlap.csv` には重複した区間、各空白の長さ、空白中に届いたOnCalculateとOnTickの回数を出力する。ティック数はEAの受信イベント数である。

- 3者の起点は同一PCの `GetTickCount64`。各窓の開始を終了時刻と平均間隔×回数から推定する。隣り合う窓のずれは32 msまで丸め誤差として扱う。カレンダー時刻はWindows開始時点からの推定で、時計補正後にずれることがある。
- 空白の個別ログと集計件数が一致しない窓は除外する。平均と最大には共通区間に完全に収まる窓だけを使う。Windowsは約10秒単位にまとめる。窓の境界が異なるため、各行の集計秒数も少し異なる。
- 各5秒以上の空白が1秒以上重なった場合に同時とする。3者同時は共通部分が1秒以上ある場合だけで、2者の組に重複計上しない。共通区間の端をまたぐ組は保留する。ログ反映には遅れがあるので、最新時刻と不整合窓も確認する。
- 指標だけなら同じ銘柄の計算処理や描画、指標とEAだけならMT5側のタイマー配信、Windowsを含む場合はPCの休止や負荷も調べる。共通の空白だけでは原因を確定できない。1端末の結果を他端末に当てはめる際は各端末の同時刻の記録と照合する。
