# ZigZagElliotアラートデータベース仕様書

## H1値幅注意の保存（ZigZagElliot v3.45）

`zigzag_elliot_alert_h1_range_warnings` は `alert_id` を主キー・親アラートへの外部キーとする任意の付随テーブルです。通常版の新規アラートと同じトランザクションで保存し、既存アラートの再保存時には最初の記録を維持します。親アラート削除時はCASCADEで削除します。読取時にテーブルがない旧DBや、対象行がない場合は未記録として扱い、DDLや遡及判定は行いません。

| 列 | 内容 |
|---|---|
| `version` | 判定保存形式。初期値1 |
| `status` | `WARN`・`CLEAR`・`UNKNOWN`・`OFF` |
| `is_warning` | 注意1、該当なし／OFFは0、判定不能は-1 |
| `enabled` / `threshold_jpy_pips` | 保存時の有効設定・閾値 |
| `entry_direction` / `h1_wave_direction` | 買い／上昇1、売り／下降-1、波動未取得0 |
| `has_pips` / `h1_pips` | 元銘柄のポイント間値幅を取得済みか・絶対値pips |
| `has_jpy_pips` / `h1_jpy_pips` | JPY換算できたか・換算値幅pips |

JPY換算のレート・銘柄・取得時刻は親の `jpy_conversion_*` を共有します。注意が有効な通常版は、メールと同じ取得済みレートを保存し、保存処理で再取得しません。0という値だけで取得可否を判断せず、`has_*` と `status` を確認してください。Runの `input_text`・`input_hash` には `h1RangeWarningEnabled`・`h1RangeWarningJpyPips`・`h1RangeWarningPolicy=H1_ADOPTED_WAVE_SAME_DIRECTION_JPY_ABS_PIPS_V1` を追加します。CSV列とENTRY戦略の条件版は維持します。

## M5のEMA200・FE条件除外時のRun識別（ZigZagElliot v3.09）

通常版M5だけ、`strategy_version=MTF3IN3_M5_D1_CORRECTION_NO_EMA_FE_WAVES135_V33`で保存します。Canonical Textに`m5Ema200ConfirmationMode=NONE`と`m5Wave3FibonacciExpansionLimitEnabled=false`を記録し、`input_hash`にも反映します。実測EMA200方向・FE値の保存、DBスキーマ、CSV列、既存Runは変更しません。EAの戦略世代と条件も維持します。

## M5の第5波追加時のRun識別（ZigZagElliot v3.08）

通常版M5のM15・M5主波条件を1・3・5へ拡張したRunは、`strategy_version=MTF3IN3_M5_D1_CORRECTION_EMA_H1_STRENGTH_DIRECTION_WAVES135_V32`で記録します。Canonical Textの`m5MainWaveCondition=M15_1_OR_3_OR_5_AND_M5_1_OR_3_OR_5`を`input_text`・`input_hash`へ反映します。既存Run、スキーマ、CSV列は変更しません。

## 1. 文書情報

| 項目 | 内容 |
|---|---|
| 対象機能 | `ZigZagElliot`の`MTF_3in3`アラート履歴 |
| DBMS | MetaTrader 5組み込みSQLite |
| 通常版・List版の現行Alert Runスキーマバージョン | 10（時間足別の値動き8項目を追加） |
| 保存単位 | 実行、アラート、時間足別分析、最新Waveポイント |
| 重複時の動作 | 最初に保存したスナップショットを維持 |
| 最終更新日 | 2026-11-24 |

本書は、ZigZagElliotがアラートを出した時点の判定情報とElliott波動を、後からSQLで検索および再構成できる形式で保存する第1段階の仕様を定義します。

全28通貨をH1新規足ごとに記録する収集処理については、[ZigZagElliotH1ObservationAll仕様書](../Indicator/Observation/ZigZagElliotH1ObservationAll.md)を参照してください。

## 2. 第1段階の範囲

第1段階では次を保存します。

- 1回のインジケーターまたはテスター実行を識別する情報
- `isAlert = true`になった`MTF_3in3`アラート本体
- アラート判定に使用したMN1から現在時間足までの時間足別分析
- 各時間足の最新Waveを構成する全ZigZagポイント
- 既存CSVと照合するためのアラート本文、波動要約、CSV形式の生データ

次は第1段階の対象外です。

- `isAlert = false`の候補保存
- アラート後のMFE、MAE、SL、TPおよび決済結果
- 同じアラートの時間経過による再カウント履歴
- 年別データベース分割
- 既存CSVまたは既存DBからの履歴移行

## 3. データベースファイル

| 入力値 | 既定値 | 内容 |
|---|---:|---|
| `mtf3In3AlertDatabaseEnabled` | `true`（通常版input） | アラートDB保存を有効にする場合true |
| `mtf3In3AlertDatabaseFileName` | `mstng-zigzag-elliot-alert.sqlite` | DBファイル名 |
| `mtf3In3AlertDatabaseUseCommonFolder` | `true` | Commonフォルダを使用する場合true |
| `mtf3In3AlertTesterSaveStartTime` | `0` | 通常版v1.45のテスター専用保存開始日時。Server時刻、0は制限なし |

