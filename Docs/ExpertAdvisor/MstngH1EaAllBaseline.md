# MstngH1EaAll 基準バックテスト手順

第8段階で追加したCSV記録・集計機能と、v1.07で導入した履歴準備診断の手順です。現在の対象EAはv1.11です。28通貨を全体上限なしで測定し、後続の上限候補比較に使います。実測結果と推奨上限はまだありません。

v1.11ではCSVとは独立してDBへテスター結果を記録します。CSVを使わず結果を参照する場合は[Viewer README](../../Services/ZigZagElliotAlertViewer/README.md)を参照してください。本書のCSV形式・集計コマンドは変更しません。

## 1. テスター設定

| 項目 | 設定 |
|---|---|
| EA | `MstngH1EaAll` v1.11 |
| チャート銘柄 | 対象28通貨のうち1つ。比較テストでは固定する |
| 時間足 | H1 |
| モデル | リアルティックに基づいた全ティック |
| 最適化 | 無効。EAは最適化非対応 |
| 口座 | ヘッジ口座 |
| 初期証拠金・口座通貨・レバレッジ | テスト前に決め、比較する全テストで固定する |
| 期間 | ウォームアップを含むテスト開始日と終了日を指定 |
| 固定ロット `InpLotSize` | 既定0.01。比較中に変更しない |
| 最大初期SL幅 `InpMaxInitialStopLossPips` | 既定100.0 pips。正の値必須 |
| 売買開始日時 `InpTesterTradeStartTime` | 集計対象の開始日時をサーバー時刻で指定。既定値のままでよいか確認する |
| 基準テスト集計用CSVを出力 `InpExportBaselineReport` | `true`（CSV集計のため、初期値`false`から変更） |
| 28通貨の状態パネルを表示 `InpShowStatusPanel` | 任意。非ビジュアルでは描画せず、CSV出力は継続 |

売買開始日時より前にテスト開始日を置くと、その期間は履歴準備だけを行います。必要なMN1～H1の履歴は28通貨すべてについて用意します。一定の日数を指定しただけで、履歴・指標の準備完了を保証するものではありません。開始直後の履歴待ちや分析待ちは第7段階のパネル・ログで確認します。

`InpTesterTradeStartTime=0`は開始制限なしです。基準比較では、意図した売買開始日時を明示する方が比較しやすくなります。「始値のみ」はこの基準テストの対象外です。

テスト期間、モデル、約定遅延、broker/server、データ品質、初期証拠金、レバレッジ、MT5 build、EA版、inputを保存してください。CSVには取得可能な口座条件・設定hash・buildを残しますが、テストモデルや予定終了日を自動取得したとは扱いません。MT5の設定ファイルと標準レポートを併せて保存します。

### 履歴取得だけを確認する予備テスト

開始日`2026/07/27`、終了日`2026/07/28`、売買開始日時`2026.08.01 00:00:00`とすると、売買開始前の履歴準備だけを確認できます。GBPAUD/H1、リアルティック、最適化なし、ビジュアルON・パネルON、基準CSVはfalseにします。1日で履歴が揃う保証はなく、短い準備期間で足りるかを確認するための試行です。

v1.07ではテスターのログで`PREPARATION_HISTORY`を検索します。以下は形式を示す架空の例です（実測値ではありません）。実際は1行にMN1～H1の全5時間足が並びます。

```text
PREPARATION_HISTORY symbol=GBPAUD simulatedTime=2026.07.27 00:00:30 H1=… state=WAIT_HISTORY reason=ANALYSIS_HISTORY_UNAVAILABLE MN1[WAIT,sync=1,bars=19,required=61,first=2025.01.01 00:00], W1[WAIT,sync=1,bars=82,required=206,first=2025.01.05 00:00], …
```

`bars`が取得本数、`required`が必要本数、`sync=1`が同期済み、`first`がテスターから参照できる最古のバーです。28通貨すべての`state=READY`で履歴準備条件を通過したことを確認します。画面の状態は売買開始前なので「開始前」のままで、稼働28になることを合格条件にしません。READYでも波動分析と指標計算は別途確認が必要です。

初回と準備状態の切り替わりは即時、待機中の内容変化は最短1時間、同一内容は1日間隔で記録します。いずれもテスト内時刻です。最初からREADYの場合も本数を記録し、READY継続は再出力しません。ログは通貨別Runの`Common/Files/MstngH1Ea/Logs/<runUid>.log`にも残ります。CSV出力をfalseにしても診断ログは有効です。

