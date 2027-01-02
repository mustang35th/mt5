# Common/Filesの検証用フォルダと旧CSV整理

保存先の基準は %APPDATA%\MetaQuotes\Terminal\Common\Files。ローカル保存を指定したスクリプトでは各端末のMQL5\Filesが基準になる。

| 用途 | 相対フォルダ |
| --- | --- |
| ElliotAsOfProbe v1.14以降の単発検証 | ElliotAsOfProbe\Snapshot |
| 連続収集（従来どおり） | ElliotAsOfProbe\実行接頭辞 |
| 旧直下CSVのうち完了記録がヘッダーのみの連続収集 | ElliotAsOfProbe\Incomplete\通貨ペア\実行接頭辞 |
| 旧StrengthLog | Archive\StrengthLog\西暦年 |
| Commonを使うDBスモークテストの既定出力 | Temp\SmokeTest |
| 通貨強弱の試行・本生成用の作業DB | Temp\Pilot、Temp\Build |
| テスターの検証専用DB | Temp\Verification |

共通定義は [CommonFilePaths.mqh](../../Include/Mstng/Common/File/CommonFilePaths.mqh) と [DatabaseDestination.mqh](../../Include/Mstng/Database/DatabaseDestination.mqh)。年別DBの場合は既存の規則が優先される。2026年分は Temp\Pilot\mstng-currency-strength-pilot-2026.sqlite、2027年分は 2027\Temp\Pilot\mstng-currency-strength-pilot.sqlite となる。

## DB保存先の選択（第30〜39弾）

LIVEの書込先は標準名に固定する。テスターでの保存先は初期値を「検証専用」とし、標準DBに記録するときだけ「標準」に切り替える。旧SET・INIのファイル名指定は保存先に反映されない。既存DBは移動・削除・合算しない。外部の `iCustom` 呼出しでは、新しい入力の型と順序を確認する。

| プログラム | 設定と動作 |
|---|---|
| ZigZagElliot、List、H1・M5 ObservationAll | `testerDatabaseTarget` は 0＝標準、1＝検証専用。検証専用では標準名の前に `Temp\Verification\` を付ける。H1観測とアラートは同じDB。M5観測と補正は別DB |
| ZigZagElliotの保存波動 | 通常チャートで「TESTER記録」を選ぶ場合も収集側と同じ保存先を選択する。LIVEのアラート保存先は変わらない |
| AlertHistory | 標準が初期値。検証専用は年別検索なし。標準選択時に旧DBの相対パスを入力すれば、そのファイルを直接参照できる。レビューは従来どおり別DB |
| CorrectionHistory | TESTER補正は検証専用が初期値。従来の直下DBを見る場合は標準を選ぶ。LIVE補正は年別の標準名 |
| CurrencyStrengthElliot | `strengthTesterTarget` は 0＝標準、1＝Pilot、2＝Build、3＝検証専用（初期値）。LIVEでPilot・Buildを選ぶと初期化を中止する |
| 順位履歴3本、Monitor、ZigZagElliot、ZigZagElliotEa、MstngEa、MstngM5Ea | 通貨強弱の参照は標準名。検証専用、Pilot、Buildは自動で参照しない。これらの機能で使う過去順位を生成する場合は通貨強弱の「標準」を明示する |
| DBスモークテスト6本 | `Temp\SmokeTest\` の各専用名に固定。テーブル・ファイルの再作成があるため本番データを置かない |

年別の規則は継続する。通貨強弱はTESTERでも年別で、検証専用の例は `Temp\Verification\mstng-currency-strength-2026.sqlite` と `2027\Temp\Verification\mstng-currency-strength.sqlite`。アラート・観測・補正のTESTERでは年を付けない。検証専用でも同じ用途のDBは実行間で再利用される。旧DBの分析スクリプトとViewerのファイル指定は引き続き使用できる。

## 通貨強弱の新規検証

CurrencyStrengthElliotで [Pilot](../../Scripts/Mstng/Strength/BacktestPresets/CurrencyStrengthElliot.Pilot.set) または [Build](../../Scripts/Mstng/Strength/BacktestPresets/CurrencyStrengthElliot.Build.set) を読み込む。保存開始日時・検証期間は対象年に合わせて指定する。各プリセットは同じ用途・同じ年のDBを再利用する。別の実行として保管する場合はフォルダを保ち、ファイル名に実行日などを付ける。

テスターINIでは `strengthTesterTarget=1`（Pilot）または `strengthTesterTarget=2`（Build）を指定する。監査用の `databaseBaseName` はそれぞれ `Temp\Pilot\mstng-currency-strength-pilot.sqlite` と `Temp\Build\mstng-currency-strength-build.sqlite` を使う。

## 旧CSVの棚卸しと復元

Windows・Python 3.11以上で、対象の旧CSVを書き込む処理が停止している間に実行する。計画ごとに新しいレポートフォルダを指定する。日付は更新日時の上限で、指定日当日は含めない。

~~~powershell
$root = Join-Path $env:APPDATA 'MetaQuotes\Terminal\Common\Files'
$tool = 'Scripts/Mstng/Tools/organize_common_files.py'
$report = 'output/common-files-review'
python -B $tool plan $root $report --before 2027-01-01
~~~

inventory.csv は全ファイル一覧、plan.json は移動対象とSHA-256を記録する。直下にある対象名の旧CSVのみを扱う。DB、ロック、他のCSV、既存のサブフォルダ内のファイルは移動しない。計画を確認後、同じレポートを指定する。

~~~powershell
python -B $tool apply $root $report
python -B $tool verify $root $report
~~~

復元する場合だけ、同じレポートで python -B $tool undo $root $report を実行する。中断時は同じ操作で再開できる。ファイルの欠落、変更、移動先の衝突があれば停止する。空フォルダは残す。history.jsonl に結果を追記するため、レポートは復元が不要になるまで保管する。