Commonフォルダ使用時の分割開始前の保存先は次のとおりです。

```text
%APPDATA%\MetaQuotes\Terminal\Common\Files\mstng-zigzag-elliot-alert.sqlite
```

ストラテジーテスターでDBを有効にする場合はCommonフォルダを使用します。通常チャートではCommonフォルダを無効にすると、対象ターミナルの`MQL5\Files`へ保存します。

通常版v4.24ではLIVEの `alertYearly=true`、`alertFirstYear=2027` が既定です。サーバー足の開始時刻が2027年以降なら `Common\Files\YYYY\mstng-zigzag-elliot-alert.sqlite` に保存します。H1観測は `observationYearly`・`observationFirstYear` を合わせてください。年別切替OFF・TESTER・List版は従来の指定ファイルを使います。ファイルをまたぐ参照には保存年とローカルIDの両方が必要です。既存DBの分割移行や削除は行いません。

## 4. テーブル関係

```text
zigzag_elliot_alert_runs (1)
  └─ zigzag_elliot_alerts (N)
       └─ zigzag_elliot_alert_timeframes (N)
            └─ zigzag_elliot_alert_points (N)
```

- `zigzag_elliot_alerts.run_id`は`zigzag_elliot_alert_runs.id`を参照します。
- `zigzag_elliot_alert_timeframes.alert_id`は`zigzag_elliot_alerts.id`を参照します。
- `zigzag_elliot_alert_points.alert_timeframe_id`は`zigzag_elliot_alert_timeframes.id`を参照します。
- すべての外部キーは`ON DELETE CASCADE`です。
- 接続作成時に`PRAGMA foreign_keys = ON`を実行し、有効化を確認します。

## 5. 共通データ表現

| 種別 | SQLite | MQL5 | 備考 |
|---|---|---|---|
| 主キー | `INTEGER` | `long` | `PRIMARY KEY AUTOINCREMENT` |
| 日時 | `INTEGER` | `datetime` | Unix秒 |
| 日時表示 | `TEXT` | `string` | `YYYY.MM.DD HH:MM:SS` |
| 真偽値 | `INTEGER` | `int` | 0または1、CHECK制約あり |
| 時間足 | `INTEGER` | `ENUM_TIMEFRAMES`をint化 | 表示用`*_text`も保存 |
| 価格・pips・% | `REAL` | `double` | 小数値を保持 |
| 利用不能値 | 0または空文字 | 対応型 | `is_*_available`と組み合わせる |

第1段階では暗黙のSQL NULLを使用しません。任意情報は利用可能フラグと0または空文字で表現します。これにより、未取得と有効な0をフラグで区別します。後方互換migrationで追加するH1 Observationの`spread_pips`、`pip_size`、`latest_point_is_added`および最新ポイント詳細13列は、既存テーブルへ非破壊で追加できるよう物理列をnullableとします。`spread_pips`の過去行は推測で補完せず、`NULL`を未記録、新規行の`0.0`を有効値として区別します。最新ポイント関連の過去行も`NULL`の未記録とし、新規行から実測値を保存します。

`pip_size`は、列追加前に保存された28通貨ペアについて、`symbol_name`に`JPY`を含む7ペアを`0.01`、残る21ペアを`0.0001`としてmigration時に補完します。旧Runには保存当時のMT5のPointとDigitsがないため、この補完値は対象28ペアの既知のpip規則に基づく推定値です。`schema_version = 4`以降の新しいH1 Observation Runは、対象ブローカー実シンボルの`SYMBOL_POINT`と`SYMBOL_DIGITS`から、3桁・5桁ならPoint×10、それ以外ならPointとして算出した実測値をSnapshotへ保存します。

### 5.1 分析ProfileとHash

| 項目 | 役割 |
|---|---|
| `analysis_version` | 計算式・判定ロジックの世代を識別する値 |
| `analysis_input_text` | 分析結果へ影響する設定一式を固定順序で表したCanonical Text。Runに保存 |
| `analysis_input_hash` | `analysis_input_text`のSHA-256（64桁の小文字16進数） |
| `snapshot_hash` | AlertまたはObservationへ保存した分析結果の完全性を確認するHash |

分析Profileは`analysis_version`、`analysis_input_hash`および`analysis_profile_kind`の組み合わせで識別します。`analysis_profile_kind`は、RunのCanonical TextとHashが空でなく、RunとObservationの分析バージョンおよびHashが一致する行を`profile`、それ以外を`legacy`として区別するViewer上の分類です。同じHashでも分析バージョンまたは分類が異なる行は別Profileとして検索します。

H1 Observationの`analysis_version`と`analysis_input_hash`には、保存元Runの値をそのまま複製します。Canonical TextはRunを正本とし、Observationへ重複保存しません。

既存Runへ追加された`analysis_input_text`と`analysis_input_hash`は空文字のまま保持し、推測によるバックフィルは行いません。これらのRunとObservationはLegacyとして参照できます。