## 2. 出力先

```text
Terminal Common Files/
  MstngH1Ea/Backtests/<sessionUid>/
    runs.csv
    samples.csv
    deals.csv
    summary.csv
    status.csv
```

通常のWindows環境では`%APPDATA%\MetaQuotes\Terminal\Common\Files`配下です。端末ログの`BASELINE_REPORT`に相対パスを表示し、正常出力終了時は`BASELINE_EXPORTED`を記録します。失敗時は`BASELINE_INCOMPLETE`です。繰り返しテストしてもsessionごとのフォルダへ分離し、前回結果を上書きしません。既存のLockによる同時起動制約は維持します。

| ファイル | 列数 | 内容 |
|---|---:|---|
| runs.csv | 10 | 28通貨のsymbol/Magic、Run ID/UID、session、EA/戦略版、設定hash/canonical、分析設定hash |
| samples.csv | 15 | サーバー時刻、実保有、未完了注文、対象外件数、口座残高・Equity・証拠金、対象含み損益、SL追加損失の既知合計・不明件数、読取エラー、通貨方向別件数 |
| deals.csv | 12 | 全約定のticket、ミリ秒時刻、position ID、symbol/Magic、type/entry、数量、損益・commission・swap・fee |
| summary.csv | 2 | schema、終了経路、時刻、出力件数、口座条件、MT5標準成績、出力エラー有無 |
| status.csv | 2 | 他ファイル確定後の`exportState=EXPORTED` |

CSVはUTF-8、カンマ区切りです。文字列は引用符をエスケープします。時刻の数値はMT5のサーバー日時を表す秒またはミリ秒で、JSTへの変換は行いません。口座金額は`accountCurrency`単位です。

`currencySlots`は`EUR:買い側件数:売り側件数|USD:買い側件数:売り側件数`形式です。EURUSD BUYはEUR買い側・USD売り側、SELLは逆へ1件ずつ加算します。両側の最大値は別の時点の可能性があるため、最大買い側と最大売り側を足して最大両側合計とはしません。

同じサンプル内容は60秒ごとの記録へ圧縮します。観測そのものは売買開始後のTimer/Tick処理後、最短1秒間隔です。SLリスク・証拠金・通貨集中の瞬間的なピークを保証するものではありません。OnTradeTransaction内ではレポート処理をせず、短時間の保有変化は終了時の約定履歴から復元します。

## 3. 集計コマンド

MQL5フォルダで実行します。`<sessionUid>`は出力されたフォルダ名へ置き換えてください。Python標準ライブラリだけで動作します。

```powershell
$baselineFolder = Join-Path $env:APPDATA 'MetaQuotes\Terminal\Common\Files\MstngH1Ea\Backtests\<sessionUid>'
python -X utf8 -B Scripts/Mstng/Analysis/EA/h1_ea_baseline_report.py $baselineFolder
```

Markdownファイルに保存する場合:

```powershell
python -X utf8 -B Scripts/Mstng/Analysis/EA/h1_ea_baseline_report.py $baselineFolder --output baseline-report.md
```

既存の出力ファイルは上書きしません。異なる名前で再出力してください。元CSV・DBは変更しません。

## 4. 集計値の読み方

- **同時保有数**: position IDごとの約定数量を積み上げ、部分決済では残量0まで1ポジションと数えます。ポジションを開いたMagicで帰属を決め、決済のMagicが変わっても追跡します。
- **時間分布・平均・分位点**: 売買開始以降の経過時間で重み付けします。無保有時間と週末も含みます。約定回数やCSV行数で重み付けしません。
- **同一ミリ秒**: その時刻の全約定処理後の最大と、ticket順の参考最大を分けます。同一ms内の正確な順序は復元できないため、参考最大を確定値とはしません。
- **損益・最大DD**: MT5標準の口座成績です。DD金額最大の時点とDD率最大の時点は同じとは限りません。対象外取引があれば、対象EAだけの成績とはしません。
- **SLリスク**: 現在の決済側価格からbroker設定済みSLまでの追加損失見込です。利益分と相殺せず、損失分だけ合計します。SLなし・計算失敗は不明件数です。手数料・滑り・窓開け・保留SL・未約定注文を含みません。
- **通貨集中**: 金額換算ではなく、各通貨の買い側・売り側に何ポジションが偏ったかを見る件数です。
- **未完了注文数**: brokerの注文一覧で取得できた観測値です。送信結果待ち・不明を含む内部の枠予約数は第9段階の対象です。

