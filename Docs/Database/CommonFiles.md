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

共通定義は [CommonFilePaths.mqh](../../Include/Mstng/Common/File/CommonFilePaths.mqh)。年別DBの場合は既存の規則が優先される。2026年分は Temp\Pilot\mstng-currency-strength-pilot-2026.sqlite、2027年分は 2027\Temp\Pilot\mstng-currency-strength-pilot.sqlite となる。

## 通貨強弱の新規検証

CurrencyStrengthElliotで [Pilot](../../Scripts/Mstng/Strength/BacktestPresets/CurrencyStrengthElliot.Pilot.set) または [Build](../../Scripts/Mstng/Strength/BacktestPresets/CurrencyStrengthElliot.Build.set) を読み込む。保存開始日時・検証期間は対象年に合わせて指定する。各プリセットは同じ用途・同じ年のDBを再利用する。別の実行として保管する場合はフォルダを保ち、ファイル名に実行日などを付ける。

独自のINIでは databaseFileName に同じ相対パスを指定する。監査用の databaseBaseName も同じ値にする。旧設定・既存DBは自動で移動しない。スモークテストにはテーブルやファイルを削除する処理があるため、実行前に専用の保存先を確認する。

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