## 6. `zigzag_elliot_alert_runs`

インジケーター起動またはテスター実行1回を表します。同じ`run_uid`を再保存した場合は既存IDを返し、行を追加しません。

### 6.1 列グループ

| グループ | 列 |
|---|---|
| 識別 | `id`, `run_uid`, `schema_version` |
| 実行元 | `source_mode`, `source`, `program_name`, `program_version` |
| ロジック | `strategy`, `strategy_version`, `analysis_version` |
| 分析Profile | `analysis_input_text`, `analysis_input_hash` |
| 環境 | `source_server`, `source_login`, `source_chart_id`, `terminal_build` |
| テスター | `tester_from`, `tester_to`, `tester_model` |
| 入力値 | `input_text`, `input_hash` |
| 時刻 | `started_at`, `started_at_text`, `market_started_at`, `market_started_at_text`, `created_at`, `created_at_text` |

### 6.2 インデックス

```sql
CREATE UNIQUE INDEX idx_zigzag_elliot_alert_runs_run_uid
ON zigzag_elliot_alert_runs(run_uid);

CREATE INDEX idx_zigzag_elliot_alert_runs_started_at
ON zigzag_elliot_alert_runs(started_at);
```

`run_uid`は1回の実行中に変化しません。テスターを再実行した場合は新しいRunとして扱います。

通常版v1.45のAlert Runは`schema_version = 7`を維持し、M5の`strategy_version`は`MTF3IN3_M5_CORRECTED_WAVES_V12`です。保存開始日時の追加ではスキーマや分析バージョンを更新しません。補正前後の追加保存領域については[ZigZagElliot仕様書](../Indicator/ZigZagElliot/ZigZagElliot.md)を参照してください。現行のH1 Observation Runは`schema_version = 6`、`program_version = 1.04`、`strategy_version = H1_OBSERVATION_ALL_V5`です。既存Runのバージョンは書き換えません。

通常版v1.66のH1では、`input_text`と`input_hash`に`h1H4WaveRestrictionEnabled=false`を含め、H4の波番号・第5波構造をエントリー制限に使わないことを記録します。`strategy_version`は`MTF3IN3_H1_H4_WAVE_UNRESTRICTED_V19`です。H4の波動データと構造ランクは引き続き保存します。Viewerは明示された解除設定を表示し、未記録の過去Runへ新条件を適用しません。DBスキーマと分析Profileは変更しません。

通常版v1.67のM15も`h1H4WaveRestrictionEnabled=false`を記録し、H4 FEの実効値を`m15H4MaxFibonacciExpansionPercent=0.0`として保存します。方向条件は`MN1_TO_H1_REQUIRED`、W1確認は`DIRECTION_AND_EMA200`です。`strategy_version`は`MTF3IN3_M15_H4_WAVE_UNRESTRICTED_V20`となり、H1 FEの実効値とともに`input_text`・`input_hash`で条件を識別します。H4の波動・FEデータは引き続き保存し、未記録の旧Runの条件は推測しません。

通常版v1.68のM5は、専用の`m5Mn1AndW1Ema200Required=true`を`input_text`・`input_hash`へ記録します。`strategy_version`は`MTF3IN3_M5_MN1_W1_AND_V21`です。M5のH1方向一致・W1診断列は従来の`NOT_APPLICABLE`を維持し、M5のAND条件は専用の保存設定で識別します。Viewerはこの明示trueだけを表示に使用し、未記録の旧Runへ新条件を適用しません。

通常版v1.70のM5は、`m5D1ToM5EntryPolicyEnabled=true`と`m5Mn1AndW1Ema200Required=false`を保存し、新フラグをRunのCanonical Textである`input_text`とその`input_hash`へ含めます。`strategy_version`は`MTF3IN3_M5_D1_M5_EMA3_NO_CORRECTION_V22`です。元分析のD1・H4・H1・M15・M5方向一致、H1・M15・M5のEMA200一致、H4・H1片足方向補正なしという条件を記録し、MN1・W1方向とW1・D1・H4のEMA200は要求しません。旧Runは書き換えず、新フラグ未記録の履歴に新条件を推測適用しません。M5のH1専用診断列、DBスキーマ・CSV列は変更しません。Viewerの旧MN1・W1 AND説明は旧フラグの明示trueでのみ表示され、新Runの保存済み判定結果は再計算しません。

通常版v1.71のM5は、M15・M5両方の主波1・3を必須にします。`strategy_version`は`MTF3IN3_M5_D1_M5_EMA3_WAVES13_V23`です。専用ポリシーが有効なM5のCanonical Textへ`m5MainWaveCondition=M15_1_OR_3_AND_M5_1_OR_3`を加え、`input_text`・`input_hash`でv1.70と区別します。既存Run・DBスキーマ・CSV列は変更しません。