## 5. 結果として採用する前の確認

完了マーカー、schema、28通貨・同一session、上限なし設定、CSV列数・行数、約定数量整合、観測保有数と約定復元の最大値を集計ツールで確認します。反転約定INOUTはヘッジ基準テストの対象外としてエラーにします。対象外取引、読取失敗、不明リスク、終了時未決済はレポートに要確認事項として残します。

`OnTester`到達はテスト終了イベントを受けた意味です。途中停止でも予定期間の完走を保証するものではありません。MT5標準レポートとログを確認し、予定期間、データ品質、28通貨の分析可否、DB/Lease/注文失敗の有無を確認してください。出力件数0はエントリーがなかった場合と期間未到達を区別します。期間未到達・サンプルなしは集計エラーです。

観測最大数をそのまま運用上限にせず、損益・DD・リスク・証拠金・通貨集中を併せて候補値を決めます。第9段階で上限inputと発注待ちを含む枠管理を実装し、第10段階で候補ごとに再テスト・別期間検証を行います。基準テストの取引を単純に削除して上限ありの成績とする方法は採りません。

## 6. 根拠と検証範囲

- 口座通貨による損益見積り: [MQL5 OrderCalcProfit](https://www.mql5.com/en/docs/trading/ordercalcprofit)
- 約定識別・時刻・部分決済: [MQL5 Deal Properties](https://www.mql5.com/en/docs/constants/tradingconstants/dealproperties)
- 標準成績: [MQL5 Testing Statistics](https://www.mql5.com/en/docs/constants/environment_state/Statistics)
- 終了イベント: [MQL5 OnTester](https://www.mql5.com/en/docs/event_handlers/ontester)

集計テスト17件、EAの静的契約テスト140件、実装をC#へ構文変換して外部APIをfixtureへ置き換えた観測クラス20項目を確認しました。fixtureが出力したCSVを同じ集計コマンドへ渡してMarkdown生成まで確認しています。通常版・全通貨版のMetaEditorコンパイルはエラー0・警告0です。これは実MT5の市場データによるバックテストではありません。稼働用ex5・運用DBは変更していません。

## 7. DB記録とCSV集計の使い分け（v1.11）

Viewerで結果を確認する場合は、初期値の`InpExportBaselineReport=false`のままで構いません。テスターの結果はCSV出力の設定に関係なくDBへ保存されます。本書のCSV集計コマンドを使う場合は、テスト開始前に`true`に変更してください。

| 項目 | 既存CSV | 追加DB記録 |
|---|---|---|
| 保存先 | `MstngH1Ea/Backtests/<sessionUid>/` | `mstng-h1-ea-tester.sqlite`の結果3表 |
| サンプル | Timer/Tickで最短1秒観測。同じ内容を60秒ごとへ圧縮 | 売買開始から60秒間隔、保有・待機注文のID/数量変化、開始・終了 |
| 約定 | 口座全体の履歴 | 対象28通貨・Magicのpositionに属する約定 |
| 口座残高・Equity・標準統計 | 口座全体 | 口座全体 |
| 追加分析情報 | SL追加損失見積り・通貨別買売件数も保存 | 新3表にはこの2項目を保存しない |
| 完了確認 | `status.csv`の`exportState=EXPORTED` | `recording_state=RECORDED`。統計・約定保存と終了後監査が必要 |

CSVの完了とDBの記録状態は別に確認します。どちらも`OnTester`到達だけで予定期間の完走を保証しません。DBに`FAILED`・`INTERRUPTED`・`RECORDING`が残る場合や、初期口座情報の取得失敗でsessionが作られない場合は、ログとMT5標準レポートを確認します。

DBの保存仕様・単一通貨EAとのschema互換性は[All版仕様21章](MstngH1EaAll.md)と[データベース設計書](../Database/MstngH1EaDatabase.md)、Viewerの起動・画面操作は[Viewer README](../../Services/ZigZagElliotAlertViewer/README.md)を参照してください。