通常版v1.72のM5は`MTF3IN3_M5_D1_M5_EMA3_WAVES13_STRENGTH_V24`を使用し、両期間の最低順位差を`m5CurrencyStrengthMinimumRankDifference`としてCanonical Textへ保存します。既存の`currencyStrengthEnabled`とM5用入力を反映した`currencyStrengthEntryFilterEnabled`も保存し、ON/OFF・閾値の変更を`input_hash`で区別します。初期値は有効・順位差4です。旧Run・DBスキーマ・CSV列は変更しません。

通常版v1.81のM5は、D1とM5の元方向一致を必須にし、H4・H1・M15の逆方向1足だけを補正します。`strategy_version`は`MTF3IN3_M5_D1_EMA3_WAVES13_STRENGTH_ONE_CORRECTION_V26`、Canonical Textの追加値は`m5DirectionCorrectionCondition=H4_OR_H1_OR_M15_ONE_WITH_D1_REQUIRED`です。補正対象・補正前後の分析・採用波動を既存列へ保存します。旧Runの条件・値は書き換えません。

通常版の新規Runは`schema_version = 9`を記録します。補正テーブルの`correction_time_frame`制約は`0, 15, 16385, 16388, 16408`、APPLIED行は`15, 16385, 16388, 16408`を許可します。初期化時に旧schema 7・8のテーブルを移行し、全列・既存行・子テーブル・索引・トリガーを保持して外部キー設定を復元します。失敗時はトランザクションを戻します。M5のM15補正をメール・通常チャート・履歴Viewerの検証と表示にも反映し、列数・CSV形式は維持します。

通常版v1.83のM5では、長中期を「最低順位差以上 OR 売買方向に合う1位・8位」、中短期を「最低順位差以上」として両期間方向一致と組み合わせます。RunのCanonical Textへ`m5LongMediumStrengthCondition=RANK_DIFFERENCE_OR_DIRECTIONAL_EXTREME`と`m5MediumShortStrengthCondition=RANK_DIFFERENCE_REQUIRED`を追加し、`strategy_version`を`MTF3IN3_M5_D1_EMA3_WAVES13_LONG_EXTREME_OR_V27`へ更新します。最低順位差・フィルタ有効設定は既存項目で記録し、`schema_version = 9`、DB列・CSV列は維持します。旧Runへ新条件は推測適用しません。

通常版v2.62のM5は、中短期にも方向に合う1位・8位のOR条件を追加します。両期間の方向一致と、各期間の「最低順位差以上 OR 買う通貨1位 OR 売る通貨8位」を必須にします。`m5MediumShortStrengthCondition=RANK_DIFFERENCE_OR_DIRECTIONAL_EXTREME`へ変更し、`strategy_version`は`MTF3IN3_M5_D1_EMA3_WAVES13_BOTH_EXTREME_OR_V28`とします。既存のCanonical Textと`input_hash`で旧条件と区別し、過去Run・DBスキーマ・CSV列は変更しません。

### 6.3 テスター保存開始設定の記録

通常版v1.45の`mtf3In3AlertTesterSaveStartTime`は、指定値と実効開始日時を既存の`input_text`へ記録し、その内容を`input_hash`へ反映します。通常チャートでは実効開始日時を`0`とします。分析条件を変える設定ではないため、`analysis_input_text`・`analysis_input_hash`は変更しません。Runは初期化時に作成し、指定日時への到達まで作成を遅らせません。既存Runの内容は書き換えません。

## 7. `zigzag_elliot_alerts`

1回の`MTF_3in3`アラート判定を表す親テーブルです。80列のV4検証CSVの主要値に、DB用識別子、リスク、本文および波動要約を加えます。

### 7.1 列グループ

| グループ | 主な列 |
|---|---|
| 識別 | `id`, `run_id`, `event_uid`, `market_signal_key`, `snapshot_hash` |
| 時刻 | `server_time`, `jst_time`, `current_bar_time`, `signal_reference_point_time`と各`*_text` |
| 市場 | `symbol_name`, `time_frame`, `time_frame_text`, `magic_number`, `strategy`, `side` |
| 判定 | `is_judge`, `signal_count`, `entry_count`, `is_entry_count_match`, `is_entry_evaluated`, `is_alert`, `is_entry`, `entry_result`, `is_send_mail` |
| 現在波 | `current_elliot_label`, `is_entry_wave` |
| EMA・Spread | `close_ema200_diff_pips`, `max_close_ema200_diff_pips`, `is_ema200_distance_within`, `spread_pips` |
| H1 W1確認 | `w1_confirmation_mode`, `w1_confirmation_state`, W1取得・有効・方向一致、EMA200方向・一致、ルール通過フラグ |
| H1方向一致 | `h1_direction_alignment_mode`, `h1_direction_alignment_state`, 取得・有効、基準方向、MN1・W1一致、ルール通過フラグ |
| 通貨強弱 | 有効・取得状態、計算バージョン、Run ID、M5時刻、基軸／決済通貨順位と順位差 |
| 価格・リスク | `reference_price`, `is_stop_loss_available`, `stop_loss`, `risk_pips` |
| H1構造 | `h1_structure_rank`, `is_h1_structure_valid`, `is_h1_structure_late`, `is_h1_direction_exception` |
| 監査用テキスト | `alert_title`, `alert_text`, `wave_summary_text`, `elliot_csv_text` |
| 保存時刻 | `created_at`, `created_at_text` |

EMA200距離は`abs(Close[1] - EMA200[1])`で算出します。`max_close_ema200_diff_pips`はH1で50.0、M15・M5で25.0で、絶対距離が上限以下なら`is_ema200_distance_within = 1`を保存します。現行H1ではこの値を診断用にのみ使い、距離超過でエントリーを制限しません。M15・M5の超過候補と、制限廃止前のH1履歴は`entry_result = EMA200_DISTANCE_REJECTED`として保存されます。

H1のW1確認は、W1の3本Stochasticによる分析方向とW1 EMA200方向を、H1のエントリー方向へ照合します。`OBSERVE_ONLY`はOR条件の結果だけを記録してエントリーを制限しません。`DIRECTION_OR_EMA200`はどちらか一方、`DIRECTION_AND_EMA200`は両方の一致を要求し、`OFF`は確認を無効にします。既定値は`OBSERVE_ONLY`です。

既存行は推測で再判定せず、`OFF`、`NOT_EVALUATED`および各フラグの既定値でW1確認のLegacyとして保持します。

H1方向一致はH1の3本Stochastic多数決方向を基準にします。`D1_TO_H1`は従来のD1・H4・H1一致条件を維持し、`MN1_TO_H1_OBSERVE`はMN1・W1・D1・H4・H1の一致結果を記録するだけでエントリーを制限しません。`MN1_TO_H1_REQUIRED`は同じ5足の全一致を必須にします。`W1_TO_H1_WITH_MN1_OR_EMA200_REQUIRED`はW1・D1・H4・H1の全一致に加え、MN1方向またはW1 EMA200方向のどちらか一方がH1方向と一致することを必須にします。REQUIREDモードは取得不能または不正値をfail-closedで拒否します。

通常版`ZigZagElliot`のH1はv1.65から`MN1_TO_H1_REQUIRED`とW1確認の`DIRECTION_AND_EMA200`を組み合わせ、MN1方向とW1 EMA200の両方を必須にします。Run設定とAlert診断にもこの既存2モードを保存します。M15・一覧Alert・EAは従来の`W1_TO_H1_WITH_MN1_OR_EMA200_REQUIRED`を維持します。既存モードを使用するためDBスキーマと過去レコードは変更しません。

`MN1_TO_H1_REQUIRED`と`W1_TO_H1_WITH_MN1_OR_EMA200_REQUIRED`ではW1分析方向の一致がすでに必須です。そのためW1確認を`DIRECTION_OR_EMA200`にすると方向条件で常に通過し、`DIRECTION_AND_EMA200`にすると実質的にW1 EMA200一致が追加条件になります。`MN1_TO_H1_OBSERVE`は記録だけなので、既存のW1確認ゲート動作を変えません。

Alert DBと80列のV4検証CSVは`isAlert = true`の候補だけを保存します。REQUIREDモードで不一致、`UNAVAILABLE`または`INVALID`となった候補はSignalCount加算前に拒否されるため、Alert行や検証CSV行自体が生成されません。不一致状態を比較用に保存する場合は`MN1_TO_H1_OBSERVE`を使用します。DBスキーマをV5へ更新しても、検証CSVの形式と列数はV4・80列のまま変更しません。

診断状態は`NOT_APPLICABLE`、`D1_TO_H1`、`FULL_BUY`、`FULL_SELL`、`MN1_MISMATCH`、`W1_MISMATCH`、`MN1_W1_MISMATCH`、`EMA200_FALLBACK_BUY`、`EMA200_FALLBACK_SELL`、`MN1_EMA200_MISMATCH`、`UNAVAILABLE`および`INVALID`を保存します。`EMA200_FALLBACK_BUY`と`EMA200_FALLBACK_SELL`はMN1不一致をW1 EMA200方向の一致で補完した通過状態、`MN1_EMA200_MISMATCH`はMN1とW1 EMA200のどちらもH1方向に一致しない拒否状態です。`NOT_EVALUATED`はLegacy専用です。既存行は非破壊migrationでモード`D1_TO_H1`、状態`NOT_EVALUATED`、方向`NONE`、各フラグ`0`として保持し、ViewerでLegacy表示します。新しいRunはH1方向一致モードとW1確認モードを`input_text`と`input_hash`へ含めます。

既存共有DBにH1方向一致診断列がすでに存在しても、旧CHECK制約では新しいモードと状態を保存できません。V5 migrationは`sqlite_master`のテーブル定義から旧CHECK制約を検出し、トランザクション内で対象2列の値を一時列へコピーして制約だけを拡張します。永続列の追加、既存値の再判定およびRunの書き換えは行わず、再実行しても変更が重複しません。

`signal_reference_point_time`は現在時間足の`getLatestPoint2()`の時刻です。確定済みを保証する名称ではありません。

### 7.2 自然キー

実行内の一意性は次の組み合わせで保証します。

```sql
UNIQUE(
    run_id,
    symbol_name,
    time_frame,
    magic_number,
    strategy,
    current_bar_time,
    signal_reference_point_time,
    side
)
```

さらに`UNIQUE(run_id, event_uid)`を設定します。

`market_signal_key`はRunをまたいだ同一市場シグナルの比較用であり、一意ではありません。接続サーバー、シンボル、時間足、現在バー時刻、シグナル基準ポイント時刻、戦略、売買方向から生成します。テスターを設定違いで実行した場合も、それぞれのRunへ同じ市場シグナルを保存できます。

### 7.3 重複方針

同一自然キーが存在する場合は次のように処理します。

1. 既存Alert IDと`snapshot_hash`を読みます。
2. hashが同じ場合は保存済みとして成功を返します。
3. hashが異なる場合も既存行と子行を更新しません。
4. hash差異をINFOへ記録し、最初のスナップショットを維持します。

Alertの`snapshot_hash`はアラート判定、H1方向一致診断、時間足別分析および保存対象となる最新Wave全ポイントから生成します。H1 Observationの`snapshot_hash`は、取得時の`spread_pips`、`pip_size`および時間足別の最新ポイント詳細を含む保存対象の観測結果から生成します。Hash payloadは`H1_OBSERVATION_V5`です。既存行のHashは再計算しません。いずれも分析設定を識別する`analysis_input_hash`とは用途が異なります。

同一シグナルの再カウント推移が必要になった場合は、第2段階以降でRevisionテーブルを追加します。

## 8. `zigzag_elliot_alert_timeframes`

1アラートに対する時間足別Elliott分析を保存します。H1チャートではMN1、W1、D1、H4、H1の5行です。

### 8.1 一意性と順序

```sql
UNIQUE(alert_id, time_frame)
UNIQUE(alert_id, time_frame_order)
```

`time_frame_order`は上位足から0始まりです。

```text
0=MN1, 1=W1, 2=D1, 3=H4, 4=H1
```

### 8.2 列グループ

| グループ | 主な列 |
|---|---|
| 識別 | `id`, `alert_id`, `time_frame`, `time_frame_text`, `time_frame_order`, `is_current_time_frame` |
| Elliott方向 | `is_buy`, `buy_sell_label` |
| 最新Wave | `wave_count`, `latest_wave_index`, `is_wave_confirmed`, `is_wave_motive`, `is_wave_uptrend`, `wave_trend_label`, `previous_last_elliot_label` |
| 最新ポイント要約 | `point_count`, 最新Elliott番号・ラベル、最新下位波番号・ラベル |
| OHLC | 1本前確定足と現在足のOHLC |
| FE価格 | 利用可能フラグ、61.8～200.0%価格、FE200距離 |
| Oscillator | 総合方向、3本ストキャスの並び・値・継続数 |
| GMMA | trend count、cross count、EMA30、EMA60、距離 |
| ATR・EMA200 | ATR14、EMA200価格・傾き・方向・継続数 |
| 値動き | 判定有効性、分類、平均値幅、基準ATR、活動度、スプレッド比較、対象確定足時刻 |
| 監査 | `raw_csv_text`, `created_at`, `created_at_text` |

`point_count`は同じ時間足行に紐づくPoint実件数と一致しなければなりません。

### 8.3 値動きの保存（schema 10）

`zigzag_elliot_alert_timeframes` と `zigzag_elliot_alert_corrected_timeframes` に同じ8項目を保存します。M5だけに限定せず、アラートに含まれる各時間足の `Oscillator.priceMovement` を保存時にコピーします。DB保存のための価格再取得や再計算は行いません。通常版・List版の新規Alert Runはschema 10、過去Runのバージョンは維持します。

| 列 | SQLite型 | 内容 |
|---|---|---|
| `is_price_movement_valid` | INTEGER | 1＝有効、0＝未保存・判定不能 |
| `price_movement_level` | INTEGER | 0＝不明、1＝静か、2＝通常、3＝活発 |
| `price_movement_average_range_pips` | REAL | 直近3本の確定足（shift 1～3）の平均高安差 |
| `price_movement_reference_atr_pips` | REAL | 直近3本より前のATR14（shift 4） |
| `price_movement_activity_ratio` | REAL | 平均高安差÷基準ATR |
| `is_price_movement_spread_valid` | INTEGER | 1＝スプレッド倍率取得済み、0＝取得不能 |
| `price_movement_range_spread_ratio` | REAL | 平均高安差÷分析時のスプレッド |
| `price_movement_reference_bar_time` | INTEGER | 最新確定足（shift 1）の開始時刻。サーバー時刻 |

数値は表示用の丸めをせず保存します。既存の `atr14_pips` は現在足のATRであり、値動き用の基準ATRとは別です。分類は活動度0.8未満が静か、0.8以上1.2未満が通常、1.2以上が活発です。値幅0は有効な静かな相場として扱います。

新規Runの `input_text` と対応する `input_hash` に `priceMovementVersion=PRICE_MOVEMENT_V1`、確定足本数3、ATR期間14、参照shift 4、分類閾値0.8・1.2を含めます。共通のElliott分析ProfileとObservationのバージョンは変更しません。

既存DBは初期化時に不足列だけをトランザクション内で追加します。既存行は8項目とも既定値0となり、過去履歴から推測して埋めません。既存の一部列がある場合は保存値を維持し、不足列だけ追加します。旧列構成のDBを履歴Readerで開いた場合も読み取り専用のまま対応し、8列が揃わない場合は値動き全体を未保存として復元します。

値動きが判定不能でも他の分析結果は保存します。スプレッド比較だけ取得できない場合は、値幅・ATR・活動度の有効な結果を残します。集計では必ず `is_price_movement_valid = 1`、スプレッド比較にはさらに `is_price_movement_spread_valid = 1` を指定し、未取得の0値を有効データへ混ぜないようにします。

通常・補正後のスナップショット比較ハッシュにも8項目を含めます。`raw_csv_text` と既存CSVの列数は変更しません。今回の対象はアラートDBのみで、28通貨のM5/H1 Observationテーブルへの値動き保存は含みません。

## 9. `zigzag_elliot_alert_points`

各時間足の最新Waveを構成する全ポイントを、古い順に保存します。

### 9.1 一意性と順序

```sql
UNIQUE(alert_timeframe_id, point_order)
```

`point_order = 0`が最新Wave内の最古ポイントです。各時間足で次を保証します。

- `is_latest = 1`は末尾の1点
- 現在時間足の`getLatestPoint2()`だけ`is_signal_reference = 1`
- `bar_index`は保存時点の値であり、後から再計算しない

### 9.2 列グループ

| グループ | 主な列 |
|---|---|
| 識別 | `id`, `alert_timeframe_id`, `point_order`, `is_latest`, `is_signal_reference` |
| 価格・足 | `rate`, `bar_index`, `bar_time`, `bar_time_text`, 次バー利用可能フラグ・時刻 |
| Wave位置 | `wave_bars_from_start`, `is_peak`, `is_added_point`, `pips_diff` |
| Fibonacci | retracement利用可能フラグ・%、depth zone、expansion利用可能フラグ・% |
| Elliott | alphabetフラグ、Elliott番号・ラベル、下位波利用可能フラグ・番号・ラベル、補正前波利用可能フラグ・番号・ラベル |
| 補正・保存 | `is_correct`, `created_at`, `created_at_text` |

MQL5 Entityの`timeFrame`は、保存時に対応する時間足親IDを割り当てるための論理フィールドです。Pointテーブルには保存しません。

## 10. 保存処理

### 10.1 初期化

1. `ZigZagElliotAlertDatabaseContext`でDBを開きます。
2. 外部キーを有効化します。
3. Run、Alert、TimeFrame、Pointの順にテーブルとインデックスを準備します。
4. 実行開始時に`saveRun()`を呼び、Run IDを保持します。

### 10.2 アラート保存

```text
isAlert=true
  → Snapshot生成
  → BEGIN
  → 自然キー検索
      ├─ 既存: 最初のSnapshotを維持してCOMMIT
      └─ 新規: Alert → TimeFrame → Pointを保存
  → 件数・対応時間足を確認
  → COMMIT
```

Alert、TimeFrame、Pointは1トランザクションです。途中で1件でも失敗した場合はROLLBACKし、Entityへ一時設定したIDを0へ戻します。

Pointの論理`timeFrame`とTimeFrameの`time_frame`を照合して、`alert_timeframe_id`を割り当てます。対応しないPointが1件でも残った場合は保存全体を失敗させます。

### 10.3 通常版テスターの保存開始日時

`MQLInfoInteger(MQL_TESTER)`がtrueかつ`mtf3In3AlertTesterSaveStartTime > 0`の場合、分析時の`currentOhlcBarTime`が指定したServer日時以上の場合だけ10.2のDB保存へ進みます。比較はバー開始時刻に対して行い、同時刻を含めます。0指定と通常チャートでは日時による保存制限を行いません。

履歴準備後の分析・補正分析・Signal Countは開始日時より前も連続して処理し、開始日時に達してもリセットしません。元の親Alert・時間足・ポイントと補正メタデータ・補正時間足・補正ポイントには同じ日時条件を適用し、片側だけを保存しません。期間条件を通過しても`isAlert = false`は保存対象外です。保存開始設定は既存のDB無効・最適化中の保存除外を解除しません。

DB保存が有効な場合、初期化時に保存開始方針をINFOへ記録します。開始日時を指定したテスターでは、日時条件を初めて満たした分析バーと最初のDB保存成功を、各Runで別々に1回だけINFOへ記録します。履歴準備完了のログはこれらと分けます。最初の対象バーで必ず保存が発生する仕様ではありません。

例：GBPAUD・M5、テスト期間`2021.01.01`～`2026.09.19`、保存開始`2026.08.01 00:00:00`（Server時刻）。履歴準備後から分析状態を引き継ぎ、指定日時以降に開始するバーのAlertだけを保存します。この期間指定自体は、必要な履歴の取得・分析成功を保証しません。

## 11. CSVとの関係

DB保存と既存CSV保存は独立した設定です。テスターの保存開始日時はDBだけに適用し、開始日時より前の分析CSV・Alert検証CSVも既存の出力条件に従います。

| DB | CSV | 動作 |
|---|---|---|
| ON | ON | DBとCSVへ保存 |
| ON | OFF | DBだけ保存 |
| OFF | ON | CSVだけ保存 |
| OFF | OFF | 保存しない |

DBでは検索しやすい正規化列を使用し、既存CSV形式は`elliot_csv_text`と時間足別`raw_csv_text`へ監査用として残します。

## 12. 失敗時の動作

- DB初期化失敗時はERRORを出してDB保存だけを無効化し、既存アラート処理を継続します。
- Snapshot保存失敗時はERRORを出して部分レコードを残さず、CSVと既存アラート処理を継続します。
- DB保存結果はElliott分析結果やアラート条件を書き換えません。
- 最適化中は複数エージェントの同一ファイル書き込みを避けるため、DB保存対象外とします。

## 13. スモークテスト

`Scripts/Mstng/Database/Alert/ZigZagElliotAlertDatabaseSmokeTest.mq5`は専用ファイルを使用します。

```text
mstng-zigzag-elliot-alert-smoke-test.sqlite
```

既定FixtureはGBPAUD、H1、BUYです。

| 時間足 | ポイント数 |
|---|---:|
| MN1 | 2 |
| W1 | 3 |
| D1 | 4 |
| H4 | 5 |
| H1 | 6 |
| 合計 | 20 |

次を自動検証します。

- Run、Alert、5時間足、20ポイントを保存できること
- 同じRunとSnapshotを再保存してIDと件数が増えないこと
- `point_order`合計が35で、ポイント順が欠落していないこと
- 各時間足の`point_count`と子Point件数が一致すること
- H1方向一致診断8列の保存値とLegacy migration既定値が一致すること
- V5の新モードと3つの診断状態がfresh DBのCHECK制約へ含まれること
- 旧CHECK制約を持つDBを非破壊でV5へ移行し、既存行を保持できること
- V5 migrationを連続実行しても重複変更やエラーが発生しないこと
- 最新ポイントが時間足ごとに1件、シグナル基準ポイントが全体で1件であること
- 対応する時間足がないPointを混ぜた保存が失敗し、親子行とEntity IDを残さないこと
- `PRAGMA foreign_keys = 1`
- `PRAGMA foreign_key_check`が0行
- `PRAGMA integrity_check`が`ok`

ROLLBACK検証では意図的に対応時間足のないPointを渡すため、永続化サービスのERRORが1回出た後にスモークテストの成功INFOが出ます。このERRORは検証用に期待される出力です。

`recreateDatabaseObjects = true`でテーブルを削除できるのは、誤操作防止のため既定の`mstng-zigzag-elliot-alert-smoke-test.sqlite`だけです。別名を検証する場合は`recreateDatabaseObjects = false`を使用します。本番DBファイル名を指定して実行してはいけません。

## 14. 確認用SQL

アラート件数を確認します。

```sql
SELECT symbol_name,
       time_frame_text,
       side,
       COUNT(*) AS alert_count
FROM zigzag_elliot_alerts
GROUP BY symbol_name, time_frame_text, side
ORDER BY symbol_name, time_frame_text, side;
```

H1アラートの時間足別最新Waveを確認します。

```sql
SELECT alert.id,
       alert.symbol_name,
       alert.current_bar_time_text,
       time_frame.time_frame_text,
       time_frame.buy_sell_label,
       time_frame.latest_elliot_label,
       time_frame.point_count
FROM zigzag_elliot_alerts AS alert
INNER JOIN zigzag_elliot_alert_timeframes AS time_frame
        ON time_frame.alert_id = alert.id
WHERE alert.time_frame_text = 'H1'
ORDER BY alert.current_bar_time, time_frame.time_frame_order;
```

1アラートの波動ポイントを復元します。

```sql
SELECT time_frame.time_frame_text,
       point.point_order,
       point.bar_time_text,
       point.rate,
       point.elliot_label,
       point.sub_elliot_label,
       point.fibonacci_percent,
       point.fibonacci_expansion_percent,
       point.is_latest,
       point.is_signal_reference
FROM zigzag_elliot_alert_timeframes AS time_frame
INNER JOIN zigzag_elliot_alert_points AS point
        ON point.alert_timeframe_id = time_frame.id
WHERE time_frame.alert_id = ?1
ORDER BY time_frame.time_frame_order, point.point_order;
```

自然キー重複を確認します。0行が正常です。

```sql
SELECT run_id,
       symbol_name,
       time_frame,
       magic_number,
       strategy,
       current_bar_time,
       signal_reference_point_time,
       side,
       COUNT(*) AS record_count
FROM zigzag_elliot_alerts
GROUP BY run_id,
         symbol_name,
         time_frame,
         magic_number,
         strategy,
         current_bar_time,
         signal_reference_point_time,
         side
HAVING COUNT(*) > 1;
```
