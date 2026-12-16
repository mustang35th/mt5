# エリオット波動履歴・値幅集計DB 保存仕様

## 1. 状態と目的

2026-12-05時点で、9テーブルのスキーマ、元CSVの取込・検証・復元、波動追跡結果の保存・再開・読取検証、採用規則と集計明細・集計値の保存・読取検証を実装。MQL5 DAOは未実装。

2026-12-06の拡張では、USDJPY・EURUSD・GBPJPYのH1を2021-01-01以上2026-10-01未満まで連続収集し、
元観測DBと副次波DBへの保存・追跡・2021年/2022年の年別集計・既存45か月との照合を完了した。結果は末尾の69か月完了記録を参照。

DDLは [elliot_wave_history_schema.sql](../../Scripts/Mstng/Analysis/WaveHistory/elliot_wave_history_schema.sql)、取込処理は [import_elliot_wave_history.py](../../Scripts/Mstng/Analysis/WaveHistory/import_elliot_wave_history.py)、追跡保存は [persist_elliot_wave_history.py](../../Scripts/Mstng/Analysis/WaveHistory/persist_elliot_wave_history.py)、集計保存は [aggregate_elliot_wave_history.py](../../Scripts/Mstng/Analysis/WaveHistory/aggregate_elliot_wave_history.py) を正とする。

`ElliotAsOfProbe` の確定足ごとの保存データを取り込み、推進区間（第1・第3・第5波）の完了・更新・消失・再出現を保持する。採用ルールを変更しても、保存当時の観測から再判定・再集計できる構造にする。

最初の対象はUSDJPY・H1、2026-07-01以上2026-10-01未満の保存済み1,584観測。上位足のMN1・W1・D1・H4情報も根拠として保存するが、これらの足の推進区間を収集済みとは扱わない。

## 2. 保存先と実装範囲

- 研究用の独立したSQLiteファイル `elliot-wave-history.sqlite` を使用する。初回の既定出力先は `output/elliot-wave-history-study/`。
- Pythonのオフライン取込から開始する。運用中のアラートDB・M5観測DBやMT5の分析処理には変更を加えない。
- 年別分割は初版では行わない。年をまたぐ波動の起点・更新・後続点を同じDBで参照できるようにする。
- 元CSVを読み取り専用で取り込み、元ファイルを更新・削除しない。DBにもCSV相当の全項目と行順を保存する。
- 波動の観測履歴は毎回保存する。変更がない観測も保持し、連続観測と欠落を区別する。差分圧縮は初版では行わない。

## 3. 保存する三層

| 層 | 保存内容 | 更新方針 |
|---|---|---|
| 元観測 | 収集情報・各観測のrun／frames／points／legs全項目 | 取込確定後は不変 |
| 追跡結果 | 波動の識別・観測履歴・イベント・関連候補 | 追跡処理の版ごとに生成 |
| 集計結果 | 採用ルール・期間・採用／除外理由・比較値 | 集計実行ごとに生成 |

波動本体に固定の `is_adopted` を持たせない。採否は集計期間・採用ルール・観測打切り時点によって変わるため、集計結果側に保存する。

## 4. 識別と時刻・値の表現

### 識別

- 収集単位は元index／collectionと、全観測の4種CSVをまとめた一つのデータセット。ファイルの保存場所だけが変わっても同一として扱う。
- `source_hash` は形式版、index／collectionのSHA-256、時刻順に並べた各CSVの役割・内容SHA-256を正規化したmanifestから生成する。絶対パスはハッシュに含めない。
- 分析条件は銘柄、分析ハッシュ・版、Wave数、最大取得本数、モデル、テスター時間足を保持する。LIVE／TESTER、サーバー、収集プログラム版・ハッシュは取得できたものだけ保持する。現行CSVにない情報は `UNKNOWN`／NULLとし、現在の端末から推測して埋めない。
- 別の収集実行は、分析設定が同じでも自動結合しない。期間が重なる再テストを合算しない。初版の集計入力は一つの追跡実行に限定する。
- 波動キーは追跡実行内の `timeframe + direction + wave_number + start_time`。起点価格・終点・配列内wave_indexは識別キーに含めない。
- 起点価格の変更は履歴上の改訂、波番号の変更は別キーとする。候補の関連を保存しても、自動的に同一波動へ統合しない。

### 共通表現

| 項目 | 保存方法 |
|---|---|
| ID | SQLite INTEGER主キー。MQL5側へ展開する場合はlong |
| 観測・ポイント時刻 | 元のMT5サーバー時刻を表すINTEGER秒。UTCの実時刻と断定しない |
| 表示日時 | 数値から `YYYY.MM.DD HH:MM:SS` を生成。JST変換・OSローカル時刻変換をしない |
| 価格・pip_size・pips | 検索用REALと元の数値文字列を保持。原文は観測payloadに残す |
| 方向 | UP／DOWN。売買シグナルとは区別する |
| 真偽値 | INTEGERの0／1、CHECK制約 |
| 未取得・非該当 | NULL。0 pips、false、時刻0で代用しない |
| JSON | UTF-8のTEXT。キー順・行順の正規化方法と形式版を固定する |

ポイント時刻は足の開始時刻。観測基準時刻 `anchor_time`、実際の評価時刻 `evaluated_time`、直前確定足の開始時刻 `closed_bar_time` を分ける。所要時間は終点−起点の経過時間で週末を含む。通常pipsを保存し、JPY換算や取引損益とは混同しない。

## 5. テーブル

テーブル名・列名は既存DBのsnake_caseに合わせる。以下は主要項目。DDLでは実行をまたぐ参照を防ぐための補助列・複合制約も定義する。時刻順、完了根拠、イベントの意味など、行をまたぐ業務条件は各書込処理で検証する。

### 5.1 `wave_collections` — 元データセット

`id`、`source_hash`（UNIQUE）、`source_format_version`、`manifest_json`、`cohort_json`、`symbol_name`、`environment`、`server_name`、`provenance_json`、`period_start`、`period_end_exclusive`、`expected_observations`、`source_collection_json`、`import_status`、`import_error`。

manifestには各CSVの相対名・SHA-256・存在有無とindex行を保存する。元収集状態（FINISHED等）とDB取込状態（IMPORTING／READY／PARTIAL／FAILED）は別項目。FINISHEDでも欠落・不正な観測があればREADYにしない。

### 5.2 `wave_observations` — 確定足ごとの元観測

`id`、`collection_id`、`sequence_no`、`anchor_time`、`evaluated_time`、`closed_bar_time`、`source_status`、`validation_status`、`error_code`、`error_detail`、`payload_version`、`payload_hash`、`payload_json`。

- UNIQUE `(collection_id, sequence_no)` と `(collection_id, anchor_time)`。
- payloadにはrun／frames／points／legsの全列・元文字列・行順と、元index行を保持する。MN1〜H1の分析範囲・OHLC監査結果も含める。
- 欠落・読込失敗は失敗観測として残す。取得できなかった表はNULLで表し、「取得成功で0行」の空配列と区別する。壊れた入力の根拠はmanifest・エラー詳細と、読めた原文で保持する。
- 日付順序や重複anchorなど収集全体が不正な場合は取込をFAILEDにし、正常な観測順を捏造しない。
- index／collectionの構文不正や危険なファイル名は、manifestを構築できないため登録前に拒否する。manifest構築後に分かる順序・件数の不整合はcollectionをFAILEDとして残す。

### 5.3 `wave_tracking_runs` — 追跡処理の実行

`id`、`collection_id`、`tracker_version`、`tracker_source_hash`、`tracking_config_hash`、`completion_policy_version`、`status`、`last_committed_sequence_no`、`error_detail`。

UNIQUE `(collection_id, tracker_version, tracker_source_hash, tracking_config_hash, completion_policy_version)`。追跡処理の変更時は別実行を生成し、以前の波動・イベントを上書きしない。状態はBUILDING／READY／PARTIAL／FAILED。失敗・曖昧判定を含む実行はPARTIALで、初版の主集計入力にはしない。

### 5.4 `wave_legs` — 波動の識別

`id`、`tracking_run_id`、`timeframe`、`direction`、`wave_number`、`start_time`、`legacy_key`。

UNIQUE `(tracking_run_id, timeframe, direction, wave_number, start_time)`。`wave_number` は1／3／5。現行JSONのキーを `legacy_key` に保持する。

最新pipsや初回完了値をここへ上書きしない。最終状態は観測履歴とイベントから得る。同じキーに複数候補が出た場合も、識別行を増やして曖昧さを解消したことにしない。

### 5.5 `wave_leg_observations` — 波動の観測履歴

`id`、`tracking_run_id`、`leg_id`、`observation_id`、`candidate_no`、`candidate_count`、`identity_status`、`tracker_version_no`、`source_wave_index`、`source_leg_row_no`、`start_point_index`、`end_point_index`、`start_time`、`end_time`、`start_price`、`end_price`、`pip_size`、`pips`、`elapsed_seconds`、`leg_status`、`start_added`、`end_added`、`start_correct`、`end_correct`、`constituent_points`、`is_complete`、`completion_evidence_json`。

- UNIQUE `(tracking_run_id, observation_id, leg_id, candidate_no)`。候補番号は元legsの行順で安定させる。
- 通常は候補1件。複数なら全件保存し、`identity_status=AMBIGUOUS`、追跡上の版番号はNULLとする。任意の候補を最新状態に採用しない。
- 現行trackerの版番号は値・フラグの変更で増え、完了状態だけの変更では増えない。**版番号を観測履歴の一意キーにしない**。
- 消失・欠落に対して架空の価格行を作らない。不在は元観測とイベントで表す。
- 完了根拠に、起点・終点・反対方向の後続点の元points行参照を保存する。第5波では補正波の起点・A点の参照と経路も保存する。補完・補正でない確定足上の実点という判定を再確認できるようにする。
- 現行trackerのJSONには完了根拠の全参照がないため、元観測payloadから同じ条件で構築し、既存の完了判定と一致することを検証する。旧JSONの値だけから根拠を推測して埋めない。
- `is_complete=1` はその観測で完了条件を満たした意味。後から変更されない保証ではない。

### 5.6 `wave_events` — 完了・変更・不在のイベント

`id`、`tracking_run_id`、`event_sequence_no`、`observation_id`、`leg_id`（全体GAPはNULL）、`event_type`、`tracker_version_no`、`before_leg_observation_id`、`after_leg_observation_id`、`reason_code`、`reappearance_type`、`previous_seen_at`、`detail_version`、`detail_json`。

UNIQUE `(tracking_run_id, event_sequence_no)`。同じ観測・同じ波動でもUPDATED／REOPENED／完了など複数イベントがあり得るため、イベント順序を保持する。

| 種類 | 保存内容 |
|---|---|
| DISCOVERED／UPDATED | 発見値、変更前後の観測参照・値 |
| BASELINE_COMPLETE／COMPLETED／COMPLETE_AFTER_GAP／REVISED_COMPLETE | 種類を維持し、該当観測と完了根拠を参照 |
| REOPENED | 再開した観測。値幅変更の有無と同一視しない |
| LOST | 直前の値、出力範囲、理由、候補の波番号・関連キー |
| REAPPEARED | 最終成功観測、復帰前後の値、変更項目、SAME_GEOMETRY／GEOMETRY_CHANGED／UNKNOWN |
| GAP | 観測失敗・欠落などの理由。波動の無効化やLOSTに置換しない |
| AMBIGUOUS | 同じキーの複数候補と該当観測 |

消失理由はBEFORE_OUTPUT_RANGE／AFTER_OUTPUT_RANGE／ORIGIN_REMAINS_WITHOUT_SAME_LEG／ORIGIN_ABSENT_INSIDE_OUTPUT_RANGE／WAVE_NUMBER_CHANGED_CANDIDATE／UNKNOWN。価格履歴不足や内部分析の原因を証明した分類ではなく、保存出力から分かる状態として扱う。

### 5.7 `wave_number_links` — 波番号変更の関連候補

`id`、`tracking_run_id`、`lost_event_id`、`from_leg_observation_id`、`to_leg_observation_id`、`match_policy_version`、`source_candidate_count`、`target_observation_count`。

UNIQUE `(lost_event_id, from_leg_observation_id, to_leg_observation_id)`。変更前後の波動・波番号・値は参照先から取得する。同方向かつ起終点の時刻・価格が同じで波番号が異なる候補を保存する。逆向きの再変更も別のイベントとして残す。候補が複数でも消さず、DB上の波動IDを統合しない。

### 5.8 `wave_aggregation_runs` — 集計条件と打切り

`id`、`tracking_run_id`、`policy_version`、`aggregator_source_hash`、`parameters_hash`、`parameters_json`、`period_start`、`period_end_exclusive`、`cutoff_observation_id`、`cutoff_event_sequence_no`、`status`、`summary_json`。

集計は一つのREADYな追跡実行を対象に、観測・イベントの打切りを固定して行う。期間や除外ルール、分位点計算、元データハッシュをparametersに保存する。同一入力・条件の再実行は既存READY結果を返す。条件変更は別の集計実行とする。

UNIQUE `(tracking_run_id, policy_version, aggregator_source_hash, parameters_hash, cutoff_observation_id, cutoff_event_sequence_no)`。parametersの正規化内容には期間を必ず含める。READYにする前に必須の打切り・条件がNULLでないことを検証する。

### 5.9 `wave_aggregation_items` — 採否と比較明細

`id`、`aggregation_run_id`、`leg_id`、`disposition`、`first_completion_event_id`、`first_completion_kind`、`first_leg_observation_id`、`last_leg_observation_id`、`last_presence_status`、`last_seen_complete`、`reopened_count`、`latest_geometry_changed`、`exclusion_detail_json`。

UNIQUE `(aggregation_run_id, leg_id)`。打切りまでに登場した全キーについて、採用・参考・除外・未完了のいずれかを残す。初回値・最終観測値・時刻は不変の履歴を参照し、値幅差などを再計算できるようにする。

`last_presence_status` はPRESENT／ABSENT／UNKNOWN。直近のGAP・AMBIGUOUS後に復帰していなければUNKNOWNとし、正常な分析で見つからなかったABSENTと区別する。最終観測が完了でも、期間末に表示されているとは限らない。

## 6. 集計規則の固定

採用規則の初版は `FIRST_CONTINUOUS_COMPLETION_V1` とする。

1. 観測順で最初の完了イベントがCOMPLETEDのキーだけを主集計候補にする。先にBASELINE_COMPLETE／COMPLETE_AFTER_GAPがあるキーは、後からCOMPLETEDになっても参考扱いを維持する。
2. 初回完了時の終点と完了確認時刻が、指定期間の開始以上・終了未満であることを確認する。
3. 打切りまでに保存された波番号変更候補の変更元・変更先に含まれるキーを主集計から除外する。これは事後的な選別であり、リアルタイムの判断成績ではない。
4. 1キー1件。初回完了時の値幅を採用し、再完了や改訂で件数を増やさない。
5. 初回と最終観測の値幅・所要時間を分け、完了後の再開数・最終状態も保存する。最終観測値を最終確定値と呼ばない。
6. 参考集計は最初の完了種類別に分け、終点が指定期間内のものだけを集計する。主集計へ合算しない。

採否コードはADOPTED／BASELINE_COMPLETE／COMPLETE_AFTER_GAP／END_OUTSIDE_PERIOD／COMPLETION_OUTSIDE_PERIOD／WAVE_NUMBER_LINK_CANDIDATE／NEVER_COMPLETE。複数条件に該当する場合は上記順序に従って主理由を決め、その他の該当理由もdetailに保持する。想定外にREVISED_COMPLETEが最初になる不整合データは集計をFAILEDにする。

分位点は `(n-1) × p` の線形補間。0件はNULL、1件はその値。丸めは表示時だけ。集計結果には波番号別、波番号・方向別、初回終点の月別、全体を保存する。

## 7. 整合性・再取込・再開

- 接続時に外部キーを有効化して確認する。初版は単一writer。読取処理がスキーマを変更しない。
- すべての参照に、同じcollection／tracking run／aggregation run内である制約を付ける。補助的な複合UNIQUEと複合外部キーで別実行の観測・波動・イベント混入を拒否する。必要な親IDを子にも持たせ、取込処理でも検証する。
- 元観測の取込は1観測を1トランザクションとし、重複キーはハッシュ一致なら読み飛ばす。不一致なら上書きせず失敗させる。`INSERT OR REPLACE`で旧履歴を消さない。
- 追跡は1観測分の波動行・観測履歴・イベント・関連候補・進捗を同一トランザクションにする。途中失敗時は全体をロールバックする。
- 再開時は同じmanifest・処理版・設定を確認する。メモリ状態を推測せず、最後にコミット済みの観測まで元観測を再生して追跡状態を復元し、その後から書き込む。
- 集計明細・summaryとREADYへの変更は一つのトランザクションにする。途中結果は正式な集計として公開しない。
- 保存済みの既知データを削除・修正して追跡結果を合わせない。不正データは理由を残し、処理版を変えて再生成する。
- `PRAGMA user_version`でスキーマ版を管理し初版は1。新しい未対応版は読取・書込を拒否する。将来の移行は元観測を保持した非破壊migrationを基本とする。
- `PRAGMA application_id=1163351624` とテーブル一覧も照合し、既存の運用DBなど異なるDBは拒否する。検証・復元はSQLiteの `mode=ro`、`query_only`、読取トランザクションを使用する。
- 初版の取込再開は、保存されたインポーター・検証処理のソースハッシュとの一致を必要とする。処理変更後の再取込は別の研究用DBへ行い、旧取込結果を暗黙に再判定しない。
- 親データの削除はRESTRICT。自動削除・保存期間による間引きは初版対象外。

主要インデックスは波動の識別UNIQUEに加え、`wave_leg_observations(leg_id, observation_id)`、`wave_events(tracking_run_id, observation_id, event_sequence_no)`、`wave_events(leg_id, event_sequence_no)`、関連候補の変更元・変更先参照、`wave_aggregation_items(aggregation_run_id, disposition)`に設ける。

## 8. 初回実装の合格条件

| 確認 | 保存済み3か月データの期待値 |
|---|---|
| 元観測 | 1,584回、正常1,584回 |
| 識別キー | 116件 |
| 消失／再出現 | 1,021件／923件 |
| 再出現の種類 | SAME_GEOMETRY 863件、GEOMETRY_CHANGED 60件 |
| 波番号変更候補 | 5関連、関連するキーは4件 |
| 連続観測の完了 | 50イベント、20キー |
| 主集計 | 15件：第1波9・第3波4・第5波2 |
| 全キーの採否 | ADOPTED 15、BASELINE_COMPLETE 33、COMPLETE_AFTER_GAP 7、候補除外1、NEVER_COMPLETE 60 |
| 初回値幅 | 中央値210.2 pips、平均249.726666… pips |
| 再開・変更の比較 | 初回完了後のREOPENEDあり9件、最終観測の形状差1件（値幅+1.1 pips） |

参考扱いの33件・7件は全116キーに対する分類。連続完了20キーから主集計15件へ絞るときの参考除外1件・3件とは母数が違う。

DBから元観測を復元して追跡し、既存JSONのstate・event順・関連候補と一致することを確認する。金額・分位点は丸め前の許容誤差を定めて比較する。追加で同一取込の再実行、取込途中の中断・再開、GAP、曖昧キー、波番号の往復、同一観測の複数イベント、異なる処理版の共存、外部キー整合性を検証する。

## 9. 実装順序と根拠

1. スキーマと元CSVインポーターを実装し、元観測の復元・再取込・中断再開を確認する。
2. 現行trackerを接続し、波動履歴・イベント・関連候補を保存して既存結果と照合する。
3. 採用規則と集計明細をDBへ保存し、15波動の試験集計を再現する。
4. 他時間足・複数通貨へ広げる。取得できた時間足だけを明示的に集計対象にする。

### 実行方法

```powershell
# 取込。既定出力は output/elliot-wave-history-study/elliot-wave-history.sqlite
python -B Scripts/Mstng/Analysis/WaveHistory/import_elliot_wave_history.py import "C:/path/series-index.csv"

# 512観測を追加した時点で終了。再度importを実行すると既存行を照合して続行
python -B Scripts/Mstng/Analysis/WaveHistory/import_elliot_wave_history.py import "C:/path/series-index.csv" --max-new-observations 512

# 元CSVを参照せず、DB内の観測を検証
python -B Scripts/Mstng/Analysis/WaveHistory/import_elliot_wave_history.py verify --database output/elliot-wave-history-study/elliot-wave-history.sqlite --collection-id 1

# READYの元観測を新規フォルダへ復元
python -B Scripts/Mstng/Analysis/WaveHistory/import_elliot_wave_history.py restore --database output/elliot-wave-history-study/elliot-wave-history.sqlite --collection-id 1 --output output/elliot-wave-history-study/restored
```

`--database` で別の出力DBを指定できる。collection IDは取込結果に表示される。終了コードは正常取込READY／検証成功／復元成功が0、例外が1、取込がIMPORTING／PARTIALの段階では2。verifyの成功は記録の整合性を表すため、`collection_status` も確認する。

取込は4種CSVの元文字列・全列・行順をpayloadに保持する。解析不能なCSVの原文バイトはbase64で残す。欠落した表はNULL、解析成功で0行の表は空配列とする。正常な空表でも、既存の分析検証が不正と判定すればERRORになる。

復元は全項目と順序の一致を保証する形式で、BOM・改行・引用符などのバイト表現は再生成する。元CSVのバイトSHA-256と復元CSVのSHA-256の一致は要件にしない。復元先は既存ディレクトリを拒否し、indexを最後に作る。復元途中で中断した場合は別の新規フォルダを指定してやり直す。

変更された元ファイルは別のsource hashとなり、別collectionに保存する。以前のcollectionの行を置換しない。source hashが同じ既存行についてはpayload・状態・検証結果の完全一致を確認し、不一致時はFAILEDとして停止する。

### 2026-12-05の取込・復元確認

- 既定出力先にcollection ID 1として保存。512観測で区切り、再開時に既存512件を照合して残り1,072件を追加した。
- 1,584観測すべて正常。再取込は追加0件・既存1,584件の一致を確認した。
- DBから新規 `restored/` フォルダへ復元し、元CSV・DB・復元CSVの全項目と行順が一致した。対象はrun 1,584行、frames 7,920行、points 625,480行、legs 54,963行。index／collectionの内容も一致した。
- 復元CSVで現行trackerを再実行し、以前の3か月JSONと保存場所以外の全項目（波動状態・イベント順・関連候補を含む）が一致した。追跡・集計の7テーブルは今回まだ空である。
- SQLite integrity_checkはok、外部キー違反0件。DB容量は252,203,008 bytes（約240.5 MiB）。JSONの項目名も毎観測保存する初版の容量で、圧縮・差分保存は未実装。
- インポーターの自動テスト16件、既存の追跡・観測検証36件に成功。欠落、不正CSV、異なる分析設定、取込中の元ファイル変更、DB破損検出、途中失敗後の再開、別collection／runへの不正参照も確認した。
- 詳細な実行証跡は `output/elliot-wave-history-study/verification.json`。DBと復元CSVを含めoutputはGit管理対象外。

### 波動追跡結果の保存

```powershell
# 元観測DBだけを入力として、追跡履歴・イベント・関連候補を保存
python -B Scripts/Mstng/Analysis/WaveHistory/persist_elliot_wave_history.py persist --database output/elliot-wave-history-study/elliot-wave-history.sqlite --collection-id 1 --output output/elliot-wave-history-study/tracking-result.json

# 任意の件数で区切る。次のpersistで既存履歴を照合して再開
python -B Scripts/Mstng/Analysis/WaveHistory/persist_elliot_wave_history.py persist --database output/elliot-wave-history-study/elliot-wave-history.sqlite --collection-id 1 --max-new-observations 512

# 保存した全列・完了根拠・関連候補を元観測から再計算して読取専用で照合
python -B Scripts/Mstng/Analysis/WaveHistory/persist_elliot_wave_history.py verify --database output/elliot-wave-history-study/elliot-wave-history.sqlite --run-id 1 --output output/elliot-wave-history-study/tracking-verification.json
```

- 取込が完了したREADY／PARTIALのcollectionだけを対象にする。元CSVは参照しない。IMPORTING／FAILEDのcollectionは拒否する。
- 既存の `Tracker` を使用する。値が変わらない観測も履歴に保存し、版番号を一意キーにしない。曖昧なキーは元legs行順の候補番号で全候補を保存し、候補の版番号をNULLにする。
- `completion_evidence_json` は形式版、完了規則版、経路 `same_wave`／`corrective_wave`、元points配列の0始まり行番号 `start_row`／`end_row`／`successor_row`／`corrective_origin_row` を保持する。行参照先は同じ `observation_id` のpayloadである。第5波の補正波起点以外では `corrective_origin_row` はNULL。未完了なら根拠JSON全体がNULL。
- 完了根拠の有無と既存trackerの完了フラグを毎回照合し、不一致なら保存を停止する。
- `wave_events.detail_json` に現行trackerのイベント内容をそのまま保存する。正規化列とbefore／after参照も保存し、イベント順を保持する。曖昧な観測ではafter参照をNULLとし、任意の候補を採用しない。
- 波番号変更候補はLOSTイベント、変更前の最終成功観測、変更先の候補観測を参照する。同じ値を持つ複数候補も別行のまま関連付ける。
- 観測欠落があるが現在の分析が正常な場合は、先にGAPで連続性を切り、現在の波動は保存する。分析失敗・表の欠落ではGAPだけを記録し、価格行やLOSTを作らない。読込エラーの理由は絶対ファイルパスではなく、元payloadのエラーコード・詳細を使用する。
- `tracker_version=WAVE_HISTORY_DB_V1`。保存処理・tracker・元観測読取・検証処理の各ソースハッシュをまとめて `tracker_source_hash` に保存する。設定ハッシュには元source hash、H1、payload版、関連候補規則版を含める。処理版やハッシュが変わる場合は別tracking runを生成する。
- 1観測分を `BEGIN IMMEDIATE` で保存し、進捗も同時にコミットする。失敗時は当該観測をロールバックしてrunをFAILEDにする。処理中断時はコミット済み観測までが残る。
- 再開・再実行は最初から状態を再生する。コミット済み範囲の全保存列・行数を照合してから未保存分を追加する。欠けた行を修復したり、既存行を上書きしたりしない。
- 読取検証は記録された処理ハッシュ・完了規則・設定との一致が必要。`verification_status=OK` は照合成功、`status` はDBに保存されたrun状態、`calculated_status` は再計算上の状態を表す。中断直後などは後二者が異なる場合がある。
- CLIはREADYで終了コード0、BUILDING／PARTIAL／FAILED状態では2、例外は1。`--output` は新規ファイルのみ許可する。

### 2026-12-05の追跡保存確認

- collection ID 1からtracking run ID 1へ1,584観測を保存し、READYになった。波動116行、観測履歴54,963行、イベント3,195行、波番号変更候補5行。
- 512観測で区切り、再開時に保存済み全列を照合して残り1,072観測を追加。完了後の再実行では1,584観測を照合し、追加0件だった。
- 読取専用検証で全保存列・完了根拠・参照先を再計算した。以前の3か月JSONと波動状態・イベント順・消失理由・再出現分類・関連候補が一致した。
- 完了50イベントの根拠を以前の独立した実例監査とも照合。起点・終点・後続点が一致し、同一Wave内の後続点43件、補正Wave経由7件だった。関連候補5件もDB参照先から復元して一致を確認した。
- 元観測は1,584行を維持。集計用2テーブルは空。integrity_checkはok、外部キー違反0件。DB容量は268,271,616 bytes。
- 追跡保存の追加テスト11件、既存関連テスト52件に成功。原子的なロールバック、改訂版の共存、欠けた保存行・改変行の拒否、曖昧な候補の重複保持を含む。
- 証跡は `output/elliot-wave-history-study/tracking-audit.json`、全明細は `tracking-verification.json`。前段の `verification.json` は元観測取込完了時点の証跡である。

### 採用規則・集計結果の保存

```powershell
# 追跡Run全期間・全観測を使って集計し、採否・参照先・集計値を保存
python -B Scripts/Mstng/Analysis/WaveHistory/aggregate_elliot_wave_history.py aggregate --database output/elliot-wave-history-study/elliot-wave-history.sqlite --tracking-run-id 1 --output output/elliot-wave-history-study/aggregation-result.json

# 期間指定。開始を含み、終了を含まない。入力はサーバー時刻
python -B Scripts/Mstng/Analysis/WaveHistory/aggregate_elliot_wave_history.py aggregate --database output/elliot-wave-history-study/elliot-wave-history.sqlite --tracking-run-id 1 --start 2026-07-01 --end 2026-10-01

# 観測の打切りを指定。以後の完了・関連候補・新しいキーは使わない
python -B Scripts/Mstng/Analysis/WaveHistory/aggregate_elliot_wave_history.py aggregate --database output/elliot-wave-history-study/elliot-wave-history.sqlite --tracking-run-id 1 --cutoff-sequence 512

# 保存した採否・全明細列・集計値を読取専用で再計算して照合
python -B Scripts/Mstng/Analysis/WaveHistory/aggregate_elliot_wave_history.py verify --database output/elliot-wave-history-study/elliot-wave-history.sqlite --aggregation-id 1 --output output/elliot-wave-history-study/aggregation-verification.json
```

- 元観測・追跡結果を再検証し、どちらもREADYの場合だけ集計する。PARTIALを主集計に混ぜない。入力はDBであり、以前の試験集計JSONやCSVを計算入力にしない。
- 採用規則版は `FIRST_CONTINUOUS_COMPLETION_V1`。分析データ・追跡処理のハッシュ、期間、観測とイベントの打切り、規則の適用順序、pips・所要時間・分位点の計算基準を `parameters_json` に保存する。集計処理と依存する追跡実装のハッシュを `aggregator_source_hash` に保存する。
- 期間の既定値は元collection全体、観測打切りの既定値は追跡済み最終観測。期間はcollection範囲内に限定する。打切りを期間末より前に指定した場合も、その打切りまでに見えたデータだけを使い、指定期間の未観測部分を補わない。
- `--start`／`--end` は `YYYY-MM-DD` または時刻付きのISO形式。タイムゾーン指定は拒否し、サーバーの時計値として扱う。表示時にもJST変換しない。
- 打切りまでに登場した全波動キーを `wave_aggregation_items` に保存する。主理由だけでなく該当する他の除外理由、関連候補ID、連続完了イベント数も `exclusion_detail_json` に保持する。
- 初回完了イベント、初回完了時の観測、最終成功観測への参照を保存する。初回の種類がBASELINE_COMPLETE／COMPLETE_AFTER_GAPなら、後からCOMPLETEDが発生しても主集計に昇格させない。再完了は件数を増やさない。
- 初回値幅・最終観測値幅は元payloadの価格文字列をDecimalで扱い、価格差÷pip_sizeで計算する。保存pipsとの一致も確認する。所要時間は週末を含む経過時間、確認遅延は終点から完了を観測するまでの時間。最終観測を最終確定とは扱わない。
- 最終観測の完了フラグと、打切り時点のPRESENT／ABSENT／UNKNOWNを別々に保存する。失踪後でも最後に観測した値を保持する。
- 全体・波番号別・波番号と方向別・初回終点の月別、および参考分類別の集計を `summary_json` に保存する。件数0の統計値はNULL。参考集計は初回終点が対象期間内のものを別枠で集計する。
- 新規runはBUILDINGで登録し、全明細とsummary・READYへの変更を一つのトランザクションで確定する。途中失敗では明細を全件ロールバックし、runをFAILED、summaryを失敗情報にする。再試行時は明細が0件であることを確認して再生成する。
- 同じ条件・打切り・処理ハッシュのREADY runは、全明細とsummaryの一致を確認して再利用する。保存済み行の不足・改変・不一致は上書きせず拒否する。異なる期間や打切りは別runになる。
- 読取検証は記録された集計実装ハッシュとの一致が必要。CLIは成功0、エラー1。`--output` は新規ファイルのみ許可する。

### 2026-12-05の集計保存確認

- tracking run ID 1からaggregation run ID 1を作成。期間は2026-07-01以上2026-10-01未満、打切りは第1,584観測。
- 116キーの明細を保存。ADOPTED 15、BASELINE_COMPLETE 33、COMPLETE_AFTER_GAP 7、WAVE_NUMBER_LINK_CANDIDATE 1、NEVER_COMPLETE 60。
- 採用15件は第1波9件・第3波4件・第5波2件。中央値210.2 pips、平均249.726666… pips、所要時間中央値38時間、確認遅延中央値19時間。
- 以前の試験集計と、全116キーの採否、採用・参考波動の値と状態、全体・波番号・方向・月別の集計値が一致した。初回・最終観測の比較と参考集計も一致した。
- 同じ条件での再実行は既存runを再利用。集計runは1件、明細は116件のまま。採用15件の完了イベント・初回観測・最終観測へのDB参照を別途照合した。
- 元観測1,584行、波動116行、観測履歴54,963行、イベント3,195行、関連候補5行を維持。integrity_checkはok、外部キー違反0件。
- 追加テスト12件と既存関連63件、計75件に成功。再完了、期間境界、打切り後の情報を使わないこと、保存の原子性、既存行を上書きしないことを含む。
- 詳細な証跡は `output/elliot-wave-history-study/aggregation-audit.json`、全明細は `aggregation-verification.json`。以前の `tracking-audit.json` の「集計テーブルは空」は追跡保存完了時点の記録である。

参照：

- [収集EA](../../Experts/Analysis/ElliotAsOfProbe.mq5)
- [保存データ検証](../../Scripts/Mstng/Analysis/WaveHistory/verify_elliot_asof_probe.py)
- [波動追跡処理](../../Scripts/Mstng/Analysis/WaveHistory/track_elliot_wave_history.py)
- [従来のM5観測DBからのH1集計](../Analysis/H1/H1MotivePipsReport.md)（今回と標本定義が異なる）
- 作業環境内の試験結果：`output/elliot-wave-history-USDJPY-20260701-0930-combined-revalidation.json`、`output/elliot-wave-history-USDJPY-20260701-0930-trial-statistics.json`。outputはGit管理対象外のため別環境では再生成する。

## 2026-12-05：USDJPY・H1を12か月へ拡大

観測期間を **2025-10-01以上2026-10-01未満**（サーバー時刻）へ拡大した。前回の2026年7〜9月と終了日をそろえ、同じ解析結果を再現できるかも確認した。

- EAは既存の `ElliotAsOfProbe` v1.10、解析は `ELLIOT_MN1_V7`、Wave上限5、取得上限200,000本。H1の新足後、最初のティックで観測する。
- テスターはUSDJPY・H1・1分足OHLC、2011-01-01から実行してMN1履歴を準備。注文は行わない。解析・取込・追跡・集計コードの変更はない。
- 通常の12か月設定は [series12months.ini](../../Scripts/Mstng/Analysis/BacktestPresets/LongTerm/12Months/ElliotAsOfProbe.USDJPY.series12months.ini)。許容遅延は従来どおり60秒。
- 診断用の [series12months.delay300.ini](../../Scripts/Mstng/Analysis/BacktestPresets/LongTerm/12Months/ElliotAsOfProbe.USDJPY.series12months.delay300.ini) は収集EAの許容だけを300秒にした追加検証。現行Python検証の60秒制限を変更するものではなく、正式集計用の設定ではない。

### 収集・時刻検証の結果

| 条件 | 収集観測数 | EA成功 | DB検証成功 | DB状態 |
| --- | ---: | ---: | ---: | --- |
| 許容60秒・collection ID 1 | 6,216 | 6,215 | 6,215 | PARTIAL |
| 診断用300秒・collection ID 2 | 6,216 | 6,216 | 6,215 | PARTIAL |

両方の実行は期間末まで完走した。失敗箇所は **2026-02-23 00:00のH1足**の1件で、最初の評価が **00:03:30（210秒後）**になった。60秒条件では `TARGET_MISSED`、300秒条件ではEAの分析に成功するが、DB側の `evaluation delay exceeds comparison limit (60s)` で除外される。時刻を00:00へ戻したり、失敗行を消したりしていない。

300秒条件の遅延分布は0秒6,191件、30秒24件、210秒1件。210秒の観測もMN1〜H1のOHLC照合はMATCHだったが、これは60秒条件の適合を意味しない。現行仕様のままREADYへ昇格させない。

- 60秒条件と300秒条件の成功共通部分 **6,215観測が一致**。既存の比較処理でrun・frames・points・legsを照合した（warmup情報と一部の履歴件数メタデータは比較対象外）。
- 前回3か月の **1,584観測もすべて一致**。期間を拡大しても重複期間の波動・価格・判定は変わらなかった。
- 実行時間は60秒条件79.564秒、300秒条件77.341秒。どちらも23,175,583ティック、97,801本、テスター報告メモリ882 MB。
- 両collectionの取込を読取専用で検証し、integrity_checkはok、外部キー違反0件。PARTIALはDB破損ではなく、時刻条件に適合しない観測が1件ある状態。
- 60秒条件のcollection ID 1をtracking run ID 1へ保存。波動キー337件、観測履歴190,770件、イベント11,131件、波番号変更候補58件。遅延した1観測はGAPとして記録した。
- 全6,216観測を読取専用で再計算し、追跡結果の全保存列・完了根拠・関連参照が一致した（`verification_status=OK`）。保存状態・再計算状態はいずれもPARTIAL。COMPLETEDは228イベントだが再完了を含むため、採用波動228件という意味ではない。

### 月別観測数

これは波動数・採用件数ではなく、H1観測の件数である。

| 月 | 観測数 | 検証成功数 |
| --- | ---: | ---: |
| 2025-10 | 552 | 552 |
| 2025-11 | 480 | 480 |
| 2025-12 | 528 | 528 |
| 2026-01 | 504 | 504 |
| 2026-02 | 480 | 479 |
| 2026-03 | 528 | 528 |
| 2026-04 | 528 | 528 |
| 2026-05 | 504 | 504 |
| 2026-06 | 528 | 528 |
| 2026-07 | 552 | 552 |
| 2026-08 | 504 | 504 |
| 2026-09 | 528 | 528 |
| 合計 | 6,216 | 6,215 |

### 保存先と正式集計の扱い

前回3か月DBは維持し、今回の2実行は `output/elliot-wave-history-USDJPY-20251001-20260930/elliot-wave-history.sqlite` に別collectionとして保存した。証跡も同じディレクトリにある。

- `experiment.json`、`tester-settings-and-result.log`：期間・実行条件・解析バイナリのハッシュ。
- `import-result.json`、`import-verification-delay60.json`：60秒条件の取込・照合。
- `import-result-delay300.json`、`import-verification-delay300.json`：300秒条件の取込・照合。
- `collection-comparison.json`：共通6,215観測、遅延1件、月別件数の照合。
- `overlap-old3months-vs-delay60.json`：前回1,584観測との照合。
- `tracking-result.json`、`tracking-verification.json`：60秒条件の波動追跡保存と全観測の再計算照合。
- `expansion-audit.json`：DB件数・整合性・照合結果の要約。集計run・集計明細は0件。

**12か月分の正式な値幅集計は保留。** 現行の集計処理はREADYのcollection・tracking runのみを受け付ける。PARTIALを混ぜる変更や、遅延行の時刻修正・除去はしていない。前回の採用15波動・中央値210.2 pipsは3か月結果のままであり、12か月結果として引用しない。

次の論点は、H1開始から60秒以内という条件を維持するか、最初のティックが遅れた足を最大300秒まで別条件で許容するか。後者を正式採用する場合は許容秒数を保存メタデータに加え、EAとPython検証を同じ条件で検証できるようにする。既存DBのソースハッシュ検証を壊さないよう、変更後の保存・検証仕様を区別する必要がある。

## 2026-12-05：EURUSD・GBPJPYで追加検証

非JPYペアのEURUSDとJPYクロスのGBPJPYを追加した。観測期間はUSDJPYと同じ **2025-10-01以上2026-10-01未満**、H1、1分足OHLC、許容遅延60秒。解析コード・Wave上限5・取得上限200,000本・2011年からの履歴準備も同じ。既存EAのまま実行し、売買注文は行わない。

再実行用設定：

- [EURUSD・12か月](../../Scripts/Mstng/Analysis/BacktestPresets/LongTerm/12Months/ElliotAsOfProbe.EURUSD.series12months.ini)
- [GBPJPY・12か月](../../Scripts/Mstng/Analysis/BacktestPresets/LongTerm/12Months/ElliotAsOfProbe.GBPJPY.series12months.ini)

### 観測の比較

| 通貨ペア | 観測数 | 検証成功 | 遅延による対象外 | 成功率 |
| --- | ---: | ---: | ---: | ---: |
| USDJPY（前段の60秒条件） | 6,216 | 6,215 | 1 | 99.98% |
| EURUSD | 6,216 | 6,214 | 2 | 99.97% |
| GBPJPY | 6,216 | 6,211 | 5 | 99.92% |

各ペアとも期間末まで完走。成功率は観測の時刻・分析検証の成功率であり、エントリーの勝率ではない。月別の観測総数は3ペアで同じだった。分析の内部エラーではなく、許容60秒を超えた `TARGET_MISSED` を記録している。

| 通貨ペア | 対象H1足（サーバー時刻） | 実際の評価時刻 | 遅延 |
| --- | --- | --- | ---: |
| EURUSD | 2026-01-05 00:00 | 00:01:30 | 90秒 |
| EURUSD | 2026-02-23 00:00 | 00:03:30 | 210秒 |
| GBPJPY | 2025-11-10 00:00 | 00:01:30 | 90秒 |
| GBPJPY | 2025-11-17 00:00 | 00:01:30 | 90秒 |
| GBPJPY | 2025-12-22 00:00 | 00:14:00 | 840秒 |
| GBPJPY | 2025-12-29 00:00 | 00:06:00 | 360秒 |
| GBPJPY | 2026-02-23 00:00 | 00:02:00 | 120秒 |

追加2ペアの対象外7観測はすべて月曜00:00の足。上表は1分足OHLCテスター内の最初の評価時刻であり、実ティックによる約定・通信遅延の検証ではない。GBPJPYには300秒を超える観測も2件あったため、**USDJPYで検討した「最大300秒へ緩和」だけでは解消しない**。

### pipsと価格の照合

- EURUSDは1 pip = 0.0001、GBPJPYは1 pip = 0.01で照合した。JPY換算値を比較したものではない。
- 全成功観測のlegs行について、価格差の絶対値÷pip sizeと保存pipsが一致。EURUSDは220,246行、GBPJPYは173,132行を照合した。同じ波動の繰り返し観測を含む行数であり、固有波動数ではない。
- 全成功観測に既存のrun・frames・points・legs検証を適用し、解析ハッシュがUSDJPYと一致することも確認した。
- 初回観測で参照できたMN1〜H1の履歴先頭はいずれも2010年1月。今回の失敗理由は履歴不足ではなかった。

### 保存先と次の論点

結果は `output/elliot-wave-history-additional-pairs-20251001-20260930/` の `EURUSD/`、`GBPJPY/` に分けて保存した。各DBのcollection ID 1、tracking run ID 1が対象。両方とも全6,216観測の再計算照合に成功（`verification_status=OK`）し、integrity_checkはok、外部キー違反0件。保存・再計算状態はいずれもPARTIALだった。

| 通貨ペア | 波動キー | 観測履歴行 | イベント | 波番号変更候補 | GAP |
| --- | ---: | ---: | ---: | ---: | ---: |
| EURUSD | 355 | 220,246 | 12,095 | 110 | 2 |
| GBPJPY | 348 | 173,132 | 14,293 | 78 | 5 |

上表の波動キーは採用前の識別数である。この時点では両DBとも集計run・集計明細は0件（後述のV2で集計を追加）。USDJPYを含む3ペアで観測時刻6,216件と銘柄以外の解析構成が一致し、失敗した時刻の和集合は6件、3ペア共通で成功した時刻は6,210件だった。

各ペアの `elliot-wave-history.sqlite` と以下の証跡を対応させる。

- `collection-audit.json`：月別件数、全失敗日時、遅延分布、pips価格照合。
- `tester-settings-and-result.log`：テスターの実行条件と終了結果。
- `import-result.json`、`tracking-result.json`、`tracking-verification.json`：DB取込・波動追跡・元観測からの再計算照合。
- `database-audit.json`：DB件数、失敗観測、整合性と外部キーの確認。
- 親ディレクトリの `comparison.json`：USDJPYを含む3ペアの件数・解析構成・共通観測時刻の比較。`experiment.json` に実行条件と最終状態を記録。

失敗観測は削除・補間・時刻変更せず、追跡ではGAPとして扱う。この段階ではV1のREADY必須条件を維持し、PARTIALの期間から正式な値幅集計を作らなかった。観測数・完了イベント数をそのまま採用波動数に読み替えない。

この段階の次の課題は**週明けの遅延と欠測の扱いを決めること**だった。60秒以内の観測を基準として維持し、欠測をまたぐ波動を除外して連続性を確認できた波動だけを集計する案、または遅れた最初のティックを別条件で保存・検証する案がある。単に許容値を引き上げてREADYにする方針は採らず、採用規則・保存メタデータ・検証条件を一緒に定義する。


## 週明けの遅延・欠測を除外する集計V2（2026-12-05）

`Scripts/Mstng/Analysis/WaveHistory/aggregate_elliot_wave_history_v2.py` に
`FIRST_GAP_FREE_COMPLETION_V2` を追加した。元の観測・追跡処理とV1集計ファイルは変更せず、
既存のソースハッシュとV1集計の再検証を維持する。DBスキーマはversion 1を継続する。

### 採用条件

- 観測の許容遅延は従来の60秒。失敗した観測を補間したり、評価時刻を変更したりしない。
- コレクションの元記録が`FINISHED`であり、全観測を取り込み、追跡が最後まで完了していること。
- 集計・検証の実行時に元観測から追跡を再計算し、保存済み履歴・イベント・関連情報との一致を確認する。
- `READY`に加え、明示的なGAPがある検証済み`PARTIAL`を扱う。中断、処理途中、成功観測0件、
  解析条件の混在、識別が曖昧な`AMBIGUOUS`を含む追跡は対象外。
- V1の初回完了条件を維持する。初回の完了イベントが`COMPLETED`であることが必要。
  `BASELINE_COMPLETE`や`COMPLETE_AFTER_GAP`が先にあった波動は、後の完了で採用へ昇格させない。
- 初回完了時点の**起点時刻から初回完了を観測した時刻まで（両端を含む）**にGAPがあれば除外。
  欠測後に未完了で再出現し、後で`COMPLETED`となった場合も除外する。
- GAPより前に初回完了した波動は、その時点の値幅を採用できる。GAP後の起点を持つ波動も、
  初回完了まで欠測がなければ採用できる。期間内の終点・完了、波番号変更候補除外などの既存条件も適用する。
- 集計対象期間の開始前でも、起点から初回完了までに含まれるGAPは確認する。
  観測cutoffより後のGAP・完了・波番号変更候補は使用しない。

### GAPの範囲

- 遅延や分析失敗は、失敗観測の対象H1時刻をGAP点とする。
- `MISSING_H1_OBSERVATION`は、直前の保存観測時刻を含まず、復帰時の`closed_bar_time`を含む範囲とする。
  検出された復帰時刻そのものを欠測に含めない。欠測の細かな内訳が不明な範囲は保守的に除外する。
- `START_NOT_OBSERVED`は、収集開始時刻を含み、最初の保存観測時刻を含まない範囲とする。
- 土日を1時間刻みで補って欠測扱いにはしない。直前の実在足と保存観測が連続していればGAPを生成しない。

### 保存する理由と件数

スキーマ互換のため、追加の欠測除外もDBの`disposition=COMPLETE_AFTER_GAP`に格納する。
これは波動の消失・再出現を理由とする既存の同分類も含むため、**この分類の件数を週明けの欠測件数とは解釈しない**。
初回のイベント種別は`first_completion_kind`にそのまま残す。

`exclusion_detail_json`とJSONレポートに以下を保存する。

- `matching_reasons`：`GAP_BEFORE_FIRST_COMPLETION`を他の該当理由と併記。
- `gap_evidence`：GAPイベントID、理由、検出時刻、対象範囲、境界を含むかどうか。
- `quality.gap_event_count`：cutoffまでのGAPイベント数。
- `quality.completed_keys_intersecting_gap`：初回完了までの範囲にGAPを含む完了波動キー数。他の除外理由との重複を含む。
- `quality.additional_gap_exclusions`：V1の波動単位の条件だけなら採用候補だったが、V2の範囲確認で追加除外した波動数。

集計runの`READY`は集計明細の保存完了を表す。元のcollection・tracking runは`PARTIAL`のままで、
集計パラメータと`quality`にも元の状態を記録する。同じ条件で再実行した場合は既存明細を照合して再利用する。
集計runの識別にはルール版・実装ハッシュ・パラメータ・cutoffが含まれる。

### 12か月・3ペアの再集計

対象はサーバー時刻2025-10-01以上、2026-10-01未満、H1、M1 OHLC。
各DBのcollection ID 1 / tracking run ID 1から、aggregation run ID 1を作成した。
USDJPYの遅延300秒診断用collection ID 2は使用していない。

| 通貨ペア | GAP観測 | GAP範囲に重なる完了キー | 追加除外 | 採用波動 | 第1波 | 第3波 | 第5波 | 初回値幅中央値（native pips） |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| USDJPY | 1 | 1 | 1 | 60 | 39 | 15 | 6 | 152.85 |
| EURUSD | 2 | 2 | 1 | 61 | 32 | 15 | 14 | 80.50 |
| GBPJPY | 5 | 10 | 4 | 52 | 29 | 13 | 10 | 212.30 |

追加除外は計6波動。欠測範囲との重複確認をしないままPARTIALを許可すると、
これらも採用候補に入っていた。JPY換算ではなく、USDJPY・GBPJPYは0.01、EURUSDは0.0001を1 pipとする。
初回完了は観測上の完了であり、後日の再描画で不変な波動を意味しない。

各DBと同じディレクトリに以下を保存した。

- `aggregation-v2-result.json`：採用・参考波動、除外明細、時間・pips分布、品質情報。
- `aggregation-v2-verification.json`：元観測からの追跡再計算と集計の照合結果。3ペアとも`verification_status=OK`。
- `aggregation-v2-audit.json`：独立したSQLによる採用波動とGAP点の重なり0件、追加除外の証拠件数、外部キー違反0件、元のPARTIAL状態の確認。

既存のUSDJPY・3か月・15波動のV1集計も読み取り専用で再検証し、従来結果との一致を確認した。
Pythonの関連テストは既存75件＋V2の18件、合計93件成功。今回の変更は集計用Pythonと文書のみで、MQL5の変更はない。

### 実行方法

```powershell
python Scripts/Mstng/Analysis/WaveHistory/aggregate_elliot_wave_history_v2.py aggregate `
  --database <検証DBのパス> --tracking-run-id 1 --output <新規結果JSONのパス>
python Scripts/Mstng/Analysis/WaveHistory/aggregate_elliot_wave_history_v2.py verify `
  --database <検証DBのパス> --aggregation-id 1 --output <新規検証JSONのパス>
```

`--start` / `--end`はタイムゾーンを付けないサーバー時刻で指定でき、終端は含まない。
`--cutoff-sequence`で観測時点を制限できる。出力JSONは既存ファイルを上書きしない。
V1集計の検証には従来の`aggregate_elliot_wave_history.py verify`を使う。


## 追加除外6波動の保存データ照合（2026-12-05）

追加除外した6波動を、集計明細・波動イベントだけでなく、DB内の元観測のpoints・legsと照合した。
**6件すべてがV2の除外条件に一致した。集計の修正は不要。**
今回の確認は保存済み分析点による照合であり、MT5画面での目視確認や新たなバックテストではない。

時刻はすべてMT5サーバー時刻。完了時刻は値幅の終点ではなく、完了条件を初めて満たした観測時刻を示す。

| 通貨ペア・波動 | 起点 | 値幅の終点 | 欠測対象時刻 | 遅延 | 初回完了の観測時刻 | 初回値幅（native pips） |
| --- | --- | --- | --- | ---: | --- | ---: |
| USDJPY 第1波▼ | 2026-02-20 11:00 | 2026-02-23 03:00 | 2026-02-23 00:00 | 210秒 | 2026-02-23 18:00 | 164.8 |
| EURUSD 第1波▲ | 2026-02-19 16:00 | 2026-02-23 01:00 | 2026-02-23 00:00 | 210秒 | 2026-02-24 12:00 | 92.8 |
| GBPJPY 第1波▲ | 2025-11-14 15:00 | 2025-11-17 19:00 | 2025-11-17 00:00 | 90秒 | 2025-11-18 13:00 | 218.2 |
| GBPJPY 第5波▲ | 2025-12-18 14:00 | 2025-12-22 14:00 | 2025-12-22 00:00 | 840秒 | 2025-12-23 04:00 | 378.5 |
| GBPJPY 第1波▲ | 2025-12-24 17:00 | 2025-12-26 16:00 | 2025-12-29 00:00 | 360秒 | 2026-01-02 02:00 | 145.2 |
| GBPJPY 第1波▲ | 2026-01-26 13:00 | 2026-02-02 01:00 | 2026-02-23 00:00 | 120秒 | 2026-03-09 00:00 | 306.6 |

### 照合内容

- 6波動の初回完了までの保存履歴を計823行照合（USDJPY 23行、EURUSD 36行、GBPJPY 36・60・22・646行）。
  元観測のpayloadハッシュ、保存された価格・時刻・値幅、完了フラグ、完了の根拠となるpoints参照が一致した。
- 6件とも、保存観測上でそれ以前の完了はなく、直前の実在する観測では同じ波動が未完了だった。
  初回イベントは`COMPLETED`で、従来の波動単位の条件では採用候補になる。
- 各GAPは`TARGET_MISSED`、評価遅延は60秒超。失敗観測には波動履歴を生成しておらず、
  保存されたGAP時刻が起点〜初回完了の範囲内にある。除外明細のイベントIDも一致した。
- 起点と終点は、初回完了時点の元観測から照合した。価格差÷pip sizeで値幅を再計算し、
  元データの浮動小数点表現による微小差は既存検証と同じ1e-6 pips未満で確認した。
- 第1波の5件は同じWaveの第2波方向の実在点、第5波の1件は終点と同時刻・同価格を起点とする
  逆方向の修正Waveの実在点が完了根拠。いずれも仮想点・補正点ではなく、観測時刻より前の点だった。

### 欠測前後の状態と注意点

| 通貨ペア・起点 | 欠測直前の保存観測 | 欠測直後の保存観測 |
| --- | --- | --- |
| USDJPY・2026-02-20 11:00 | 未完了 | 未完了 |
| EURUSD・2026-02-19 16:00 | 出力に存在せず | 未完了 |
| GBPJPY・2025-11-14 15:00 | 未完了 | 出力に存在せず |
| GBPJPY・2025-12-18 14:00 | 未完了 | 未完了 |
| GBPJPY・2025-12-24 17:00 | 出力に存在せず | 出力に存在せず |
| GBPJPY・2026-01-26 13:00 | 未完了 | 未完了 |

「出力に存在せず」はその観測の分析結果に同一キーがないという意味であり、価格履歴不足を意味しない。
欠測直後に再出現するケースだけでなく、後日再出現した波動も含まれる。

GBPJPYには、値幅の終点は欠測前でも、初回完了の確認は欠測後という2件があった。
2025-12-24起点の波動は終点が12月26日、完了観測は翌年1月2日。
2026-01-26起点の波動は終点が2月2日、完了観測は3月9日だった。
**起点〜終点だけで欠測判定すると、この2件を見落とす。**

後者の直前観測（3月6日23:00）では、第1波は内部3区間・終点1月29日10:00／212.161だった。
3月9日00:00の分析では内部5区間・終点2月2日01:00／212.671へ組み替わり、
その先の第2波方向の点を含むため初めて完了になった。
この遅い完了は保存イベントの時刻の取り違えではなく、保存された波動構成の変化と一致する。
実際の相場が3月9日にその高値を付けたという意味ではない。

### 欠測前に完了した波動の維持

採用されたUSDJPY 60件、EURUSD 61件、GBPJPY 52件、計173件を確認した。
起点〜初回完了にGAPを含む採用波動は0件。全件で初回の起終点価格と再計算pipsが集計結果に一致した。
欠測前に完了した以下の例も、初回の値幅のまま採用されている。

| 通貨ペア | 対象GAP | 維持された波動 | 初回完了 | 維持されたpips |
| --- | --- | --- | --- | ---: |
| USDJPY | 2026-02-23 00:00 | 第3波▲・起点2026-01-29 17:00 | 2026-02-03 12:00 | 310.7 |
| EURUSD | 2026-02-23 00:00 | 第5波▼・起点2026-02-04 10:00 | 2026-02-06 09:00 | 72.4 |
| GBPJPY | 2026-02-23 00:00 | 第1波▲・起点2026-02-17 15:00 | 2026-02-20 10:00 | 231.4 |

証跡は `output/elliot-wave-history-additional-pairs-20251001-20260930/gap-exclusion-six-waves-review.json`。
波動キー・DB内のID・起終点と完了根拠のpoints・GAP前後の状態・初回完了までのイベントを保存した。
元DBは読み取り専用で開き、観測・追跡・集計の保存内容は変更していない。


## 第1波・第3波・第5波別の分析（2026-12-05）

対象は2025-10-01以上2026-10-01未満のH1、V2で採用した173波動。
第1波100件、第3波43件、第5波30件を、通貨ペアごとに分けて比較した。
初回完了時点の値幅を使い、同じキーの再完了を別標本として数えない。
保存済み集計・再検証結果・DB集計を照合し、採用明細から平均・中央値・四分位点を再計算して一致を確認した。

pipsは各ペア本来の単位（USDJPY・GBPJPYは0.01、EURUSDは0.0001）。JPY換算・損益換算ではない。
所要時間は起点〜終点、確認遅延は終点〜初回完了を観測した時刻で、いずれも休場時間を含む暦時間。
両者の中央値を足して、起点〜完了の中央値とはしない。

### 初回完了時点の値幅・時間

| 通貨ペア | 波 | 件数 | 値幅中央値（pips） | 値幅P25〜P75（pips） | 所要時間中央値（時間） | 確認遅延中央値（時間） |
| --- | ---: | ---: | ---: | --- | ---: | ---: |
| USDJPY | 1 | 39 | 135.00 | 88.15〜186.30 | 22.0 | 19.0 |
| USDJPY | 3 | 15 | 190.00 | 139.20〜262.95 | 36.0 | 21.0 |
| USDJPY | 5 | 6 | 202.35 | 89.47〜318.15 | 45.0 | 9.5 |
| EURUSD | 1 | 32 | 82.05 | 51.10〜118.43 | 20.0 | 17.0 |
| EURUSD | 3 | 15 | 90.60 | 57.15〜112.65 | 63.0 | 20.0 |
| EURUSD | 5 | 14 | 79.05 | 67.75〜92.90 | 17.0 | 15.5 |
| GBPJPY | 1 | 29 | 218.50 | 167.40〜306.00 | 29.0 | 22.0 |
| GBPJPY | 3 | 13 | 219.10 | 188.30〜241.70 | 37.0 | 23.0 |
| GBPJPY | 5 | 10 | 166.35 | 131.40〜239.53 | 36.0 | 10.5 |

P25〜P75は採用標本の中央50%の範囲で、予測区間・信頼区間ではない。

### 比較から分かること

- **USDJPY：第3波は第1波より大きい傾向。** 中央値は135.00→190.00 pips、約1.41倍。
  所要時間も22→36時間。第5波の中央値は202.35 pipsだが6件しかなく、下降は1件のみ。
  第5波が常に最大という判断には使えない。
- **EURUSD：波番号による値幅差は比較的小さい。** 第1波82.05、第3波90.60、第5波79.05 pips。
  第3波の所要時間中央値は63時間と長いが、値幅中央値は第1波の約1.10倍。
  波番号だけで値幅と時間が同じ比率で増えるわけではない。
- **GBPJPY：第1波と第3波の中央値はほぼ同じ。** 218.50対219.10 pipsで、差は0.60 pips。
  第5波は166.35 pipsと小さい。第1波のP25〜P75は167.40〜306.00で、
  第3波の188.30〜241.70より広く、中央値が近くても分布は同じではない。
- **3ペアとも、第5波の確認遅延中央値は第1波・第3波より短い。**
  ただし第5波の完了には別の修正Waveも参照するため、判定構造の違いを含む。
  価格が今後伸びる速さや、エントリーの優位性を測った結果ではない。
- 上記は別々の採用波動の分布比較。同じ一連の波動の第1波・第3波・第5波を対応付けた倍率ではない。
  同一サイクルで第3波が第1波より長いか等を調べるには、サイクルの対応付けが必要。

### 完了後の変化

既存集計の「最終観測と初回の差」に加え、初回完了後からcutoffまでの全ての一意な保存観測を読み、
起点・終点の時刻または価格が初回と異なる観測が一度でもあったかを調べた。
ここで「途中変化あり」は値幅の増加だけを意味せず、時刻変更・縮小・後で元に戻る変化も含む。

| 通貨ペア | 波 | 件数 | 完了後に未完了へ戻ったキー | 起終点が途中で変化したキー | 最終観測でも初回と異なるキー |
| --- | ---: | ---: | ---: | ---: | ---: |
| USDJPY | 1 | 39 | 21 | 7 | 4 |
| USDJPY | 3 | 15 | 12 | 7 | 5 |
| USDJPY | 5 | 6 | 5 | 2 | 0 |
| EURUSD | 1 | 32 | 20 | 9 | 7 |
| EURUSD | 3 | 15 | 10 | 3 | 2 |
| EURUSD | 5 | 14 | 10 | 5 | 4 |
| GBPJPY | 1 | 29 | 23 | 12 | 6 |
| GBPJPY | 3 | 13 | 8 | 2 | 2 |
| GBPJPY | 5 | 10 | 5 | 2 | 1 |

- 未完了への戻りは114/173件（65.9%）。起終点の途中変化は49/173件（28.3%）、
  最終観測でも差が残るものは31/173件（17.9%）。これらは重複し得るため合計しない。
- 差の18件は途中で起終点が変わった後、最後に観測できた起終点が初回と一致していた。
  **初回と最終だけの比較では、途中の変化を捉えきれない。**
- 例えばUSDJPY第5波は最終差0件でも、途中変化2件、未完了への戻り5件。
  「最終値幅が変わらないから、途中の判定も安定していた」とは言えない。
- 未完了への戻りは、後続の折り返し点が出力から消えるなど、完了条件を満たさなくなった場合も含む。
  起終点の変更や値幅変更とは区別する。
- 波動ごとに初回完了後の追跡可能期間が異なり、途中で出力から消えることもある。
  上記比率はこの観測期間内での記述値で、等しい追跡期間で比較した安定性の確率ではない。
  集計に使う値幅は初回完了時点を維持する。

### 集計ツールへの示唆と残る確認

1. 通貨ペア×波番号の区分を基本とし、件数・中央値・P25〜P75・所要時間・確認遅延を併記する。
   3ペアのpipsを一つの平均に混ぜたり、共通の「第3波倍率」を決めたりしない。
2. 初回完了と最終観測を分け、未完了への戻り、途中の起終点変更、最終差を別々に扱う。
   今回の途中変化の集計は分析JSONに保存したもので、DBスキーマや既存V2プログラムは変更していない。
3. USDJPY第5波6件、GBPJPY第5波10件などは少数標本として扱う。
   方向別に分けるとさらに少なく、USDJPY第5波▼は1件、GBPJPY第3波▼・第5波▲は各4件。
4. 初回から完了、欠測なし、期間条件、波番号変更候補除外を満たした採用標本の結果であり、
   発生した全波動の分布でも、エントリー後の残り値幅・利益の分布でもない。
   今回だけでエントリー条件やH1値幅注意の閾値を決めず、次に予定している月別の偏りを確認する。

詳細は `output/elliot-wave-history-additional-pairs-20251001-20260930/wave-number-analysis-v2.json`。
9区分の分位点・最大値・方向別内訳・各採用キーの途中変化件数と最初の変化時刻を保存した。
DBは読み取り専用で確認し、元観測・追跡・集計の内容は変更していない。


## 月別の偏りの確認（2026-12-05）

V2採用173波動について、**初回完了時点の値幅の終点が属する月**を基本として確認した。
採用明細から月別件数・中央値を再計算し、DBに保存した月別集計との一致を確認した。
完了を観測した月、除外理由、観測失敗、波番号構成は別集計として照合した。

月別の違いはあるが、今回の1年間だけでは季節性を判断できない。
波動数は標本の採用条件や波番号の構成にも左右され、観測欠測だけで偏りを説明できない。

### 採用件数と値幅中央値

各欄は **採用件数 / 値幅中央値（native pips）**。0件の中央値は計算しない。
時間足はH1、期間は2025-10-01以上2026-10-01未満、月の区切りはMT5サーバー時刻。

| 終点の月 | USDJPY | EURUSD | GBPJPY |
| --- | ---: | ---: | ---: |
| 2025-10 | 5 / 214.40 | 0 / — | 7 / 228.40 |
| 2025-11 | 6 / 160.50 | 5 / 76.20 | 4 / 196.45 |
| 2025-12 | 1 / 124.90 | 4 / 80.30 | 5 / 188.30 |
| 2026-01 | 6 / 167.30 | 6 / 135.15 | 4 / 231.75 |
| 2026-02 | 1 / 310.70 | 4 / 63.70 | 2 / 250.95 |
| 2026-03 | 6 / 148.70 | 6 / 139.90 | 4 / 178.20 |
| 2026-04 | 3 / 214.30 | 8 / 99.35 | 7 / 181.30 |
| 2026-05 | 8 / 106.70 | 6 / 93.45 | 1 / 167.40 |
| 2026-06 | 9 / 74.80 | 4 / 50.90 | 5 / 225.60 |
| 2026-07 | 3 / 221.80 | 8 / 68.45 | 4 / 231.80 |
| 2026-08 | 7 / 176.50 | 7 / 66.30 | 3 / 222.70 |
| 2026-09 | 5 / 243.00 | 3 / 92.30 | 6 / 287.40 |

- USDJPYの月別採用は1〜9件。2025年12月・2026年2月は各1件で、
  2月の310.70 pipsという中央値は第3波1件そのもの。
- EURUSDは0〜8件。2025年10月は0件、2026年4月・7月は各8件。
- GBPJPYは1〜7件。2026年5月は第1波1件のみ。
- 各月の観測数は3ペアで同じ480〜552件。観測期間の長さにも差はあるが、
  欠測なしで採用0件や1件の月があるため、採用件数の差を観測数の差だけには帰せない。

### 欠測がない月でも採用数は少なくなる

EURUSDの2025年10月は全552観測が成功し、GAPは0件だった。
同月を初回完了時点の終点に持つ完了キーは14件あったが、次の理由で全て参考区分となった。

- 初出時に既に完了（`BASELINE_COMPLETE`）：4件。
- 同一キーの連続観測が途切れた後の完了（`COMPLETE_AFTER_GAP`）：7件。
- 波番号変更候補（`WAVE_NUMBER_LINK_CANDIDATE`）：3件。

この`COMPLETE_AFTER_GAP`には、成功した観測で一度出力から消え、再出現時に完了していた場合も含む。
**GAPイベント0件でも、この除外区分は発生する。** 10月の採用0件は「波動が発生しなかった」ことを意味しない。
USDJPYの2025年12月、GBPJPYの2026年5月も観測失敗0件だが採用は各1件だった。

### 欠測除外ルールによる影響

追加除外6件の終点月は、2025年11月1件、12月2件、2026年2月3件。
欠測対象月や完了観測月と必ずしも一致しない。
例えばGBPJPYの12月26日終点の波動は翌年1月2日に完了を観測し、
2月2日終点の波動は3月9日に完了を観測したが、値幅の月別集計ではそれぞれ12月・2月に属する。

以下は、他の条件を固定し、追加の欠測範囲確認だけを仮に外した場合との感度比較。
右側は正式な採用結果ではなく、欠測がない相場を再現したものでもない。元DBの集計は変更していない。

| 通貨ペア・終点月 | V2件数 / 中央値 | 欠測範囲確認だけを外した場合の件数 / 中央値 |
| --- | ---: | ---: |
| USDJPY・2026-02 | 1 / 310.70 | 2 / 237.75 |
| EURUSD・2026-02 | 4 / 63.70 | 5 / 72.40 |
| GBPJPY・2025-11 | 4 / 196.45 | 5 / 218.20 |
| GBPJPY・2025-12 | 5 / 188.30 | 7 / 188.30 |
| GBPJPY・2026-02 | 2 / 250.95 | 3 / 270.50 |

USDJPYの2月は1件の追加除外で中央値が237.75→310.70となる。
少数標本の月では除外1件でも代表値が大きく動くため、中央値だけで大小を評価しない。
GBPJPYの12月は2件を追加除外しても中央値188.30は同じであり、中央値が同じでも標本は異なる。

### 月をまたぐ完了と期間端

採用波動で終点月と完了観測月が違うものは7件（USDJPY 3件、EURUSD 2件、GBPJPY 2件）。
例えばUSDJPYの2025年12月は終点月では1件だが、完了を観測した月では0件。
唯一の波動は12月31日17:00が終点、2026年1月2日06:00が初回完了だった。

値幅分布には終点月、判定が利用可能になった時期には完了観測月を使い、混ぜない。
この7件は全て集計期間内の月移動で、どちらの集計方法でも採用総数173件は一致した。

収集開始月に初めて観測したキー数はUSDJPY 65、EURUSD 73、GBPJPY 61件。
過去の波動を初めて出力に含んだものもあるため、その月に発生した波動数とは解釈しない。
同様に、未完了キーは初回完了時点の終点を持たないので、採用波動と同じ終点月の分母へ混ぜない。
JSONでは未完了キーの内訳を初出月で別に記録した。

期間末の最終観測に存在し、まだ一度も完了していないキーはUSDJPY 5、EURUSD 8、GBPJPY 9件、計22件。
うち起点が2026年9月のものはUSDJPY 2、EURUSD 1、GBPJPY 0件で、古い起点のキーも含まれる。
これらが将来完了するかは今回のデータでは分からず、22件を将来の採用件数とは扱わない。
期間末近くの波動は完了確認の余地が短いため、9月の値も暫定的な分布として扱う。

### 波番号の構成と月別比較の限界

月×通貨ペア×波番号の108区分のうち、0件が25区分、1〜2件が58区分、3〜4件が19区分。
**5件以上ある区分は6区分だけ**で、月別・波番号別の大小順位は不安定になりやすい。

- USDJPYの2026年2月は第3波1件、3月は第1波6件のみ。
  310.70→148.70という月別中央値の違いには、波番号構成の違いも含まれる。
- GBPJPYの2026年9月は全体中央値287.40 pipsだが、第1波3件の中央値は164.30。
  第3波1件687.50、第5波2件の中央値352.80を含むため、全波番号が同じように大きかったとは言えない。
- USDJPYとEURUSDでは6月の全体中央値がそれぞれ74.80、50.90と低いが、
  各波番号の件数は1〜5件程度。単年の結果から「毎年6月は値幅が小さい」とは結論しない。

次の集計仕様では、月別値に件数・波番号内訳・欠測除外数を併記し、
少数標本の中央値を単独で目立たせないことが有用。
期間比較を強める場合は、同じ条件で別年度と期間終了後の追跡を追加し、
固定した終点期間に対する追加の完了・波番号変更候補を別cutoffの結果として比較する。
現時点では採用ルールを緩和する根拠は得られていない。

詳細は `output/elliot-wave-history-additional-pairs-20251001-20260930/monthly-bias-analysis-v2.json`。
月別の観測数・失敗数・採用数・値幅・波番号構成・参考区分の理由・初出月別の未完了数、
月をまたぐ完了7件、期間末に存在する未完了キー22件、欠測範囲確認の感度比較を保存した。
観測失敗は延べ8件、追加除外は6波動、採用は173波動で元の全体集計と一致した。
DBは読み取り専用で確認し、観測・追跡・集計コードやDB内容の変更は行っていない。


## 他時間足への拡張：基本設計と保存データの適用確認（2026-12-05）

最初の対象を**H4・D1**とする。現在のH1収集で保存した上位足のpointsを使い、
対象足の新足開始時点だけを抽出して、波動区間を復元する方式から進める。
この段階では基本設計と読み取り専用の適用確認を行った。H4・D1の正式な追跡・採用集計・DB保存は未実装。

### 保存済みデータでできること

`ElliotAsOfProbe`はH1新足ごとにMN1→W1→D1→H4→H1を分析し、全時間足の分析点を保存している。
一方、区間CSVの`writeLegs()`はH1だけを出力する。
H4・D1についても、元の時点の分析点に起終点の時刻・価格・波番号・方向・仮想点/補正点フラグがあるため、
この情報から親の第1・第3・第5波を復元できる。

復元方法をMQL5の`writeLegs()`に合わせて試作し、H1の既存legsと照合した。
同一波番号が連続する内部区間をまとめ、起終点・区間数・時刻差・本数差・状態・値幅などが一致した。
確認数はUSDJPY 190,770行、EURUSD 220,246行、GBPJPY 173,132行、合計584,148行。
価格・pipsの微小な表現差は1e-6未満で照合した。これは完了追跡・採用件数の検証ではなく、区間復元の検証である。

| 通貨ペア | 対象足 | 特定できた新足時点 | 利用可能な成功観測 | 失敗観測 | 復元した区間観測行 | 観測された波動キー |
| --- | --- | ---: | ---: | ---: | ---: | ---: |
| USDJPY | H4 | 1554 | 1553 | 1 | 40026 | 111 |
| USDJPY | D1 | 259 | 258 | 1 | 6336 | 41 |
| EURUSD | H4 | 1554 | 1552 | 2 | 48244 | 106 |
| EURUSD | D1 | 259 | 257 | 2 | 3252 | 19 |
| GBPJPY | H4 | 1554 | 1549 | 5 | 70158 | 122 |
| GBPJPY | D1 | 259 | 254 | 5 | 6362 | 38 |

対象期間はH1と同じ2025-10-01以上2026-10-01未満。
上表は採用前の観測数・キー数であり、完了波動数や集計に採用できる件数ではない。
H4・D1とも、保存済みの実在足時刻に基づく並びと直前足参照に矛盾はなかった。
失敗は既知の週明けの遅延で、翌時刻の価格・波動を新足時点へ繰り上げて使っていない。

### 観測頻度と分析時間足を分ける

- 元の収集頻度：`H1`。テスターモードは`M1_OHLC`、テスター時間足はH1のまま記録する。
- 対象分析足：`H4`または`D1`。時間足IDは実際の16388 / 16408を使う。
- 追跡頻度：最初は`TARGET_BAR_OPEN`。対象足の新足時点だけで完了・消失・再出現を追跡する。
- H4を毎時観測する方式は別の`H1_CADENCE`として将来区別する。
  同じH4分析でも4時間ごとの追跡と毎時の追跡では、途中の変化や初回完了時刻が異なるため混ぜない。
- 新足直後の分析であり、直前足の終値時点へ遡った分析とはしない。許容遅延は60秒を維持する。

観測選択は`frames`の対象時間足の`current_time`と元の観測対象時刻が等しいものを採用する。
`timestamp % 14400`や日付文字列だけで新足を推定しない。
休場・サーバー時刻・日足の開始時刻は保存された実在足を基準にする。

元観測が失敗して対象足のframe行がない場合、後の成功観測に記録された`current_time`等から
欠けた新足時点を特定できることがある。その情報はGAP検出にだけ使い、後のpointsで失敗観測を埋めない。
検出根拠の観測IDと検出時刻を記録し、cutoffより後の情報をその時点の判定へ持ち込まない。
対象足まるごとの観測が欠ける場合は直前足参照の不連続を別途検出する。
開始時点を特定できない場合も、成功観測扱いにはせず不明・欠測として残す。

### 共通化する処理

| 責務 | 既存のH1固定箇所 | 新しい共通処理 |
| --- | --- | --- |
| 観測選択 | EAのH1新足、indexのH1時刻 | 対象足の実在する開始時刻・前足時刻を取得 |
| 区間復元 | EAの`writeLegs()`はH1のみ | 指定frameのpointsから親波動を組み立てる |
| 完了判定 | `has_successor()`周辺のH1抽出 | 同じ対象足の実在する反対方向の後続点を確認 |
| キー | `H1:方向:波番号:起点` | `対象足:方向:波番号:起点` |
| 消失理由 | H1 pointsの出力範囲 | 対象足の出力範囲・同一起点・波番号変更候補 |
| 欠測 | H1観測時刻の連続性 | 選択した観測頻度と対象足の連続性を確認 |
| 採用・集計 | H1追跡を前提にしたV2 | 対象足・観測頻度ごとに初回完了/GAP範囲を確認 |

第5波の完了判定は同じ時間足の修正Waveを参照する。H1の後続点をH4やD1の完了根拠として使用しない。
波番号変更候補は同じ通貨ペア・同じ対象足・同じ追跡run内で照合する。
波動区間0件でも観測自体が有効なら、分析失敗と区別して記録する。

### 既存H1との互換性と保存方式

既存のPython4ファイルは追跡実装ハッシュに含まれ、V1/V2集計にもハッシュが引き継がれる。
これらを直接汎用化すると保存済みH1の再検証条件が変わるため、既存ファイルはそのまま残す。
新しい多時間足用の抽出・追跡・保存・検証経路を別モジュールとして追加する。
H4/D1のIDを一時的にH1へ置換して旧処理へ流す方法は採らない。

新形式は**別の研究用DB（schema version 2）**へ保存し、既存のschema version 1 DBは移行・上書きしない。
新DBでは以下を保存する設計とする。

- 元データのsource hash、元collection/observation ID・sequence・payload hash。
- 元payloadの不変なコピーと元の形式識別。元のH1 CSV由来の内容を書き換えない。
- 対象時間足、元の収集足、観測方式、許容遅延、期間、cutoff、抽出・完了・採用ルールの版と実装ハッシュ。
- 対象足の新足時刻・直前足時刻・評価時刻・GAP検出根拠。
- 復元したlegsは元payloadと別テーブルに保存し、元pointsの開始行・終了行を参照する。
  H4/D1に存在しない元CSVの`source_leg_row_no`を捏造しない。
- 完了根拠は元payloadのpoints行番号を保持する。抽出後に並べ替えた一時配列の行番号と混同しない。
- 時間足ごとに独立したtracking run・aggregation runを作り、状態・再開位置・件数を分離する。

初期版の元データ適格条件は、従来の**観測全体の検証がOK**であること。
H1側が失敗した観測からH4だけを部分救済する変更は含めない。
元collectionがPARTIALでも、完走・保存完了・再計算一致・明示的GAPの条件を満たす場合に限定して扱う。

pips単位は保存済みH1 legsから得た同一銘柄のpip sizeを照合して引き継ぎ、その出所を保存する。
現在の銘柄設定や現在の為替レートから再計算しない。pip sizeが不明・混在するデータは停止する。
H4とD1でもnative pips、暦時間、初回完了時点の値幅を使用する。

### 実装順と受入条件

1. **共通の時間足別区間抽出器と観測選択器**を追加。
   H1の既存legsとの一致、第3波等の内部区間、第5波の修正Wave、仮想点・補正点・不正区間、
   対象足0区間、実在足の休場境界、失敗した新足の保持をテストする。
2. 新DB形式と元データ・復元legsの保存、読み取り専用の再計算検証を実装。
   保存途中からの再開、重複実行、改変検出、元pointsの参照を確認する。
3. 共通の完了・消失・再出現・波番号変更候補の追跡と、欠測をまたぐ初回完了の除外を実装。
   選択しなかったH1途中時刻を欠測扱いにせず、対象足の欠測は保持する。
4. USDJPYのH4から保存・追跡・採用を検証し、D1、EURUSD・GBPJPYへ広げる。
   上表の観測数が一致し、除外・採用明細を元pointsまで再検証できることを受入条件とする。
   H1を新経路で処理した場合は、従来V2の採用60 / 61 / 52件と初回値幅まで一致させる。
5. 新しいH4/D1専用EAの短期間収集と突き合わせて、保存H1観測からの抽出と直接収集の一致を確認する。
   直接収集のEAでは対象足・観測頻度・許容秒数をメタデータ化し、CSV形式を旧版と区別する。

D1では今回の1年で観測されたキー自体が19〜41件で、採用件数はさらに少なくなる可能性がある。
H1との値幅分布比較は正式な完了追跡後に行い、必要なら複数年へ拡大する。
W1/MN1は保存点を利用できるが標本確保と可変長の足境界を確認してから追加する。
M15/M5/M1は現在の収集対象に含まれないため、新しいEAでの収集が必要。

適用確認の証跡：`output/elliot-wave-history-additional-pairs-20251001-20260930/multiframe-feasibility.json`。
元DBは読み取り専用で開き、既存EA・追跡処理・スキーマ・採用結果を変更していない。


## H1・同じ3ペアの過去期間拡張（2026-12-05）

USDJPY・EURUSD・GBPJPYの観測開始を2025-10-01から**2025-01-01**へ早め、
2026-10-01未満までの21か月を再収集した。追加期間は2025年1〜9月の9か月。
旧12か月DBは読み取り専用で照合し、新しい通貨ペア別DBへ保存した。
本節はH1の期間拡張の結果であり、上記H4・D1の基本設計の実装は含まない。

### 実行条件と保存先

- `ElliotAsOfProbe` v1.10、H1、1分足OHLC、許容遅延60秒、最大取得200,000本、Wave数5。
- MN1の履歴準備のためテスター開始は2011-01-01。観測期間は2025-01-01以上2026-10-01未満（MT5サーバー時刻）。
- 分析版は`ELLIOT_MN1_V7`、採用ルールは`FIRST_GAP_FREE_COMPLETION_V2`。
- EA・分析・追跡・採用処理は変更していない。実行バイナリのSHA-256は
  `f66d1962322f5cab562d945f51bb40b5ff50c618c8f14f1c079447f2d50a5153`で前回と同一。
- 実行用プリセットは`Scripts/Mstng/Analysis/BacktestPresets/ElliotAsOfProbe.{通貨ペア}.series21months.ini`。
- 保存先は`output/elliot-wave-history-3pairs-20250101-20260930/{通貨ペア}/elliot-wave-history.sqlite`。
  各DBのcollection / tracking run / aggregation run IDはいずれも1。

| 通貨ペア | Common Filesの収集prefix | source hash |
| --- | --- | --- |
| USDJPY | `elliot-series-USDJPY-1735689600-167375296` | `d5f74c934287a743c6335bfe86fcc34c65aa7a0c4cbeb9b098d4276536a0c882` |
| EURUSD | `elliot-series-EURUSD-1735689600-167648218` | `906ee23247881afaa78d098f6a8ca013106628c3b506ecbfc35538c49d692bb0` |
| GBPJPY | `elliot-series-GBPJPY-1735689600-167033718` | `694c3fa6304bdef5a1c0e787c85caa32fda731fd41d77085d8b8275dab28239e` |

### 収集・欠測・追跡

全ペアが`FINISHED`で完走し、各10,872時点、合計32,616時点を保存した。
各ペアの追加観測は4,656時点。最初の実在観測は2025-01-02 00:00、最後は2026-09-30 23:00。

| 通貨ペア | 保存観測 | 検証OK | 遅延失敗 | 開始時点未観測 | 波動キー | 区間観測行 | イベント | 波番号変更候補 |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| USDJPY | 10872 | 10870 | 1 | 1 | 597 | 332178 | 21177 | 160 |
| EURUSD | 10872 | 10869 | 2 | 1 | 588 | 341139 | 19357 | 163 |
| GBPJPY | 10872 | 10859 | 12 | 1 | 625 | 341523 | 27309 | 122 |

遅延失敗はすべて`TARGET_MISSED`。追加9か月の遅延失敗はUSDJPY・EURUSDが0件、GBPJPYが7件だった。
GBPJPYの追加分は2025-01-06（360秒）、01-13（780秒）、01-20（360秒）、
01-21（360秒）、02-10（360秒）、02-24（360秒）、09-15（1860秒）。すべて00:00の観測で、
01-21は火曜日のため、遅延を週明けだけの事象として扱わない。

指定した1月1日に観測がなく、初回が1月2日になるため、既存インポーターは初回観測を
`VALIDATION_FAILED / START_NOT_OBSERVED`として保持する。
これはEAの遅延失敗（USDJPY 1・EURUSD 2・GBPJPY 12件）とは別で、各ペアの検証失敗数に1件ずつ加わる。
初回の元CSVは保存し、成功観測への救済や翌時刻のデータによる補間は行っていない。
追跡には開始境界のGAPも残す。collection / trackingの状態はすべて`PARTIAL`、
全件を検証したうえでのaggregationの保存状態は`READY`。

### 既存12か月との照合

重複期間2025-10-01以上2026-10-01未満の各6,216時点について、
観測時刻・評価時刻・成否と、成功観測の分析点・区間・価格・方向・波番号を照合した。
USDJPYは成功6,215＋失敗1、EURUSDは成功6,214＋失敗2、GBPJPYは成功6,211＋失敗5で一致。

成功観測は既存`compare()`を使用し、ウォームアップ情報と利用可能履歴の管理項目を比較対象から外す。
失敗観測はエラー内容・遅延・設定・各テーブルを照合し、収集開始日に依存する`warmup_bar`だけを除外した。
最初の比較では失敗観測の`warmup_bar`も比較したためUSDJPY・GBPJPYで差を検出したが、
原因を確認して再照合した結果、観測結果の差はなかった。最終証跡は`overlap-verification-v2.json`。

### 採用集計

| 通貨ペア | 旧12か月 | 今回21か月 | 増加 | 第1波 | 第3波 | 第5波 | 初回値幅の中央値（native pips） |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| USDJPY | 60 | 109 | 49 | 70 | 26 | 13 | 176.4 |
| EURUSD | 61 | 113 | 52 | 64 | 28 | 21 | 90.5 |
| GBPJPY | 52 | 93 | 41 | 50 | 28 | 15 | 194.6 |
| 合計 | 173 | 315 | 142 | 184 | 82 | 49 | — |

従来採用した173波動は、キー・採用区分・初回完了種別・初回完了時刻・起終点時刻・価格・値幅まで一致した。
増加した142波動の初回終点はすべて追加期間に属し、重複期間での新規採用は0件。
GAPをまたぐ初回完了の追加除外はUSDJPY 1・EURUSD 1・GBPJPY 6件。
この件数はV2の追加除外であり、既存の`COMPLETE_AFTER_GAP`などによる除外総数とは異なる。

採用件数は増えたが、第5波は各13〜21件で、月別・方向別へ分けると標本はまだ少ない。
中央値は通貨ペア固有のpips単位で、JPY換算や共通リスク単位ではない。
次は追加期間と既存期間を分け、波番号別・月別の分布が期間によってどれほど変わるかを確認する。

各DBの保存観測・追跡イベント・集計明細を既存の検証処理で再計算し、すべて`verification_status=OK`を確認した。
集約証跡は保存先直下の`experiment.json`、`collection-completion.json`、`expansion-results.json`。
各ペア配下にインポート結果・観測監査・重複照合・追跡結果・V2集計結果・V2再検証結果を保存した。


## H1・年別／期間別の波番号別分布（2026-12-05）

21か月のV2採用315波動を、通貨ペア・第1／第3／第5波・期間別に比較した。
主比較は月範囲をそろえた**2025年1〜9月と2026年1〜9月**。
2025年通年と2026年1〜9月の比較、追加9か月と従来12か月の比較も併記する。

### 集計方法

- 各波動キーを1件とし、初回のCOMPLETED時点で記録した値幅を使用。更新・再出現で水増しせず、後の改訂値も使わない。
- 期間の所属は初回完了時に記録された**終点時刻**で決める。完了を検知した日付とは区別する。
- 時刻はMT5サーバー時刻、値幅はnative pips。USDJPY・GBPJPYは0.01、EURUSDは0.0001を1 pipとする。
- 中央50％はP25〜P75、P90は90パーセンタイル。既存集計と同じ(n−1)×割合の線形補間を使用する。
- 比較期間末までに完了が確認できた波動だけの感度確認も実施した。
- n<10は少数例として扱う目安であり、n>=10なら十分とする基準ではない。独立標本を仮定した有意差検定は実施していない。

### 同じ1〜9月の比較（主比較）

各分布欄は「中央値［P25〜P75］」。P90もnative pips。増減率は中央値の変化。

| 通貨ペア | 波 | 2025年 n | 2025年 分布 | P90 | 2026年 n | 2026年 分布 | P90 | 中央値増減 |
| --- | ---: | ---: | --- | ---: | ---: | --- | ---: | ---: |
| USDJPY | 1 | 31 | 228.20［147.00〜310.10］ | 387.00 | 32 | 125.90［74.45〜196.98］ | 273.73 | -44.8% |
| USDJPY | 3 | 11 | 231.10［158.60〜325.45］ | 335.90 | 10 | 187.85［105.55〜272.92］ | 337.27 | -18.7% |
| USDJPY | 5 | 7 | 166.10［150.15〜180.30］ | 224.40 | 6 | 202.35［89.47〜318.15］ | 449.90 | +21.8% |
| EURUSD | 1 | 32 | 108.15［84.13〜151.40］ | 203.32 | 28 | 76.15［50.77〜118.43］ | 164.00 | -29.6% |
| EURUSD | 3 | 13 | 111.80［102.70〜226.00］ | 239.80 | 13 | 100.40［54.70〜113.20］ | 219.80 | -10.2% |
| EURUSD | 5 | 7 | 64.00［61.35〜80.40］ | 120.44 | 11 | 79.80［72.25〜97.50］ | 143.90 | +24.7% |
| GBPJPY | 1 | 21 | 159.40［115.40〜269.00］ | 423.90 | 22 | 193.75［164.45〜297.13］ | 396.63 | +21.5% |
| GBPJPY | 3 | 15 | 194.60［143.05〜347.80］ | 383.54 | 7 | 225.60［187.35〜294.10］ | 454.22 | +15.9% |
| GBPJPY | 5 | 5 | 192.90［158.50〜219.50］ | 294.50 | 7 | 233.90［147.25〜257.45］ | 352.78 | +21.3% |

USDJPYの第1波は228.20→125.90 pips（−44.8％）、EURUSDは108.15→76.15（−29.6％）。
この縮小はUP/DOWN別でも見られ、USDJPYはUP 208.50→116.80、DOWN 238.10→135.00、
EURUSDはUP 133.00→83.55、DOWN 89.30→68.45だった。方向構成の変化だけによる結果ではない。

GBPJPYの第1波は159.40→193.75 pips（＋21.5％）。UPは215.80→222.70、DOWNは152.35→167.40で、
方向別の変化は全体ほど大きくない。UPの構成比も7/21から11/22へ増えているため、構成の影響を併せて読む。

第3波の中央値はUSDJPY・EURUSDで低下、GBPJPYで上昇したが、中央50％の範囲は重なっている。
GBPJPYは2026年が7件で、後述の期間境界1件を除くと中央値差がほぼなくなる。
第5波は同月比較では3ペアとも中央値が上昇した。ただし2025年側はUSDJPY 7・EURUSD 7・GBPJPY 5件に限られ、
裾のP90や順位を安定した特性とはみなせない。例えばUSDJPYの2026年第5波は6件で、P90は449.90 pips。

### 年別と追加／従来期間の比較

各セルは「件数 / 中央値pips」。2025年通年と従来期間は12か月、他の2期間は9か月で、
件数をそのまま発生頻度として比較しない。JSONには月数で割った件数も保存した。

| 通貨ペア | 波 | 2025年通年 | 2026年1〜9月 | 追加：2025年1〜9月 | 従来：2025年10月〜2026年9月 |
| --- | ---: | ---: | ---: | ---: | ---: |
| USDJPY | 1 | 38 / 194.40 | 32 / 125.90 | 31 / 228.20 | 39 / 135.00 |
| USDJPY | 3 | 16 / 216.40 | 10 / 187.85 | 11 / 231.10 | 15 / 190.00 |
| USDJPY | 5 | 7 / 166.10 | 6 / 202.35 | 7 / 166.10 | 6 / 202.35 |
| EURUSD | 1 | 36 / 104.35 | 28 / 76.15 | 32 / 108.15 | 32 / 82.05 |
| EURUSD | 3 | 15 / 109.20 | 13 / 100.40 | 13 / 111.80 | 15 / 90.60 |
| EURUSD | 5 | 10 / 65.15 | 11 / 79.80 | 7 / 64.00 | 14 / 79.05 |
| GBPJPY | 1 | 28 / 193.20 | 22 / 193.75 | 21 / 159.40 | 29 / 218.50 |
| GBPJPY | 3 | 21 / 194.60 | 7 / 225.60 | 15 / 194.60 | 13 / 219.10 |
| GBPJPY | 5 | 8 / 166.15 | 7 / 233.90 | 5 / 192.90 | 10 / 166.35 |

2025年通年は179件、2026年1〜9月は136件。追加期間142件＋従来期間173件とも合計315件で一致する。
これらは同じ315波動の別の切り口であり、表の期間同士を足し合わせて標本数を増やさない。

期間選択の影響が大きいのはGBPJPYの第5波。同月比較では192.90→233.90と拡大するが、
追加期間と従来期間では192.90→166.35と縮小する。従来期間に含む2025年10〜12月の3件は中央値130.00で、
小さい標本と期間構成が結果を変えている。2025年第4四半期だけではUSDJPY第5波は採用0件で分布を計算できない。

### 期間末をまたぐ完了確認

終点時刻による分類では、以下の2波動が対象期間後に完了確認されている。

| 通貨ペア・波 | 初回終点 | 完了確認 | 影響する区分 | 期間内完了だけの中央値 |
| --- | --- | --- | --- | --- |
| USDJPY・第3波 | 2025-12-31 17:00 | 2026-01-02 06:00 | 2025年通年 | 16件・216.40 → 15件・225.70 |
| GBPJPY・第3波 | 2025-09-30 16:00 | 2025-10-01 09:00 | 2025年1〜9月 | 15件・194.60 → 14件・224.95 |

GBPJPY第3波の同月比較は、この1件を除くと224.95→225.60 pips（約＋0.3％）。
終点基準の＋15.9％だけから、2026年に値幅が拡大したとは結論づけない。
USDJPYの年越し波動は同月比較の2025年1〜9月には含まれない。
他の主比較グループには期間末を越えた完了確認はなかった。

ここでの感度確認は最終315件から完了時刻で絞ったもので、各年末時点の全追跡状態を再現した検証ではない。
開始時点の未観測・遅延GAPは従来どおり保持する。2026年9月末までに完了未確認の波動は採用されず、
2025年側より追跡できる後続期間が短いという末尾の打ち切りも残る。

### 読み取りと次の確認

- 第1波はUSDJPY・EURUSDで縮小が観測され、GBPJPYは同じ変化をしていない。3ペア共通の値幅分布としてまとめない。
- 第3波はGBPJPYの境界感度、第5波は少数例と期間構成の影響が大きい。波番号だけで常に値幅の大小が決まる結果ではない。
- 同じ1〜9月でも各月の採用件数は均等ではない。季節性や将来の値幅を裏づける比較ではなく、今回の採用標本の記述統計である。
- 次は境界時点での追跡打ち切りをそろえた集計、または過去年の追加によって、期間依存と少数例の影響を確認する。

3DBを読み取り専用で開き、採用315件のキー・初回完了時刻・終点時刻・波番号・値幅を保存済み再検証JSONと照合した。
起終点価格とpip sizeからの値幅再計算も一致し、年別・追加／従来の件数分割も315件で一致した。
EA・分析処理・採用ルール・DB内容は変更していない。
証跡：`output/elliot-wave-history-3pairs-20250101-20260930/year-period-wave-distribution.json`。
全期間の件数・平均・中央値・P25・P75・P90・最小最大、所要時間、方向別、月別、境界除外時の集計と波動キーを保存した。

## 2021〜2024年の年初収集可否（2026-12-05）

過去へ拡張する前に、USDJPY・EURUSD・GBPJPYの各年初を短期間ずつ検証した。
3ペアとも **2021-01-04 01:00の時点からH1波動を収集できた**。
今回の確認範囲は各年の1月4日01:00以上、1月16日00:00未満（サーバー時刻）。
2021〜2024年の通年収集、2021年より前、サーバーが提供する最古日時は未確認である。

### 実行条件と結果

- `ElliotAsOfProbe` v1.10、H1、1分足OHLC、許容遅延60秒、`probeMaxBars=200000`、Wave数5。
- テスター自体は2011-01-01〜2026-10-01。EAが年別の短期間だけ観測する設定とし、12ケースのログで期間・モデル・入力・完了を照合した。
- 分析バージョン `ELLIOT_MN1_V7`、分析ハッシュ `6f5d6ac0601aecd4b53f58a000a9c37f1c08cda1f9af6479ebbaac488186a226`。
- 実行バイナリSHA-256 `f66d1962322f5cab562d945f51bb40b5ff50c618c8f14f1c079447f2d50a5153`。既存の分析処理・Wave数・採用ルールは変更していない。

各セルは「正常観測 / 記録総数」。記録総数は波動件数ではなくH1の観測時点数である。

| 年 | USDJPY | EURUSD | GBPJPY | 履歴不足・分析失敗 |
| --- | ---: | ---: | ---: | ---: |
| 2021 | 239 / 239 | 239 / 239 | 239 / 239 | 0 |
| 2022 | 215 / 215 | 215 / 215 | 215 / 215 | 0 |
| 2023 | 191 / 191 | 191 / 191 | 191 / 191 | 0 |
| 2024 | 191 / 191 | 191 / 191 | 189 / 191 | 0 |

合計2,508観測中2,506件が正常。正常観測のMN1・W1・D1・H4・H1分析とM1履歴によるOHLC照合はすべて成功した。
観測遅延は0秒2,502件、30秒4件、360秒2件。60秒超過の2件は分析せず、失敗記録を保持している。
既存インポーターで独立した検証DBへ保存し、DBからの再検証は12ケースとも `OK`。
収集状態は11ケースが `READY`、GBPJPY・2024年が `PARTIAL` であり、再検証 `OK` は欠測がないという意味ではない。

### GBPJPY・2024年の週明け遅延

| 観測対象時刻 | 最初のティック時刻 | 遅延 | 記録状態 | 次の観測 |
| --- | --- | ---: | --- | --- |
| 2024-01-08 00:00 | 同日00:06 | 360秒 | `TARGET_MISSED` | 01:00は正常 |
| 2024-01-15 00:00 | 同日00:06 | 360秒 | `TARGET_MISSED` | 01:00は正常 |

いずれも月曜日で、今回の1分足OHLCテストにおける市場データ上の遅延である。実行PCの処理待ち時間とは区別する。
後の価格で00:00の観測を埋めず、許容遅延も緩めない。通年収集時は従来のGAP記録と採用ルールV2を適用する。

### 遡及範囲の解釈と次の作業

今回のテスターではH1の履歴先頭は3ペアとも2010-01-04、MN1は2010-01-01だった。
2021年初のMN1履歴は133本で分析が成功したが、この履歴先頭を収集可能な最古日時とはみなさない。
過去の各時点で上位足境界・必要価格履歴・M1照合が成立することを確認する必要がある。
Wave数を増やさず、当時の時刻を1確定足ずつ進める現在の方式で、2021年初の収集まで確認できた。

次は既存の2025〜2026年に隣接する **2024年通年を同じ3ペアで収集・追跡・再集計** し、2023→2022→2021年へ拡張する。
年境界で波動追跡が分断されないよう、連続収集または重複期間の照合を行い、欠測・完了確認時刻・期間末の打ち切りも保持する。
今回の短期DBは収集可否の検証用とし、従来の315波動の集計へ直接混在させない。

証跡は `output/elliot-year-start-readiness-2021-2024/` に保存した。
`plan.json` と年別 `.set` が実行条件、`tester-log-evidence.json` がテスターログ照合、
`readiness.sqlite` が全観測、`results.json` とペア・年別監査JSONが再検証明細、`summary.json` が件数・遅延・復帰確認である。

## 2024年通年の3ペア拡張（2026-12-06）

USDJPY・EURUSD・GBPJPYのH1を2024年へ拡張した。
年境界で追跡を分断しないため、観測期間を2024-01-01以上、2026-10-01未満の33か月とし、
2025-01-01以降の既存21か月と重なる期間を再収集した。時刻はサーバー時刻である。
既存DBを上書きせず、3ペア別の新規DBへ保存する。

### 実行条件と2024年の観測

- `ElliotAsOfProbe` v1.10、H1、1分足OHLC、Wave数5、`probeMaxBars=200000`、許容遅延60秒。
- テスター期間は2011-01-01〜2026-10-01。EAの観測開始だけを2024-01-01へ変更し、MN1の準備期間を確保した。
- 分析バージョン・分析ハッシュ・実行バイナリは直前の年初収集可否検証と同一。
- 採用ルールは `FIRST_GAP_FREE_COMPLETION_V2`。初回完了までに欠測を含む波動、初見ですでに完了していた波動、波番号変更候補などを従来どおり除外する。
- 2024年の正式集計は終点と初回完了確認がともに2024年のもの。終点だけが2024年で完了確認が翌年のものは持ち越しとして別記する。
- 追跡の打ち切りは2026-09-30 23:00で統一する。2024年末時点だけの知識による集計ではなく、後続期間まで追跡した標本からの年別抽出である。

| ペア | 33か月の観測数 | 2024年の観測数 | 2024年の分析成功 | 許容遅延超過 |
| --- | ---: | ---: | ---: | ---: |
| USDJPY | 17,112 | 6,240 | 6,239 | 1 |
| EURUSD | 17,112 | 6,240 | 6,239 | 1 |
| GBPJPY | 17,112 | 6,240 | 6,227 | 13 |
| 合計 | 51,336 | 18,720 | 18,705 | 15 |

この表の分析成功は収集CSVの `source_status=OK` 件数である。
各ペアの2024年初観測では年初の未観測区間を `START_NOT_OBSERVED` として別途記録するため、DB検証の正常件数とは区別する。
2024年の履歴不足・分析失敗は0件。許容遅延超過はすべて `TARGET_MISSED` として保持した。
USDJPY・EURUSDは2月12日00:00の各1件で、遅延はそれぞれ330秒・360秒。
GBPJPYは月曜日11件に加え、12月26日（木）00:00の150秒、12月31日（火）00:00の780秒を含む。
したがって、遅延を一律に週明けだけの現象として扱わない。

2024年の15件の遅延観測は、すべて次のH1観測（01:00）で正常へ復帰した。
年初の未観測区間3件も含めると、2024年のDB検証は18,702正常・18不成立となる。
33か月全体のGAPはUSDJPYが3件、EURUSDが4件、GBPJPYが26件。
3DBとも収集・追跡状態は `PARTIAL` だが、欠測を含む保存内容の再検証はすべて `OK`。
これは欠測のないデータという意味ではなく、記録した欠測と除外を含めて再現できたことを示す。

### 2024年の採用結果

値幅は初回完了時点の起終点価格差を各ペア本来のpip sizeで割った値。JPY換算ではない。

| ペア | 2024年の採用 | 第1波 | 第3波 | 第5波 | 全波の中央値（pips） | 33か月の採用 |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| USDJPY | 59 | 33 | 13 | 13 | 201.90 | 168 |
| EURUSD | 68 | 32 | 23 | 13 | 85.25 | 181 |
| GBPJPY | 61 | 35 | 19 | 7 | 231.90 | 154 |
| 合計 | 188 | 100 | 55 | 33 | — | 503 |

| ペア | 波番号 | 件数 | 中央値 | P25 | P75 | P90 |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| USDJPY | 1 | 33 | 201.90 | 118.30 | 258.70 | 353.04 |
| USDJPY | 3 | 13 | 195.20 | 138.60 | 294.10 | 451.38 |
| USDJPY | 5 | 13 | 242.20 | 115.00 | 308.80 | 482.62 |
| EURUSD | 1 | 32 | 87.55 | 64.38 | 106.05 | 135.91 |
| EURUSD | 3 | 23 | 80.90 | 68.05 | 135.10 | 155.78 |
| EURUSD | 5 | 13 | 84.40 | 69.90 | 97.20 | 126.90 |
| GBPJPY | 1 | 35 | 198.70 | 144.50 | 286.00 | 437.82 |
| GBPJPY | 3 | 19 | 253.10 | 159.95 | 400.60 | 714.30 |
| GBPJPY | 5 | 7 | 259.30 | 206.75 | 363.35 | 746.10 |

分位点は従来と同じ `LINEAR_N_MINUS_ONE`。表の値幅はすべてpipsで、小数第2位表示。
月別の採用件数はUSDJPYが2〜7、EURUSDが3〜9、GBPJPYが3〜8で、3ペアとも12か月すべてに採用例がある。
波番号・方向別、月別、平均・最小最大、所要時間、完了確認までの遅延、波動キーの明細も保存した。
GBPJPYの第5波は7件と少なく、P90などを安定した閾値と解釈しない。

2024年に終点があり2025年以降に初回完了を確認した **採用波動** は、今回の3ペアでは0件。
これは不採用波動も含めた年越し波動が存在しないという意味ではない。
2025年以降の既存期間に終点を持つ新規採用も0件で、追加188件はすべて2024年の正式集計へ入った。
V2の「起点から初回完了までの欠測」を追加照合した結果、2024年の候補からUSDJPY 0件・EURUSD 1件・GBPJPY 6件を追加除外した。
これ以外の初見完了・欠測後完了・波番号変更候補などによる除外も従来どおり適用されている。

### 既存期間との整合と保存先

- 2025-01-01〜2026-10-01の各ペア10,872観測、計32,616観測について、時刻・収集状態・分析ポイント・波動区間などが既存21か月データと一致した。
- 比較では実行ごとに変わるファイル名、ウォームアップ状態・本数、利用可能履歴の本数・先頭時刻などの準備情報を除外した。波動分析結果の比較条件は従来と同じ。
- 既存の採用315波動（USDJPY 109、EURUSD 113、GBPJPY 93）はすべて維持され、キー・波番号・方向・初回完了時刻・初回起終点と値幅が一致した。
- 3DBの全観測再検証、追跡再生、全期間・2024年の集計再検証が `OK`。2024年の採用188件は起終点価格とpip sizeからの値幅再計算も一致した。
- テスターログの入力、期間、モデル、各シリーズ、完了を照合した。EAバイナリと既存のインポーター・追跡・集計・検証コードのハッシュは実行前後で一致した。

保存先は `output/elliot-wave-history-3pairs-20240101-20260930/`。
各ペアの `elliot-wave-history.sqlite` に観測・波動履歴・イベント・波番号変更候補と集計明細を保存した。
各DBのcollection ID・tracking run IDは1、全期間のaggregation IDは1、2024年分は2。
`expansion-results.json` が3ペアの集計・照合結果、`source-2024-audit.json` が2024年の収集状態・遅延明細、
`tester-log-evidence.json` が実行ログ証跡、`experiment.json` が条件・実装ハッシュ・シリーズの対応である。
各ペアの `aggregation-2024-v2-verification.json` に2024年の採用波動と再検証結果を保存した。
再実行用設定は `Scripts/Mstng/Analysis/BacktestPresets/ElliotAsOfProbe.{USDJPY,EURUSD,GBPJPY}.series33months.ini`。

今回の変更は実行設定と検証記録のみで、EA・分析処理・採用ルール・DBスキーマは変更していない。
次に過去へ拡張する場合は2023年を同じ3ペア・条件で収集し、重複期間と既存採用波動を同じ方法で照合する。

## 2023年通年の3ペア拡張と2024年比較（2026-12-06）

USDJPY・EURUSD・GBPJPYのH1観測開始を2023-01-01へ早め、2026-10-01未満までの45か月を連続収集した。
2024年以降の既存33か月を重複期間として照合し、既存DBを上書きしない独立した3DBへ保存する。
観測・終点・完了確認の時刻はすべてMT5サーバー時刻。

### 条件と収集結果

- `ElliotAsOfProbe` v1.10、H1、1分足OHLC、Wave数5、最大取得200,000本、許容遅延60秒。
- MN1履歴準備のためテスター自体は2011-01-01開始。EAの観測範囲は2023-01-01以上2026-10-01未満。
- 分析版は `ELLIOT_MN1_V7`、採用ルールは `FIRST_GAP_FREE_COMPLETION_V2`。分析・追跡・採用コードを変更していない。
- 2023年・2024年とも「初回完了時の終点と初回完了確認が当該年内」の波動を比較する。初回完了時のnative pipsを使う。
- 追跡の打ち切りは2026-09-30 23:00で統一し、年末時点だけの知識による検証とは区別する。

| ペア | 45か月の観測数 | 2023年の観測数 | 2023年の分析成功 | 許容遅延超過 |
| --- | ---: | ---: | ---: | ---: |
| USDJPY | 23,327 | 6,215 | 6,213 | 2 |
| EURUSD | 23,327 | 6,215 | 6,213 | 2 |
| GBPJPY | 23,327 | 6,215 | 6,206 | 9 |
| 合計 | 69,981 | 18,645 | 18,632 | 13 |

3ペアとも収集は `FINISHED`。2023年の履歴不足・分析失敗は0件で、13件の不成立はすべて `TARGET_MISSED`。
各ペアの最初の観測は2023-01-02 01:00で、最初のティック01:04による240秒の遅延を記録し、02:00は正常だった。
1月1日や1月2日00:00を架空のH1観測として追加していない。
初回がすでに遅延失敗のため、インポーターはその失敗理由を保存する。2024年開始時のような成功初回の `START_NOT_OBSERVED` とは記録が異なる。
追跡層では開始日から初回観測直前までの `START_NOT_OBSERVED` も別のGAPイベントとして保持するため、開始境界の欠測を失っているわけではない。

残りの遅延はUSDJPYが4月11日00:00の120秒、EURUSDが4月27日00:00の90秒。
GBPJPYは7月17日840秒、8月7日1,110秒、8月14日240秒、9月25日1,890秒、
11月13日360秒、11月20日900秒、12月11日360秒、12月18日360秒で、すべて00:00の観測だった。
13件とも次のH1観測で正常復帰した。遅延を補間せず、既存ルールのGAPとして追跡・採用判定へ渡す。

### DB保存・追跡・採用結果

全69,981観測のDB検証は69,938正常・43遅延失敗。45か月全体の失敗数はUSDJPY 4・EURUSD 5・GBPJPY 34件。
各ペアの開始境界GAPも保持し、追跡のGAPイベント数はそれぞれ5・6・35件となった。
収集・追跡状態は3DBとも `PARTIAL`、全期間・2023年集計の保存状態は `READY`、再検証結果はすべて `OK`。

| ペア | 波動キー | 区間観測行 | イベント | 波番号変更候補 | 45か月の採用 |
| --- | ---: | ---: | ---: | ---: | ---: |
| USDJPY | 1,200 | 801,820 | 48,235 | 343 | 238 |
| EURUSD | 1,291 | 712,203 | 40,391 | 472 | 259 |
| GBPJPY | 1,218 | 718,712 | 47,536 | 228 | 222 |

2023年の採用は計215波動。件数は終点と初回完了確認がともに2023年のものを数える。

| ペア | 2023年の採用 | 第1波 | 第3波 | 第5波 | 全波の値幅中央値（pips） |
| --- | ---: | ---: | ---: | ---: | ---: |
| USDJPY | 70 | 40 | 19 | 11 | 185.80 |
| EURUSD | 77 | 46 | 19 | 12 | 97.40 |
| GBPJPY | 68 | 34 | 23 | 11 | 232.70 |
| 合計 | 215 | 120 | 61 | 34 | — |

2023年の月別採用件数はUSDJPY 3〜9、EURUSD 4〜10、GBPJPY 4〜8で、12か月すべてに採用例がある。
起点から初回完了までのGAP照合によるV2の追加除外はUSDJPY 2・EURUSD 1・GBPJPY 6件。
これは初見完了・欠測後完了・波番号変更候補などによる除外を合わせた総数ではない。
2023年に終点があり2024年以降に初回完了を確認した採用波動は、今回の3ペアでは0件だった。

### 既存期間の一致とEURUSDの年境界1件

2024年以降の各17,112観測、計51,336観測の収集状態・分析結果が旧33か月データと一致した。
従来どおりウォームアップ情報と利用可能履歴の管理項目を比較から外し、分析ポイント・波動区間・価格・波番号・方向などを照合した。
既存503波動（USDJPY 168・EURUSD 181・GBPJPY 154）はすべて維持され、初回完了時刻と初回起終点・値幅も一致した。

既存期間への新規採用はEURUSDの次の1件だけだった。

| 項目 | 内容 |
| --- | --- |
| 波動キー | `H1:DOWN:1:1703761200` |
| 方向・波番号 | DOWN・第1波 |
| 起点 | 2023-12-28 11:00、1.11392 |
| 初回完了時の終点 | 2024-01-02 23:00、1.09371 |
| 初回完了確認 | 2024-01-03 12:00 |
| 初回値幅 | 202.10 pips |
| 旧33か月での判定 | `COMPLETE_AFTER_GAP`（`GAP_BEFORE_FIRST_COMPLETION`） |
| 旧判定のGAP | `START_NOT_OBSERVED`、2024-01-01 00:00以上〜01-02 00:00未満 |
| 今回の判定 | `ADOPTED`。2023年から連続追跡し、この波動の初回完了までにGAPがない |

この波動の分析結果・初回完了時刻・初回値幅は旧DBと同じである。
収集開始を早めたことで開始境界GAPが対象波動から外れ、採用ルールV2の適用結果が変わった。
旧DB・旧2024年集計を保持し、今回の比較には45か月の連続追跡結果を使用する。
EURUSDの2024年採用は68→69、第1波は32→33、全波の中央値は85.25→85.70 pipsとなった。
2024年全体は188→189波動、45か月合計は **既存503＋2023年215＋年境界1＝719波動**。

### 2023年と2024年の比較

以下の2024年値は、45か月の検証済み採用結果から終点・初回完了確認が2024年内の波動を抽出した値。
2023年も同じ追跡範囲・採用条件で抽出し、DBに保存した2023年集計と一致することを確認した。
各中央値はnative pips、増減率は2023年から2024年への変化。件数は独立した取引数ではない。

| ペア | 波 | 2023年件数 | 2023年中央値 | 2024年件数 | 2024年中央値 | 中央値増減 |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| USDJPY | 1 | 40 | 183.90 | 33 | 201.90 | +9.8% |
| USDJPY | 3 | 19 | 196.00 | 13 | 195.20 | -0.4% |
| USDJPY | 5 | 11 | 148.70 | 13 | 242.20 | +62.9% |
| EURUSD | 1 | 46 | 97.15 | 33 | 88.40 | -9.0% |
| EURUSD | 3 | 19 | 121.70 | 23 | 80.90 | -33.5% |
| EURUSD | 5 | 12 | 69.95 | 13 | 84.40 | +20.7% |
| GBPJPY | 1 | 34 | 194.00 | 35 | 198.70 | +2.4% |
| GBPJPY | 3 | 23 | 258.80 | 19 | 253.10 | -2.2% |
| GBPJPY | 5 | 11 | 215.70 | 7 | 259.30 | +20.2% |

- 第3波はUSDJPY・GBPJPYの全体中央値がほぼ同水準で、EURUSDは121.70→80.90 pipsへ低下した。
  EURUSDはUPも108.40→80.90、DOWNも126.80→81.45と低下しており、方向別でも同じ変化が見られる。
- 第5波の全体中央値は3ペアとも増加したが、UPの中央値はUSDJPY 155.50→132.80、EURUSD 96.00→88.15、GBPJPY 285.25→168.80と低下した。
  DOWNはそれぞれ121.70→308.80、53.55→80.50、142.40→312.60と増加した。上下両方向で値幅が拡大したとは解釈しない。
- 第5波を方向別に分けると3〜8件しかなく、特にGBPJPYの2024年は全体でも7件。
  全体中央値だけで固定閾値を決めず、方向構成と少数例の影響を保持する。
- 第1波はUSDJPYで全体中央値が増加した一方、UPは215.90→219.40、DOWNは166.40→154.05。
  全体の増加率だけでは方向別の変化を説明できない。

年別合計は2023年215件、2024年189件。通貨ペア固有のpipsを混ぜた全体中央値は算出していない。
両年とも12か月だが、月別の採用件数・欠測・方向構成は異なり、上記は採用標本の記述統計である。
将来の値幅や有意な年差を保証する分析ではなく、有意差検定は実施していない。
P25・P75・P90・最小最大・平均・所要時間・完了確認遅延、方向別・月別、採用キーをJSONへ保存した。

### 検証と再現用ファイル

3DBの保存観測・追跡再生・全期間集計・2023年集計の再検証はすべて `OK`。
採用215件の値幅を起終点価格とpip sizeから再計算し、一致を確認した。
年境界の追加1件は旧判定のGAP証跡と初回価格・完了時刻の一致まで照合した。
各テストの期間・入力・モデル・シリーズ・完走ログを確認し、EAバイナリと既存処理のハッシュも実行前後で一致した。

保存先は `output/elliot-wave-history-3pairs-20230101-20260930/`。
各ペアの `elliot-wave-history.sqlite` のcollection ID・tracking run IDは1、全期間のaggregation IDは1、2023年分は2。
`expansion-results.json` に集計と既存期間照合、`source-2023-audit.json` に遅延・復帰明細、
`tester-log-evidence.json` に実行証跡、`experiment.json` に条件・シリーズ・実装ハッシュを保存した。
`year-comparison-2023-2024.json` が年別分布・年境界1件の旧新判定・採用キーの証跡、`year-comparison-table.md` が比較表である。
再実行用設定は `Scripts/Mstng/Analysis/BacktestPresets/ElliotAsOfProbe.{USDJPY,EURUSD,GBPJPY}.series45months.ini`。
今回の追記対象は実行設定と検証記録で、分析ロジック・採用ルール・DBスキーマの変更はない。

## USDJPY・H1の内部i・iii・v試験集計（2026-07〜09、2026-12-06実施）

保存済みポイントから内部のi・iii・vを抽出できた。新しいテスター実行は不要だった。
対象は `output/elliot-wave-history-study/elliot-wave-history.sqlite` のcollection ID 1、
2026-07-01 00:00以上〜2026-10-01 00:00未満の1,584観測。
全件正常、欠測GAP 0、入力DBの実行前後SHA-256は一致した。
時刻は保存されたMT5サーバー時刻表記で、JSTへの変換は行わない。
分析条件は `ELLIOT_MN1_V7`・Wave数5・最大200,000本・H1・`M1_OHLC`。

### 抽出・追跡の試験仕様

実装は `Scripts/Mstng/Analysis/WaveHistory/study_elliot_subwaves.py`、試験ルール名は `H1_INTERNAL_SUBWAVE_PILOT_V1`。
親波動の既存採用ルールV2とは別の試験で、既存の親波動15件の集計・DBスキーマ・MQL5分析処理を変更しない。

- H1の推進波で、親の第1・3・5波に保存された `sub_label` のi・iii・vを対象とする。
  内部ラベルがない親波動について、価格から副次波を推測して追加しない。
  親が未完了でも、内部波の起終点と後続点が条件を満たせば個別に完了を観測できる。
- 値幅は直前の点から当該ラベルの点までの絶対価格差 ÷ 保存されたpip size。
  USDJPYは0.01円＝1 pip。ii・ivの戻りを足さず、親全体の値幅とも混ぜない。
  所要時間は暦時間で、週末を含む。
- 内部ラベル列はi〜iii、またはi〜vを受け入れる。
  起終点が実点かつ確定足にあり、正しい次ラベルの実点が反対方向にできた時点を「完了観測」とする。
  内部列の末尾では次の親区間、親第5波の末尾では対応する修正波の実点も確認する。
  仮点・補正点・当該観測時刻の未確定足の点は完了の根拠にしない。
- 仮の識別キーは `H1:方向:親番号:親起点:sub:内部ラベル:内部起点`。
  配列内のWave位置が変わっても同一キーを維持し、1時間ごとの再観測を件数に加算しない。
  同一の方向・起終点時刻・起終点価格が別キーになった場合は、同一波動候補として両方を除外する。
  起終点も変わるラベル変更の対応付けは未実装であり、完全な同一性判定ではない。
- 初回の完了観測値を固定保存する。直前の有効な未完了観測から連続して完了へ移ったものを試験採用する。
  初出完了、消失後の完了、無効点の後の完了、欠測、同一性が曖昧な候補は理由別に分ける。
  終点と初回完了観測が対象期間内にあることを求める。起点が期間前でも、この2条件で対象になり得る。
- 初回完了の後に完了根拠が失われても、初回値は上書きしない。
  更新・消失・再出現・完了解除を別途記録する。将来変更されない「確定波」を保証するルールではない。

### 件数と参考分布

反復観測を含む抽出行は28,568行。実点等の基本条件を満たす行27,016、
仮点・補正点を含む行1,542、方向不一致10行だった。
これらは観測行数であり、波動件数ではない。
親第7波のi・iii各398行（計796行）は対象外として別記録した。

識別キーは59件。うち初回完了観測あり37件、期間内に完了したことを観測できなかったもの22件。
初回完了ありの37件中15件は終点が対象期間より前で、期間内の参考候補は22件となった。
22件からラベル変更候補2組・4件をすべて除外した参考集計は18件。
この18件にも初出完了13件、消失後完了1件、無効点後完了1件を含み、連続追跡による試験採用3件とは区別する。

| 内部波 | ラベル変更候補除外後の参考件数 | 平均pips | 中央値pips | 最小〜最大pips | 連続追跡で試験採用 |
| --- | ---: | ---: | ---: | ---: | ---: |
| i | 14 | 158.52 | 124.60 | 42.80〜566.00 | 0 |
| iii | 3 | 118.33 | 131.70 | 64.70〜158.60 | 2 |
| v | 1 | 96.30 | 96.30 | 96.30〜96.30 | 1 |
| 合計 | 18 | — | — | — | 3 |

参考集計は初出完了などを含む記述用の値であり、未完了時点から利用可能だった値幅分布とは扱わない。
特にiの連続追跡採用0件は、iの値動きが存在しなかったという意味ではない。
内部ラベルが後から付与されるため、初めてiとして保存された時点ですでに反転点が存在する例が多い。
親波動の採用とは独立に抽出しているため、親の15件と件数を足したり、その内訳として扱ったりしない。

### 元ポイントとの照合例

| 区分 | 親・内部波 | 起点（サーバー時刻、価格） | 終点（サーバー時刻、価格） | 初回完了観測 | pips |
| --- | --- | --- | --- | --- | ---: |
| 参考・初出完了 | 第1波・i・DOWN | 07-08 18:00、162.710 | 07-10 18:00、161.277 | 07-16 22:00 | 143.3 |
| 試験採用 | 第3波・iii・UP | 07-22 10:00、162.669 | 07-23 17:00、163.986 | 07-24 22:00 | 131.7 |
| 試験採用 | 第3波・v・UP | 08-27 18:00、159.239 | 08-28 20:00、160.202 | 09-01 04:00 | 96.3 |
| 試験採用 | 第3波・iii・UP | 09-16 21:00、154.826 | 09-16 23:00、156.412 | 09-17 20:00 | 158.6 |

年はすべて2026年。試験採用3件にはそれぞれ6回・1回・2回の完了解除があった。
全9回とも解除前後の起終点時刻・価格・値幅は同じで、後続点が完了条件を満たすかが変化していた。
そのため、3件を最終確定波とは呼ばず「連続追跡できた初回完了観測」として保存している。

ラベル変更候補は次の2組で、自動統合せず4キーとも試験採用・上表の参考集計から除いた。

- 07-28 13:00〜07-29 07:00、163.948→163.277、67.1 pips：親第1波のiiiとi。
- 07-29 19:00〜07-30 03:00、163.905→163.209、69.6 pips：親第1波のvとiii。

### 検証・保存先・再実行

単体テスト13件成功。保存済み1,584観測と抽出28,568行を照合し、対象ポイントの欠落・重複がないこと、
元ポイント参照77,589件の一致、全行のDecimalによるpips再計算、完了根拠20,453行、
初回完了37件の元観測一致を確認した。各集計のi・iii・v別件数・平均・中央値も別計算で一致した。
MQL5の変更はないため、MetaEditorでのコンパイル対象はない。

保存先は `output/elliot-subwave-study-USDJPY-H1-20260701-20260930/`。

- `observations.jsonl`：各観測の抽出行、元DB observation ID・payload hash・ポイント行番号。
- `result.json`：識別キー別の初回完了・最新状態・除外理由・イベント・集計。
  `adopted_summary` は連続追跡3件、`observed_completion_reference_summary` は変更候補を含む22件、
  `identity_filtered_reference_summary` は変更候補を除いた18件。いずれも同じ候補群に由来し、件数を合算しない。
- `audit.json`：元DB照合件数、独立再計算、4実例、完了解除9回の証跡と成果物ハッシュ。
- `source-file-integrity.json`：入力DBの実行前後ハッシュ一致。

再実行は空の出力先を指定する。`audit.json` とDB前後ハッシュは今回の独立検証で別途作成したもので、
次のコマンドは抽出明細と `result.json` を生成する。

```powershell
python -X utf8 -B Scripts/Mstng/Analysis/WaveHistory/study_elliot_subwaves.py --database output/elliot-wave-history-study/elliot-wave-history.sqlite --collection-id 1 --policy H1_INTERNAL_SUBWAVE_PILOT_V1 --output output/elliot-subwave-study-repeat
python -X utf8 -B -m unittest discover -s Scripts/Mstng/Analysis -p test_study_elliot_subwaves.py
```

次の判断点は、後からラベルが付いた副次波をどの統計に採用するかである。
まず「初出完了を含む過去形状の参考分布」と「未完了から追跡した初回完了」を別集計として維持する。
母数拡大の前に、今回のラベル変更2組と後続点による完了解除を踏まえて同一性・完了ルールを固める。

## 内部波ラベル変更2組の照合（2026-12-06）

対象は上記USDJPY・H1・2026年7〜9月の試験集計で除外した2組・4キー。
入力DBと試験集計JSONのハッシュが前回検証時と一致することを確認し、
1,584観測を読み直して、対象キーの延べ2,178行・元ポイント参照6,505件を照合した。
保存DBへの書き込み、採用ルール変更、再集計は行っていない。

### 確認結果：親起点の切替に伴うラベルの往復

2組とも同じDOWNの価格区間が、異なる起点を持つ親第1波の内部に置かれていた。
長い親の起点は2026-07-23 17:00・163.986、短い親の起点は07-28 13:00・163.948。
単に配列内のWave位置が変わったのではなく、親の起点と内部ラベル列が変わっていた。

| 同じ価格区間 | 値幅 | 長い親でのラベル | 短い親でのラベル |
| --- | ---: | --- | --- |
| 07-28 13:00・163.948 → 07-29 07:00・163.277 | 67.1 pips | iii | i |
| 07-29 19:00・163.905 → 07-30 03:00・163.209 | 69.6 pips | v | iii |

年はすべて2026年、時刻はMT5サーバー時刻。短い親は長い親の内部iiの点から始まる。
長い親の `[起点, i, ii, iii, iv, v]` に対し、短い親は `[起点, i, ii, iii]`。
長い親の末尾4点と短い親の4点について、時刻・価格・山谷・仮点・補正点フラグが完全一致した。
観測512対509、および初回完了後の518対521の2箇所で直接照合した。

| 観測時刻 | 観測ID | 親起点 | 67.1 pips区間 | 69.6 pips区間 |
| --- | ---: | --- | --- | --- |
| 07-30 03:00 | 508 | 07-23 17:00 | iii | この時点のvはまだ67.7 pips、終点07-29 22:00・163.228 |
| 07-30 04:00 | 509 | 07-28 13:00 | i | iii・未完了 |
| 07-30 07:00 | 512 | 07-23 17:00 | iii | v・未完了 |
| 07-30 13:00 | 518 | 07-23 17:00 | iii | v・初回完了観測 |
| 07-30 16:00 | 521 | 07-28 13:00 | i | iii・このキーでの初回完了観測 |
| 07-30 17:00 | 522 | 07-23 17:00 | iii | v |
| 08-03 03:00〜05:00 | 556〜558 | 07-28 13:00 | i | iii |
| 08-03 06:00 | 559 | 07-23 17:00 | iii | v |

上表以外にも往復がある。短い親の2キーは、07-30 04:00〜06:00、16:00、19:00〜21:00、
07-30 23:00〜07-31 02:00、08-03 03:00〜05:00の5区間・計14観測に現れた。
08-03 06:00以後、調査範囲の最終09-30 23:00まで対象区間は長い親のiii・vとして記録されている。
同一観測で同じ価格区間の両ラベルが共存した例は0件だった。

従って「iii→i」「v→iii」は固定的な一方向の変更ではなく、iii↔i、v↔iiiの往復として扱う。
特に69.6 pipsの**同一終点を持つ区間**は、07-30 04:00にiiiとして初めて現れ、07:00にvとして現れる。
直前のvからは終点の延長も起きているため、03:00→04:00を単なる同一形状のラベル変更とは数えない。

### 初回完了時点を混ぜない

| 区間 | ラベル | 同一価格区間の初出 | そのキーの初回完了観測 | 現行試験での区分 |
| --- | --- | --- | --- | --- |
| 67.1 pips | iii | 07-29 08:00 | 07-29 22:00 | 消失後完了 |
| 67.1 pips | i | 07-30 04:00 | 07-30 04:00 | 初出完了 |
| 69.6 pips | iii | 07-30 04:00 | 07-30 16:00 | 消失後完了 |
| 69.6 pips | v | 07-30 07:00 | 07-30 13:00 | 未完了から連続追跡 |

同じ価格区間でも、そのラベルとして追跡できた経緯は異なる。
キーをまとめることで、消失・初出完了の履歴を消したり、後から得た完了根拠を過去へ移したりしない。
今回の4キーに対する除外、参考18件、連続追跡採用3件は維持する。

### 集計へ反映する際の案

1. 同じ収集条件の中で、銘柄・時間足・方向・起終点時刻・正規化した起終点価格が一致するものを
   「同一価格区間」として関連付ける。pipsや起点だけの一致ではまとめない。
   仮点・補正点の扱いと、完了根拠の有効性も別に保存する。
2. 親キー・内部ラベル・観測時刻は区間の解釈履歴として残す。
   区間の識別と波番号の分類を分け、元の4キーを削除・上書きしない。
3. 値幅だけの参考分布では、照合済みの各価格区間を1件として扱う案が可能。
   波番号別には当面「ラベル変更あり」を別枠にし、i・iii・vへ二重計上しない。
   20件（既存参考18件＋今回の2価格区間）とするのは今後の採用案であり、今回の正式集計値ではない。
4. 波番号を1つに決める必要がある場合は「初回完了観測時のラベル」を固定保存する案を検討する。
   この2区間ならiii・vになる。ただし、最終観測のラベルを過去へ適用する方式と混ぜず、
   初出完了・消失・欠測の除外を別途適用する。未完了からの連続性は自動的に引き継がない。

現行 `Include/Mstng/Elliot/Analysis/ElliotSubwaves.mqh` は、元ポイントに再カウント結果を反映し、
連続区間へi・ii・iii…を再付与する実装であり、上記の親区間変更とラベル付替えに整合する。
保存DBには起点選択前の分岐ログがないため、どの上流の判定条件が起点を切り替えたかまでは断定しない。

照合明細は `output/elliot-subwave-study-USDJPY-H1-20260701-20260930/label-change-audit.json` に保存した。
2組の全出現区間・初回完了・ラベル往復、元DBハッシュとpayload hash、代表27観測の親区間とポイントを含む。
入力DBの実行前後ハッシュは一致し、前回の試験集計成果物も変更していない。

## 内部波の完了解除9回の照合（2026-12-06）

前節に続き、試験集計の `REOPENED` 9回について解除前後の18観測を元DBから再抽出し、
保存済み抽出結果と全項目が一致することを確認した。対象は試験採用された親第3波の内部波3件。
入力DBと前回の集計成果物のハッシュは一致し、採用ルール・集計値は変更していない。

### 原因は同一Wave内の後続点がなくなること

9回すべてで、対象の起終点時刻・価格・pips・親キー・内部ラベルは変わらず、起終点は確定足の実点だった。
解除前のWaveには反転を示す後続点があったが、解除後は対象の終点でWaveが終わり、後続点がなくなっていた。
仮点・補正点への置き換わり、対象区間の値幅更新、観測の欠測が直接の原因だった例は0件。

一方、解除後の**同じ観測**には対象の終点と同じ時刻・価格・山谷の点から始まる別Waveがあり、
そこに反対方向の確定足の実点が9回すべてで存在した。
別Waveの起点一致、反対方向、最初の第1波の点、起点より後の時刻、仮点・補正点でないことを照合した。
該当する別Waveは各観測で1つで、推進波2回・修正波7回だった。

| 内部波 | 初回完了時の値幅 | 解除回数 | 解除前の根拠 | 解除後 |
| --- | ---: | ---: | --- | --- |
| iii（終点07-23 17:00） | 131.7 pips | 6 | 同じ親第3波内のiv | 同じWaveには後続点なし。終点起点の別Waveに反転実点あり |
| v（終点08-28 20:00） | 96.3 pips | 1 | 同じWave内の親第4波 | 同上 |
| iii（終点09-16 23:00） | 158.6 pips | 2 | 同じWave内の親第4波 | 同上 |

131.7 pipsの6回は、親第3波の内部列がi〜vからi〜iiiに変わり、別Waveが始まっていた。
別Waveの最初の反転実点は07-24 10:00・163.651で、解除前のivとは異なる点だった。
したがって、元の後続点そのものが別Waveへ移ったと一律には表現しない。
残り3回では、解除前の親第4波の点と別Waveの最初の反転点の時刻・価格・山谷が一致した。

### 解除時刻と現行判定への復帰

年は2026年、MT5サーバー時刻。復帰は今回の既存ルールが再び同一Wave内の完了根拠を得た時刻である。

| 解除時刻 | 観測ID | 内部波・値幅 | 別Waveの種別 | 次の完了観測 |
| --- | ---: | --- | --- | --- |
| 07-27 00:00 | 433 | iii・131.7 | 推進波 | 07-27 16:00 |
| 07-27 18:00 | 451 | iii・131.7 | 修正波 | 07-27 21:00 |
| 07-28 00:00 | 457 | iii・131.7 | 推進波 | 07-28 02:00 |
| 07-28 04:00 | 461 | iii・131.7 | 修正波 | 07-28 08:00 |
| 07-28 09:00 | 466 | iii・131.7 | 修正波 | 07-28 11:00 |
| 07-28 16:00 | 473 | iii・131.7 | 修正波 | 調査期間内はなし |
| 09-01 10:00 | 1067 | v・96.3 | 修正波 | 09-01 13:00 |
| 09-18 00:00 | 1369 | iii・158.6 | 修正波 | 09-18 03:00 |
| 09-18 05:00 | 1374 | iii・158.6 | 修正波 | 09-18 06:00 |

131.7 pipsのキーは09-25 23:00まで記録され、その最終状態は現行判定では未完了。
09-30の最終観測にはこのキーはなく、消失を波動自体の未完了や無効化の証拠とは扱わない。
96.3・158.6 pipsのキーは09-30 23:00にも存在し、現行判定で完了だった。
初回完了以後の観測はそれぞれ1,082・524・220行あり、その範囲で起終点時刻・価格・pipsの変更は0件だった。
この結果は観測済み区間の一致であり、将来の変更がないことを保証するものではない。

### 完了ルールへの対応案

原因箇所は試験用 `study_elliot_subwaves.py` の `extract()` にある完了根拠の参照範囲。
同じWaveの次点を確認し、別Waveを確認する分岐は親第5波・修正波に限定している。
今回は3件とも親第3波なので、その分岐が適用されず `complete=false` になっていた。
これは試験集計の完了判定の範囲の問題であり、この照合でMQL5分析の不具合を確定したわけではない。

- 初回完了値を固定保存する現行方針を維持し、現在の完了根拠の有無と区別する。
- 別Waveを参照する案では、時間足・終点と起点の厳密一致・反対方向・実点・確定足を確認する。
  修正波だけに限定すると今回の推進波2回が残るため、推進波も含めた仕様を定める必要がある。
  候補が複数ある場合や、仮点・補正点・未確定足の場合は自動採用しない。
- 「同一Waveの後続点がない」「別Waveに有効な根拠がある」「起終点が更新された」「観測が欠けた」を
  別の状態・理由として保存する。現在の `REOPENED` をすべて波動のやり直しとは解釈しない。
- 完了状態が数本続くまで待つだけでは、このWave分割による判定の揺れを解決できない。
  まず根拠の参照範囲を明確にし、その後に初出完了を含む採用方針と合わせて再集計する。

この条件なら9回の解除時点すべてに別Waveの有効な反転根拠を提示できた。
ただし、初回完了時刻や採用件数への影響は全観測での再評価が必要で、今回の局所照合から変更値を推定しない。
明細は `output/elliot-subwave-study-USDJPY-H1-20260701-20260930/completion-reopening-audit.json` に保存した。
18観測の元ポイント・親Wave・別Wave・payload hash、初回完了後の状態集計、復帰時刻を含む。

## 初出完了の扱いと次回集計の採用方針（2026-12-06）

値幅分布を調べる目的に合わせ、**過去形状の集計を主集計、未完了から連続追跡できた集計を補助集計**とする。
初出時点ですでに完了していた副次波は主集計へ含めるが、連続追跡できた波動には含めない。
以下は次回実装へ向けた方針であり、現行試験ルールV1・参考18件・試験採用3件はまだ変更していない。

### 初出完了13件の照合

対象は、期間内の参考候補22件からラベル変更候補4キーを除いた18件に含まれる初出完了13件。
すべて内部i波だった。初出時の起終点・後続点は確定足の実点で、保存された値幅の再計算も一致した。
1,584観測のID・payload hashを照合し、初出直前と初出時の26観測を元DBから再抽出して一致を確認した。

| 確認項目 | 結果 |
| --- | --- |
| 初出完了 | 13件、すべてi |
| 直前に同じ追跡キーが存在 | 0件 |
| 直前に同じ起終点を持つ隣接価格区間が存在 | 9件、すべて確定足の実点 |
| 直前に同じ隣接価格区間が見つからない | 4件 |
| 終点から初出完了観測まで | 最小13時間・中央値23時間・最大244時間 |

時間は週末を含む暦時間。13〜244時間はティック遅延ではなく、終点時刻から当該ラベルとして初めて完了を観測するまでの経過時間。
同じ価格区間が直前にもあった9件は、副次波ラベルなしの親区間8件と内部iiの区間1件だった。
内訳には修正波の区間2件も含む。同じ価格区間の存在は、その時点でiとして認識できていたことを意味しない。
残り4件で一致区間がないことも、価格履歴の欠測を意味しない。照合したのは保存された隣接ポイント区間である。

例として、143.3 pipsの区間は07-10 18:00に終点があるが、内部iの初出完了は07-16 22:00。
直前の観測では同じ価格区間の終点に内部iiが付いていた。
98.9 pipsの区間は08-13 20:00が終点で、iとしての初出完了は08-24 00:00だった。
終点時点へ後からラベルを付けて、その時点で利用可能なシグナルだったと扱うことはしない。

### 主集計と補助集計の条件

共通して、H1の親第1・3・5波内に実際に保存されたi・iii・vを対象とし、仮点からラベルを推測して追加しない。
方向、起終点の順序、価格差とpip size、実点・確定足、有効な反転根拠を確認する。
完了根拠は、その観測で参照できる同一Waveまたは条件を満たす別Waveから取得する設計とする。
別Wave参照の条件は前節の照合結果に従い、全観測での実装・再検証を行う。

| 項目 | 主集計：過去形状の値幅 | 補助集計：未完了からの連続追跡 |
| --- | --- | --- |
| 初出完了 | 有効な実点・反転根拠を確認できれば含める | 含めない |
| 消失後・無効点後の初回完了 | 有効な観測で完了を確認できれば含め、経緯を保存 | 連続性を満たさないため含めない |
| それ以前の観測GAP | 有効な完了観測と分けて記録。連続観測とは表現しない | 起点から初回完了までのGAPを除外 |
| 仮点・補正点・未確定足に依存する完了 | 含めない | 含めない |
| 集計する値幅 | 初回の有効な完了観測値を固定 | 連続追跡条件を満たした初回完了観測値を固定 |
| 終点後の認識遅れ | 終点時刻と初回完了観測時刻を両方保存 | 同様に保存し、終点時刻へ認識を遡らせない |
| ラベル変更 | 同一価格区間を関連付け、波番号別には「変更あり」を別枠にする | 連続性・ラベル変更を別々に判定し、自動的に履歴を結合しない |

対象期間は従来どおり、終点と初回完了観測が期間内にあることを条件とする。
終点だけが期間内で、完了確認が翌期間にずれたものを今回の期間へ混入させない。
主集計と補助集計は同じ候補から作るため、件数は合算しない。
親波動全体の値幅統計とも別に保存する。

### 固定値と現在状態を分ける

初回完了の起終点・値幅・観測時刻・当時のラベル・根拠ポイントを固定保存し、その後の状態で上書きしない。
後の値幅更新、ラベル変更、同一Waveの後続点消失、別Waveの反転根拠、観測からの消失を別の履歴として残す。
最終観測まで残ったものだけを選ぶ方式にはせず、今回の3件にもある後続点の参照範囲変更を区別する。

同一性の照合では、同じ収集条件・銘柄・時間足・方向・起終点時刻・起終点価格の一致を使う。
終点延長中の異なる区間を起点だけで結合しない。複数の解釈がある場合は元のキーと観測履歴を保持する。
ラベルは初回完了時の値を記録したうえで、変更が観測された区間を無条件にその波番号の群へ残さない。
「変更あり」の判定に使う観測打切り時刻も保存し、後から得た履歴による分類であることを明示する。

### 次の実装・検証範囲

同じUSDJPY・H1・3か月を使い、別Waveの完了根拠、初出完了を含む主集計、ラベル変更区間の重複防止を実装する。
初回完了時刻が早まる可能性があるため、現在の参考18件へ単に2件を足す方式ではなく全観測を再評価する。
旧V1の成果物を保持し、件数・初回時刻・値幅・ラベル分類・除外理由の差を新しい結果として保存する。
境界の不一致・仮点・補正点・未確定足・候補の複数一致では採用しないことも検証する。

今回の照合明細は `output/elliot-subwave-study-USDJPY-H1-20260701-20260930/first-seen-completion-audit.json`。
13件の初出時ポイント・直前の一致区間・認識までの暦時間・元観測ID・payload hashを保存した。
入力DBと既存試験集計は変更していない。今回の変更は検証記録と採用方針の追記のみ。

## 副次波V2実装と同じ3か月での再集計（2026-12-06）

前節の方針を `study_elliot_subwaves.py` に実装し、USDJPY・H1・2026-07-01以上〜10-01未満の
同じ1,584観測を再評価した。既定の試験ルールは `H1_INTERNAL_SUBWAVE_PILOT_V2`。
`--policy H1_INTERNAL_SUBWAVE_PILOT_V1` で旧ルールも再実行できる。
MQL5の分析処理・EA・親波動の集計・DBスキーマへの変更はない。

### 実装した処理

- `extract()`：親第1・3・5波の内部列の末尾がWave終端で、同じWaveの後続点がない場合に別Waveを確認する。
  別Waveの起点の時刻・価格・山谷が対象終点と一致し、逆方向であることを求める。
  起点と最初の第1波の点が実点・確定足で、時刻・バー順序・方向が正しいことも確認する。
  推進波・修正波を対象とし、境界候補が複数なら選ばず `AMBIGUOUS_OTHER_WAVE` とする。
  同じWaveに後続点が存在する場合はそちらを判定し、その無効判定を別Waveで置き換えない。
- 完了根拠を `INTERNAL`・`NEXT_PARENT_LEG`・`OTHER_WAVE` に分け、別Waveの起点と反転点の元行番号を保存する。
  完了できない理由も記録し、根拠の種類の変化は `COMPLETION_EVIDENCE_CHANGED` として残す。
- `PilotTracker.result()` と `shape_records()`：初回完了値を固定した過去形状の主集計と、
  初出完了・欠測・消失・無効点・同一性変更などを除外する連続追跡の補助集計を出力する。
  複数の別Wave根拠がある状態からの完了も、補助集計では連続追跡と認めない。
- 主集計は、同じ収集条件内の方向・起終点時刻・正規化した価格が一致する初回完了区間を1件にする。
  親キーや内部ラベルが変わった区間は `CHANGED` に分類し、通常のi・iii・v群へ二重計上しない。
  元の追跡キーと初回完了観測を保持し、終点が伸びた異なる区間を自動結合しない。
  同じキーが異なる初回完了区間の同一性候補になる場合は `CROSS_GEOMETRY_IDENTITY` として保留する。
  複数同一キーやpip sizeの矛盾も主集計から除外する。
- 初回ラベルと、観測打切りまでに分かったラベル変更を区別する。
  `classification_cutoff` は今回の最終正常観測2026-09-30 23:00。
  `CHANGED` はこの時点までの履歴を使った分類であり、初回完了時点の予測情報ではない。

### 再集計結果

| 区分 | 主集計：過去形状の区間数 | 値幅中央値（pips） | 補助集計：連続追跡件数 |
| --- | ---: | ---: | ---: |
| i | 14 | 124.60 | 0 |
| iii | 6 | 133.00 | 4 |
| v | 1 | 96.30 | 1 |
| ラベル・親解釈変更あり | 2 | 68.35 | 0 |
| 合計 | 23 | — | 5 |

主集計23区間に対する初回完了の区分は、初出完了14、未完了からの遷移6、消失後2、無効点後1。
未完了からの遷移6件のうち1件はラベル変更があるため、補助集計は5件となる。
主集計と補助集計は合算しない。補助集計のiii中央値は146.45 pips、vは96.30 pips。

旧V1の参考18件と比較すると、照合済みの変更区間2件を各1件で含め、新たに3件の完了を観測して23区間となった。
旧参考値と新主集計は採用定義が異なるため、単純な同条件での件数増加とは解釈しない。
追跡キー59件のうち初回完了を観測できたものは37→45件。同一価格区間でまとめると43区間で、
うち20区間は終点が対象期間外のため除外した。初回完了のなかった残り14キーは主集計の標本に入れない。

| 新たに対象期間内で完了を観測した区間 | 値幅 | 終点 | 初回完了観測 | 扱い |
| --- | ---: | --- | --- | --- |
| 親第3波・iii・UP | 117.6 pips | 08-18 09:00 | 08-24 00:00 | 初出完了。主集計のみ |
| 親第1波・iii・UP | 173.6 pips | 09-10 15:00 | 09-11 16:00 | 連続追跡。両集計 |
| 親第3波・iii・DOWN | 134.3 pips | 09-30 05:00 | 09-30 19:00 | 連続追跡。両集計 |

上表の年は2026年、時刻はMT5サーバー時刻。新規完了8キーの残り5件は対象期間より前に終点があり、
主集計から除外した。旧補助集計の3件は維持され、新規2件を加え5件になった。

### 初回完了時刻と完了解除の比較

旧V1ですでに初回完了があった37件は、値幅の変更0件。
うち32件は初回完了時刻・区分も同じで、次の5件は別Waveの根拠によって確認時刻が早まった。

| 内部波・値幅 | V1の初回完了観測 | V2の初回完了観測 |
| --- | --- | --- |
| iii・67.1 pips（変更あり） | 07-29 22:00 | 07-29 17:00 |
| v・69.6 pips（変更あり） | 07-30 13:00 | 07-30 10:00 |
| iii・131.7 pips | 07-24 22:00 | 07-24 11:00 |
| v・96.3 pips | 09-01 04:00 | 08-31 06:00 |
| iii・158.6 pips | 09-17 20:00 | 09-17 10:00 |

旧V1の完了解除9回は、同じ観測で別Waveの根拠を参照でき、V2ではすべて完了状態を維持した。
全期間の `REOPENED` は9→0回。完了根拠・未完了理由の変化は79イベントとして別途記録した。
観測からの消失418回・再出現373回は旧V1と同じで、Wave一覧からの消失そのものを解消した変更ではない。

### 検証と保存先

単体テスト27件成功。親第1・3・5波、上下方向、別Waveの推進波・修正波を確認した。
境界時刻・価格・山谷・方向・時間足の不一致、仮点・補正点・未確定足、バー順序不正、
複数候補、初出完了、欠測、ラベル変更の重複防止、初回値の固定、期間外除外も検証した。

新コードのV1指定で旧結果を再現し、抽出JSONLはバイト単位で一致。
結果JSONも実装ファイルのハッシュ以外は一致した。
V2の全1,584観測・28,568候補を元DBと照合し、ポイント参照91,337件、Decimalによる値幅、
同一Waveと別Waveの完了条件を別計算で確認した。
抽出区間・価格・基本状態はV1と同じで、変更は完了根拠と集計方針に限られる。
全キーの初回完了が実際の最初の有効観測に一致し、主集計23区間の重複がないこと、
波番号別件数・平均・中央値が独立再計算と一致することも確認した。

保存先は `output/elliot-subwave-study-USDJPY-H1-20260701-20260930-v2/`。

- `v1-replay/`：V1再現の抽出明細・結果。
- `v2/observations.jsonl`：V2の全候補と完了根拠。
- `v2/result.json`：`shape_summary`・`shape_records` が主集計、`tracking_summary` が補助集計。
  互換用の `adopted_summary` は補助集計と同じ。従来の参考集計フィールドは比較用として保持する。
- `comparison-audit.json`：新旧の初回時刻・新規完了・元ポイント照合・旧解除9回の証跡。
- `source-integrity.json`：元DB・旧成果物のハッシュ不変とV1再現結果。

空の出力先へ再実行するコマンドは以下。比較監査JSONは今回別途作成したもので、コマンド単独では生成しない。

```powershell
python -X utf8 -B Scripts/Mstng/Analysis/WaveHistory/study_elliot_subwaves.py --database output/elliot-wave-history-study/elliot-wave-history.sqlite --collection-id 1 --policy H1_INTERNAL_SUBWAVE_PILOT_V2 --output output/elliot-subwave-study-v2-repeat
python -X utf8 -B -m unittest discover -s Scripts/Mstng/Analysis -p test_study_elliot_subwaves.py
```

入力DBと旧V1成果物は変更していない。Pythonの試験集計と文書の変更であり、MetaEditorのコンパイル対象はない。

## USDJPY・H1副次波V2の12か月検証（2026-12-06）

同じ副次波V2のまま、検証期間を2025-10-01以上〜2026-10-01未満の12か月へ拡大した。
入力は `output/elliot-wave-history-USDJPY-20251001-20260930/elliot-wave-history.sqlite` のcollection ID 1。
許容遅延60秒の従来コレクションを使い、300秒診断用のcollection ID 2は使っていない。
分析版・ソースハッシュ・Wave数・最大バー数・H1・M1 OHLCは先の3か月検証と同じ。
ここでのソースハッシュは分析実装の `analysis_hash` を指し、収集期間が違うコレクションのmanifest hashは異なる。
保存データの再集計だけで、MT5の再実行や分析・集計コードの変更は行っていない。

### 観測と集計結果

6,216観測のうち6,215件が正常、1件は2026-02-23 00:00の `TARGET_MISSED`。
入力状態は `PARTIAL` のまま、DB・観測検証は `OK`。失敗観測を補間せずGAP点として残した。
今回は初回完了までの区間がこのGAPに重なる完了キーは0件で、GAPによる補助集計の追加除外も0件だった。
週末を架空の欠測として追加したり、遅延判定を緩和したりしていない。

| 区分 | 主集計：過去形状の区間数 | 値幅中央値（pips） | 補助集計：連続追跡件数 |
| --- | ---: | ---: | ---: |
| i | 45 | 114.00 | 0 |
| iii | 30 | 122.25 | 17 |
| v | 6 | 64.40 | 4 |
| ラベル・親解釈変更あり | 11 | 114.70 | 0 |
| 合計 | 92 | — | 21 |

追跡キーは161件、初回完了あり120件、なし41件。
同一価格区間でまとめた111区間から、終点が期間外の19区間を除き主集計92区間となった。
主集計の初回完了区分は、初出完了53・未完了からの遷移26・消失後11・無効点後2。
遷移26件のうちラベル・親解釈変更がある5件を補助集計から除き、連続追跡は21件。
主集計と補助集計は合算しない。副次波iの補助集計0件は、iが存在しないという意味ではない。

主集計の終点月別件数は2025年10月から順に11・7・6・6・9・8・11・7・4・9・7・7件。
12か月すべてに標本があるが、vは全期間でも6件なので月別に分けると少数になる。
補助集計の同じ月別件数は4・2・1・0・0・2・3・3・1・1・1・3件。
2026年2月の補助集計0件を、1件の遅延GAPの影響と結び付けない。今回GAPによる追加除外はなかった。

### 直近3か月との一致

重複する2026年7〜9月の1,584観測について、元の分析ポイント・親区間と副次波の抽出明細はすべて一致した。
比較から外した元観測の項目は、既存の照合方法と同じウォームアップ状態・バーと履歴準備の管理カウンターのみ。
コレクションごとの観測ID・payload hash・区間IDは比較に使わず、時刻・価格・ラベル・判定内容を照合した。
該当期間の主集計23区間は区間形状・ラベル分類・初回完了時刻・区分・値幅が一致し、補助集計5件のキーも一致した。
追加した2025年10月〜2026年6月の9か月分は主集計69区間・補助集計16件である。

### 長期間で新しく確認した完了解除12回

3か月では完了解除0回だったが、12か月では次の12回を記録した。
前回修正した「同じWaveの後続点がなくても別Waveに有効な反転点がある」9回は、引き続き再発していない。

| 原因 | 回数 | 観測された内容 |
| --- | ---: | --- |
| 許容範囲より長い内部列 | 9 | 2025-10-20の3時点で、i・iii・vの3区間ずつがi〜viiの列に変わった |
| 別Waveの反転点が補正点 | 1 | 2025-10-02 10:00、反転点の `is_correct=true` により不採用 |
| 別Waveの反転点が未確定足 | 1 | 2025-11-10 00:00、反転点の時刻が観測時刻と同じため不採用 |
| 対象区間の終点更新 | 1 | 2026-05-14 22:00、終点が更新され仮点を含む状態になった |

長い内部列として、i〜viiの候補12行とi〜ixの候補4,599行、計4,611観測行があった。
同じ区間の反復記録を含むため、4,611波動という意味ではない。
現行V2はi〜iiiまたはi〜vの列だけを許可するため `INVALID_LABEL_SEQUENCE` として扱う。
これは試験集計の許容範囲外という意味であり、元のエリオット分析データが壊れていると判定したものではない。

i〜viiの対象は同じ親第3波の3キーで、長い列になる前の有効な初回完了値171.6・122.6・202.6 pipsを保持している。
主集計には3件とも含め、初出完了のiを除いたiii・vの2件を補助集計にも含めている。
i〜ixの対象3キーには有効な初回完了がなく、今回の主集計には入らない。
その区間の終点は2025年6月4日・10日・18日で、今回の12か月範囲より前だった。

終点更新の例は、初回完了時149.3 pips（2026-05-14 01:00）から、途中で156.2 pipsとなり、
22:00に仮点を含む74.3 pipsの区間へ変わった。
主集計・補助集計とも初回値149.3 pipsを保持し、最新値で上書きしていない。
この実例からも、集計値を将来不変の確定値や最終形状とは扱わず、初回完了観測値とその後の履歴を分ける。

### 検証記録と次の課題

全6,216観測と101,226候補の対応、ポイント参照319,381件、Decimalによる値幅計算、
完了根拠の実点・確定足・方向、初回完了が最初の有効観測であることを照合した。
主集計92区間の重複がなく、両集計の波番号別件数・平均・中央値が別計算と一致することを確認した。
元DB・直近3か月の成果物は実行前後のSHA-256が一致した。
実装は3か月V2実行時のハッシュと同じで、今回コード変更や再コンパイルはない。

出力先は `output/elliot-subwave-study-USDJPY-H1-20251001-20260930-v2/`。
`result.json`・`observations.jsonl` が集計と全候補、`source-integrity.json` が入力不変の証跡、
`expansion-audit.json` が3か月との照合・月別件数・欠測・長い内部列・完了解除12回の元ポイント明細である。
時刻はすべてMT5サーバー時刻、認識時刻を終点時刻へ遡らせていない。

次は、i〜vii・i〜ixのように列が長い場合でも、その中のi・iii・vを集計対象にできるかを整理する。
ラベルの連続性と親区間の対応を確認し、対応するならルール版を分けて12か月を再評価する。
補正点・未確定足の拒否と初回値の固定は維持する。EURUSD・GBPJPYへの展開は、その仕様をそろえてから進める。

## 長い内部列の採用条件と影響確認（2026-12-06）

12か月検証で見つかったi〜vii・i〜ixの列を元DBのポイントと照合した。
結論は、**列全体の構造を確認したうえで、その中のi・iii・vを個別に判定する**方針とする。
今回の作業は条件整理と設計上の試算で、正式なV2実装・集計成果物は変更していない。

### 長い列が保存される仕組み

`ElliotSubwaves::setSubwaves()` は再カウント後に元ポイントへ戻し、DELETEフラグの連続区間に
`countNon` でi・ii・iii…を付け、末尾の点の親番号を区間へ反映する。
ラベル生成の `StringUtil::toRoman()` は1〜99を扱う実装であり、5を超える番号も生成される。
従って7点・9点という長さだけを理由に保存データ不正とは扱わない。
一方、生成可能な全長を一度に集計へ許可せず、まず実データを照合した3・5・7・9点を対象とする。

| 列 | 親区間の観測数 | 抽出済みi・iii・vの延べ行数 | 対象の追跡キー |
| --- | ---: | ---: | ---: |
| i〜vii | 4 | 12 | 3 |
| i〜ix | 1,533 | 4,599 | 3 |
| 合計 | 1,537 | 4,611 | 6 |

全4,611行で、連続したラベル、親区間への所属、時刻・バーの順序、山谷の交互性を確認した。
対象i・iii・vの起終点と直後の反転点はいずれも確定足の実点で、価格差とpip sizeによる値幅も一致した。
1,537回の親区間は同じ区間の反復観測を含み、独立した1,537波動という意味ではない。

### 採用する条件

1. 親は従来どおりH1の推進波第1・3・5波。元DBの親区間が示す範囲を使う。
2. 内部ラベル列はiから連続した3・5・7・9点とし、抜け・重複・順序違い・空欄を許可しない。
   追加する7・9点列でも、各点の親番号・方向・Wave所属と親区間の対応、時刻・バー順序、山谷の交互性を確認する。
3. 集計対象はi・iii・vのまま。vii・ixを新たな標本として増やさない。
4. 反転根拠はiに対するii、iiiに対するiv、vに対するviを確認する。
   3点・5点列の末尾では、従来どおり次の親区間または条件を満たす別Waveを参照する。
   vの後がviの場合に、存在しない次の親区間を探したり、後続ラベルを飛ばしたりしない。
5. 親起点の安定性、対象区間の起終点の実点性・確定足・方向・値幅、反転点の実点性・確定足を個別に確認する。
   列の後方に仮点があっても、対象区間と必要な反転点が有効なら、その区間を完了観測できる。
6. 期間条件、初回値の固定、GAPの扱い、同一区間の重複防止、ラベル変更の別枠集計はV2を維持する。
   長い列の採用を理由に初出完了を連続追跡へ昇格させない。

実例として、2025-10-20 12:00の7点列のviiは仮点だったが、vの終点149.372とviの反転点151.201は実点だった。
この場合はvの完了を認められる。列末尾のviiを実点にするまで待つ条件は付けない。
逆にvi自体が仮点・補正点・未確定足なら、vの完了根拠には使わない。
11点以上やその他の形式は未検証として記録し、今回の対応に混ぜない。

### 仮の再評価による影響

V2の全6,216観測を読み直し、上記の7・9点列4,611候補だけを個別条件で再判定した。
その結果を既存の追跡・集計処理へ渡した設計上の試算であり、正式な新ルールの実装検証ではない。

| 項目 | 現行V2 | 長い列を許可した試算 |
| --- | ---: | ---: |
| 主集計 | 92区間 | 92区間 |
| 連続追跡の補助集計 | 21件 | 21件 |
| 完了解除 | 12回 | 3回 |

主集計92区間の形状・分類・初回完了時刻・区分・値幅、および補助集計21件のキーは変わらなかった。
7点列のi・iii・vは短い列の時点ですでに初回完了を記録しており、列が延びてもその完了根拠を維持できる。
これにより、列の長さだけが原因だった3キー×3回の計9回の解除がなくなった。

9点列のi・iii・vには201.1・276.5・264.6 pipsの初回完了観測が新たに付くが、
終点は2025年6月4日・10日・18日なので対象期間外として除外する。
標本数が増えないことは対応の効果がないという意味ではなく、長い列を正しく判定した後に期間条件で除外できるようになる。

残る3回は、別Wave反転点の補正点化、反転点の未確定足、対象終点の更新・仮点化である。
これらを長い列の対応に合わせて緩和せず、初回完了値を保持したまま現在の根拠が無効であることを記録する。

### 次の実装範囲

`H1_INTERNAL_SUBWAVE_PILOT_V3` として3・5・7・9点列の検証を分離し、`extract()` の内部反転点選択を対応させる。
V1・V2の実行方法と成果物を維持し、まず同じ12か月を新ルールで再集計する。
7点列の末尾が仮点でも前の有効な区間を採用できること、必要なviが無効ならvを採用しないこと、
ラベルの抜け・重複・親所属違い・11点以上を採用しないことをテストする。
既存3か月の結果と、今回の12か月試算が正式実装でも再現できることを確認してから他通貨へ展開する。

照合・試算明細は `output/elliot-subwave-study-USDJPY-H1-20251001-20260930-v2/long-sequence-design-audit.json`。
`report_type=DESIGN_SIMULATION_NOT_IMPLEMENTED_POLICY` を付け、V2の正式結果と区別して保存した。
元DB・V2の抽出明細・集計結果・分析コードは変更していない。

## 副次波V3実装と12か月の正式検証（2026-12-06）

前節の長い内部列への対応を `H1_INTERNAL_SUBWAVE_PILOT_V3` として実装し、同じUSDJPY・H1の12か月を再評価した。
既定のルールをV3とし、`--policy` ではV1・V2・V3を明示して実行できる。
変更は試験集計用Pythonとテスト・文書のみ。MQL5の分析やEA、親波動集計、元DBは変更していない。

### 実装内容

`sequence_status()` に内部列の検証を分離した。V1・V2は従来の3・5点列のままとし、V3で7・9点列を追加した。
7・9点列は、ラベルの完全な連続性に加え、親区間の点数・起点・所属Wave・親番号・方向・推進波フラグ、
ポイント番号・時刻・バー順序・山谷の交互性を確認する。
不整合は `INVALID_LABEL_SEQUENCE`・`INVALID_PARENT_CONTEXT`・`INVALID_POINT_ORDER` として不採用にする。
11点以上や未対応の点数を自動的に許可しない。

`extract()` はV3の長い列について、iの反転点ii、iiiの反転点iv、vの反転点viを参照する。
集計対象はi・iii・vのままで、vii・ixを新しい標本に加えない。
後方の点の実点性を列全体へ一律に要求せず、対象区間の起終点とその反転点を個別に判定する。
そのためviiが仮点・補正点・未確定足でも、その前の有効な区間を完了観測できる。
必要なviが仮点・補正点・未確定足ならvは完了にしない。
3・5点列の末尾と別Waveの反転判定、主集計・補助集計、初回値固定と重複防止はV2を維持する。

### 正式集計と新旧比較

| 項目 | V2 | V3 |
| --- | ---: | ---: |
| 主集計 | 92区間 | 92区間 |
| 連続追跡の補助集計 | 21件 | 21件 |
| 完了解除 | 12回 | 3回 |
| 初回完了を観測できたキー | 120件 | 123件 |

主集計92区間は分類・元キー・初回完了時刻・区分・値幅などの採用明細が完全一致し、補助集計21件のキーも一致した。
既存120キーの初回完了レコードはそのまま。新たな初回完了3キーは2025年6月に終点があるため、期間外として除外した。
主集計の内訳はi 45・iii 30・v 6・変更あり11、補助集計はi 0・iii 17・v 4を維持する。

長い列による9回の解除がなくなり、残る3回は補正点の反転根拠、未確定足の反転根拠、対象終点の更新によるもの。
これらの無効判定は維持する。元の1件の遅延失敗とGAPもそのままで、許容遅延は60秒のcollection ID 1を使用した。

### 再現・単体テスト・元ポイント照合

- 単体テスト35件成功。上下方向・親第1/3/5波の7点/9点列、viの反転根拠、後方の仮点、
  ラベルの欠落・重複・順序違い、未対応の6/8/11点、親所属・順序不整合、初回値の固定と旧版の不採用を検証した。
- 新コードでV1の3か月とV2の12か月を再実行し、抽出JSONLは旧成果物とバイト単位で一致。
  結果JSONも実装ハッシュ以外は完全一致した。
- V3の3か月再実行はV2の3か月と抽出JSONLがバイト単位で一致し、結果もルール名・実装ハッシュ以外は同じ。
  主集計23区間・補助集計5件を維持した。
- V3の12か月は、前節の設計試算の主集計・補助集計・イベント数・主集計の除外理由と一致した。
- 全6,216観測・101,226候補をV2と比較し、変更は設計対象の4,611行のみ。
  7点列12行・9点列4,599行が有効となり、それ以外の96,615行と失敗観測1件は一致した。
  変更行の起終点と反転点の元DB参照13,833件、隣接性、時刻・方向・実点性・確定足、Decimalによるpipsを照合した。
- 全キーの初回完了が実際の最初の有効観測と一致すること、削除された解除9イベントが設計対象に限られることを確認した。
  入力DB・旧V1/V2成果物・設計試算ファイルのSHA-256は実行前後で一致した。

保存先は `output/elliot-subwave-study-USDJPY-H1-v3-validation/`。
`v1-replay/`・`v2-replay/` が旧版再現、`v3-12months/` が正式12か月結果、`v3-3months/` が3か月の回帰確認。
`verification.json` に再現性・試算一致・入力不変の証跡、`comparison-audit.json` に変更行・元ポイント・初回完了・解除イベントの比較を保存した。

空の出力先へ正式集計を再実行する例は以下。比較監査ファイルは今回別途生成したもので、単独コマンドでは生成しない。

```powershell
python -X utf8 -B Scripts/Mstng/Analysis/WaveHistory/study_elliot_subwaves.py --database output/elliot-wave-history-USDJPY-20251001-20260930/elliot-wave-history.sqlite --collection-id 1 --policy H1_INTERNAL_SUBWAVE_PILOT_V3 --output output/elliot-subwave-study-v3-repeat
python -X utf8 -B -m unittest discover -s Scripts/Mstng/Analysis -p test_study_elliot_subwaves.py
```

次は同じ12か月・V3でEURUSD・GBPJPYへ展開し、銘柄ごとのpip size、長い内部列、欠測と初回完了値を検証する。

## 副次波V3のEURUSD・GBPJPY展開と3ペア比較（2026-12-06）

同じ2025-10-01以上・2026-10-01未満、H1、V3でEURUSD・GBPJPYを追加集計した。
保存済みDBのcollection ID 1を使用し、MT5の再収集は行っていない。
USDJPYと銘柄以外の分析条件、実装・依存ファイルのハッシュ、対象期間が一致することを確認した。
本節の日時は保存されたMT5サーバー時刻で、JSTへ変換していない。

### 主集計・補助集計の比較

主集計は有効な反転を観測した初回の形状を区間単位で集計する。
補助集計は連続して未完了から完了へ変化し、欠測・識別変更などの除外理由がないものに限定する。
補助集計は主集計と重複するため、件数を加算しない。

| ペア | 保存観測 | 正常 / 失敗 | 主集計 | i / iii / v / 変更あり | 補助集計 | 補助 i / iii / v |
| --- | ---: | ---: | ---: | --- | ---: | --- |
| USDJPY | 6,216 | 6,215 / 1 | 92 | 45 / 30 / 6 / 11 | 21 | 0 / 17 / 4 |
| EURUSD | 6,216 | 6,214 / 2 | 97 | 56 / 34 / 2 / 5 | 21 | 0 / 20 / 1 |
| GBPJPY | 6,216 | 6,211 / 5 | 81 | 43 / 26 / 7 / 5 | 17 | 0 / 14 / 3 |

主集計の値幅中央値は以下。JPY換算ではなく各ペア本来のpipsを使用する。
EURUSDのpip sizeは0.0001、USDJPY・GBPJPYは0.01であり、ペアを混ぜた値幅分布にはしない。

| ペア | i | iii | v | 変更あり |
| --- | ---: | ---: | ---: | ---: |
| USDJPY | 114.0 | 122.25 | 64.4 | 114.7 |
| EURUSD | 60.25 | 80.5 | 82.75 | 71.1 |
| GBPJPY | 135.6 | 191.1 | 165.8 | 155.3 |

いずれのペアもiiiの中央値がiより大きい。一方、vは2〜7区間しかなく、波番号間の一般的な大小関係を決めるには標本が少ない。
変更ありは観測終了までのラベル・親区間の解釈を使った分類であり、初回完了時に判別できたことを意味しない。
これらは過去の波動形状の集計で、売買成績や非リペイント性の証明ではない。

### 欠測と除外の確認

EURUSDは2026-01-05・02-23の00:00に計2件、GBPJPYは2025-11-10・11-17・12-22・12-29、
2026-02-23の00:00に計5件の `TARGET_MISSED` がある。失敗を削除・補完せず、それぞれGAPとして保持した。
EURUSDの主集計97区間には、起点から初回完了までにこれらの欠測がある区間はなかった。

GBPJPYの主集計81区間には次の5区間が含まれる。
主集計は初回完了時の有効な形状を採用するため保持し、補助集計ではすべて `GAP_BEFORE_COMPLETION` で除外した。

| 副次波 | 初回値幅（pips） | 初回完了区分 | 初回完了の観測時刻 |
| --- | ---: | --- | --- |
| i | 123.9 | 初回出現時に完了 | 2026-01-02 13:00 |
| iii | 263.0 | 連続観測中に完了へ変化 | 2025-11-11 10:00 |
| i | 145.2 | 初回出現時に完了 | 2026-01-02 04:00 |
| v | 398.3 | 初回出現時に完了 | 2026-03-09 00:00 |
| i | 159.0 | 初回出現時に完了 | 2026-02-23 09:00 |

5件中4件は初回出現時に完了していることでも補助集計の対象外となる。
欠測の条件だけで追加除外される連続追跡候補はiiiの263.0 pips、1件。
形状の分布を利用するときは、この5件を含む主集計であることを区別する。

EURUSDの完了形状115区間は期間外18を除外し97区間となった。
GBPJPYの完了形状101区間は期間外19と `CROSS_GEOMETRY_IDENTITY` 1を除外し81区間となった。
後者の1区間は2026-07-02 15:00の214.608から07-03 05:00の215.447までの上昇83.9 pips。
親第1波のiとして完了した形状に、親第5波のiiiという解釈が関連していた。
そのiiiキー自身の初回完了は07-07 08:00の観測で、終点07-07 03:00・217.211、260.3 pipsへ延びている。
同じキーの異なる初回完了形状を一つにまとめない既存ルールにより83.9 pips側を除外し、元キーと双方の証跡を保持した。

### 長い内部列と完了解除

EURUSDの106,655候補は3点列89,408・5点列17,247で、7点以上はなかった。
GBPJPYの78,143候補は3点列56,462・5点列18,456・7点列3,225。
7点列は3つの親キーに属し、全3,225候補のラベル・親所属・点順序・実点反転を照合して有効な完了観測と確認した。
同じ波動を繰り返し観測した行数であり、3,225個の独立した標本ではない。
両ペアとも未対応の内部列や `INVALID_PARENT_CONTEXT`・`INVALID_POINT_ORDER` は発生しなかった。
GBPJPYの `UNSTABLE_PARENT_ORIGIN` 3,232候補は別途、親起点の仮点・補正点を元データで確認し、完了対象から除外した。

完了解除はEURUSDで1回、GBPJPYで4回。
EURUSDの1回は反転根拠が補正点へ変わったことによる。
GBPJPYでは反転根拠の補正点・未確定足が3回、対象終点の補正を伴う更新が1回だった。
終点更新の例は306.0から313.8 pipsへ変わるが、初回完了値306.0 pipsを保持する。
長い内部列を許可したことによる無効点の採用や、初回値の上書きはなかった。

### 全件照合と成果物

- 追加2ペアの計12,432観測、184,798候補を元DBと照合した。
  元ポイント参照はEURUSD 373,441件・GBPJPY 294,566件、合計668,007件。
  参照回数であり、重複しないポイント数ではない。
- 対象のi・iii・vの抽出漏れ、観測ID・payload hash、起終点・反転点、別Waveの境界一致と一意性、
  Decimalによる銘柄別pips、実点性・確定足・逆方向、7点列の構造を確認した。
- EURUSD 119キー・GBPJPY 105キーの初回完了が、出力履歴の最初の有効完了観測と一致した。
  完了解除後もその値は固定されている。主集計の重複排除・変更分類・異なる形状の関連除外も照合した。
- 主集計・補助集計の全体、波番号別、親番号別、方向別の件数・値幅・経過時間の統計を独立に再計算し、一致を確認した。
- 入力DBと既存USDJPYの結果・観測JSONLのSHA-256は実行前後で一致した。
  今回は集計ロジック・テスト・MQL5を変更していない。

保存先は `output/elliot-subwave-study-3pairs-20251001-20260930-v3/`。
`EURUSD/`・`GBPJPY/` の各フォルダに `result.json`・`observations.jsonl`・`source-integrity.json`・`validation-audit.json` を保存した。
共通フォルダの `comparison.json` が3ペアの比較、`audit_saved_results.py` が元DBとの照合用スクリプト。
監査には月別の主集計件数、欠測5区間、異なる形状の除外例、完了解除の前後も記録した。

次は採用ルールV3を固定したまま、保存済みの2024年・同じ3ペアへ展開する。
年別に副次波i・iii・v・変更ありの件数と分布を比較し、特に標本の少ないvを増やす。

## 副次波V3の2024年展開と期間別比較（2026-12-06）

保存済みの `output/elliot-wave-history-3pairs-20240101-20260930/` にある3ペアのDB、collection ID 1へV3を適用した。
2024-01-01以上・2026-10-01未満の33か月を連続追跡し、終点と初回完了確認がともに2024年内の形状を抽出した。
観測の打ち切りは既存12か月と同じ2026-09-30 23:00。ラベル変更などの分類にはその時点までの観測を使うため、
2024年末時点だけの情報による集計ではない。記載日時はMT5サーバー時刻である。
MT5の再収集、V3のルール変更、MQL5・集計コード・DBの変更は行っていない。

### 2024年の採用結果

| ペア | 2024年の主集計 | i / iii / v / 変更あり | 2024年の補助集計 | 補助 i / iii / v |
| --- | ---: | --- | ---: | --- |
| USDJPY | 80 | 41 / 28 / 10 / 1 | 19 | 0 / 17 / 2 |
| EURUSD | 103 | 55 / 36 / 5 / 7 | 28 | 0 / 23 / 5 |
| GBPJPY | 112 | 54 / 38 / 8 / 12 | 27 | 0 / 23 / 4 |

主集計は合計295区間、連続追跡の補助集計は74件。両者は重複するため加算しない。
33か月全体の主集計はUSDJPY 250・EURUSD 259・GBPJPY 283区間、補助集計は61・68・63件となった。
各年の抽出は初回完了値を使い、終点の更新後の最大値へ差し替えない。

### 既存12か月との値幅比較

比較対象の既存12か月は2025-10-01以上・2026-10-01未満。
値幅は各ペア本来のpipsで、JPY換算ではない。異なるペアのpipsを混ぜた中央値は算出しない。
以下の増減率は「2024年中央値 / 既存12か月中央値 - 1」であり、時系列の騰落率や取引収益率ではない。

| ペア | 副次波 | 2024年件数 | 2024年中央値 | 既存12か月件数 | 既存12か月中央値 | 中央値の差 |
| --- | --- | ---: | ---: | ---: | ---: | ---: |
| USDJPY | i | 41 | 142.50 | 45 | 114.00 | +25.00% |
| USDJPY | iii | 28 | 140.80 | 30 | 122.25 | +15.17% |
| USDJPY | v | 10 | 201.50 | 6 | 64.40 | +212.89% |
| EURUSD | i | 55 | 68.30 | 56 | 60.25 | +13.36% |
| EURUSD | iii | 36 | 75.05 | 34 | 80.50 | -6.77% |
| EURUSD | v | 5 | 52.60 | 2 | 82.75 | -36.44% |
| GBPJPY | i | 54 | 177.65 | 43 | 135.60 | +31.01% |
| GBPJPY | iii | 38 | 224.20 | 26 | 191.10 | +17.32% |
| GBPJPY | v | 8 | 239.55 | 7 | 165.80 | +44.48% |

変更ありの2024年中央値はUSDJPY 59.40・EURUSD 46.50・GBPJPY 179.40 pips。
2024年のvは10・5・8区間に増えたが、方向・親番号まで分けるには依然として少ない。
USDJPYのv中央値は既存期間の約3.13倍で、EURUSDは逆に小さく、期間を一つにまとめた固定閾値を決める段階ではない。
またUSDJPYの2024年はiii中央値がiをわずかに下回り、既存12か月の大小関係が常に成立するわけではない。
これは期間ごとの記述的な比較で、母集団の差や予測能力を統計的に検定したものではない。

### 欠測・境界・除外

2024年の保存観測は各6,240件。DBの正常観測はUSDJPY 6,238・EURUSD 6,238・GBPJPY 6,226件、
失敗は2・2・14件で、いずれも年初の `START_NOT_OBSERVED` 1件を含む。
残りの許容遅延超過は1・1・13件。年初までの未観測区間と最初の失敗観測を区別する既存のGAP表現も維持した。
DB検証の `OK` は欠測がないという意味ではない。

主集計のうち起点から初回完了確認までにGAPを含む区間はUSDJPY 1・EURUSD 0・GBPJPY 6。
すべて補助集計の対象外となる。GBPJPYではiiiの415.9・111.6 pipsの2件が欠測条件だけによる追加除外で、
ほかは初回出現時に完了、無効点後の完了、識別変更などの理由も重なる。
これらを主集計からも除く参考集計では、件数は79・103・106区間となる。
USDJPYのi中央値は142.50→136.30、GBPJPYのiは177.65→180.90、iiiは224.20→215.90 pipsで、v中央値は全ペアとも変わらなかった。
参考集計は欠測の影響を見るためのもので、正式な採用ルールを変更していない。

2024年内に終点・初回完了が揃った形状では、EURUSDの152.4 pips、GBPJPYの92.1 pipsを各1区間、
`CROSS_GEOMETRY_IDENTITY` で除外した。同じ識別キーが異なる初回完了形状に関連するためで、元の関連情報は保持している。

終点が2024年でも初回完了確認が2025年になった次の4区間は、2024年の正式集計へ入れていない。

| ペア | 分類 | 値幅（pips） | 終点 | 初回完了確認 | その他の除外理由 |
| --- | --- | ---: | --- | --- | --- |
| EURUSD | i | 80.5 | 2024-12-31 19:00 | 2025-01-02 12:00 | なし |
| GBPJPY | v | 493.8 | 2024-11-22 12:00 | 2025-05-01 10:00 | なし |
| GBPJPY | 変更あり | 233.8 | 2024-12-02 01:00 | 2025-05-01 10:00 | CROSS_GEOMETRY_IDENTITY |
| GBPJPY | 変更あり | 303.9 | 2024-12-17 02:00 | 2025-01-28 00:00 | なし |

4区間とも初回出現時に完了していた記録。終点の時点で完了を観測できたとはみなさない。
特にGBPJPYの493.8 pipsを2024年のvへ加えると、後から現れた解釈を年内に確認できた標本へ混ぜることになる。
USDJPYの持ち越しは0区間だった。

### 再検証と既存期間の維持

- 全33か月の51,336観測、815,377候補を元DBと照合した。元ポイント参照の照合は合計2,995,398件。
  これらは反復観測・参照を含む件数で、独立した波動数ではない。
- 各ペアのnative pip size、Decimalの値幅、起終点・反転点と別Wave境界の元データ、実点性・確定足・方向を確認した。
  7・9点の内部列、初回完了の固定、GAPの境界と採用除外、異なる形状の関連付けも再検証した。
- 2024年の候補は307,053行。7点列はUSDJPY 1,545・EURUSD 3,984・GBPJPY 5,292行、
  9点列はGBPJPY 15,642行にあり、未対応の点数や内部列構造の不整合は発生しなかった。
- 年別の主・補助集計、および欠測を除いた参考集計の全体・波番号別・親番号別・方向別統計を独立に再計算し、一致を確認した。
- 既存12か月の各6,216観測、計18,648観測・286,024候補は、失敗内容・抽出結果・対象外ラベルの件数が完全一致した。
  3ペアの主集計92・97・81区間、補助集計21・21・17件を維持し、追加・削除は0件。
  主集計の分類・親番号・初回完了時刻・区分・初回値幅も変わらなかった。
- 入力3DB、既存12か月の入力DB・結果JSON・観測JSONLのSHA-256は実行前後で一致した。

成果物は `output/elliot-subwave-study-3pairs-20240101-20260930-v3/` に保存した。
各ペアの `result.json`・`observations.jsonl` は33か月のV3結果、`validation-audit.json` は全件照合、
`year-2024.json` は2024年の明細・月別・方向別集計と持ち越し、`recent-12months.json` は重複期間の再集計、
`overlap-comparison.json` は旧結果との比較、`source-integrity.json` は入力不変の証跡。
共通の `year-comparison.json` に3ペアの期間別比較をまとめた。
再実行用の `run_saved_study.py`、照合用の `audit_saved_results.py`、年別抽出用の `compare_windows.py` も同じ出力先に置いた。

次は保存済みの2023年へ同じ3ペア・V3で拡張し、2023年・2024年・既存12か月の分布を分けて比較する。
期間を増やしても初回完了値・欠測・持ち越し・識別変更の条件は維持する。

## 副次波V3の2023年展開と3期間比較（2026-12-06）

保存済みの `output/elliot-wave-history-3pairs-20230101-20260930/` の3DB、collection ID 1へ同じV3を適用した。
2023-01-01以上・2026-10-01未満の45か月を連続追跡し、終点と初回完了確認がともに2023年内の形状を抽出した。
2024年と既存12か月も同じ45か月結果から再抽出し、前節の結果と照合した。
分類の打ち切りは全期間で2026-09-30 23:00。後から観測されたラベル変更も含むため、各年末時点だけの情報による集計ではない。
日時はMT5サーバー時刻、値幅は各ペア本来のpipsである。
MT5の再収集、V3の採用条件、MQL5・集計ロジック・入力DBの変更は行っていない。

### 2023年の採用結果

| ペア | 2023年の主集計 | i / iii / v / 変更あり | 補助集計 | 補助 i / iii / v |
| --- | ---: | --- | ---: | --- |
| USDJPY | 70 | 38 / 27 / 4 / 1 | 21 | 0 / 17 / 4 |
| EURUSD | 91 | 47 / 32 / 8 / 4 | 30 | 0 / 24 / 6 |
| GBPJPY | 86 | 50 / 33 / 2 / 1 | 27 | 0 / 25 / 2 |

2023年の主集計は合計247区間、補助集計は78件。主・補助集計は重複するため加算しない。
45か月全体では主集計320・352・371区間、補助集計82・98・90件。
主集計の合計1,043区間は既存33か月の792区間、2023年の247区間、後述の持ち越し4区間からなる。
補助集計は既存192件に2023年78件を加えた270件となった。

### 3期間の中央値比較

既存12か月は2025-10-01以上・2026-10-01未満。各セルは「件数 / 値幅中央値（pips）」である。
通貨ペアを混ぜた値幅分布は作らず、2025年1〜9月はこの3期間比較には含めていない。

| ペア | 副次波 | 2023年 | 2024年 | 既存12か月 |
| --- | --- | ---: | ---: | ---: |
| USDJPY | i | 38 / 115.00 | 41 / 142.50 | 45 / 114.00 |
| USDJPY | iii | 27 / 145.60 | 28 / 140.80 | 30 / 122.25 |
| USDJPY | v | 4 / 153.95 | 10 / 201.50 | 6 / 64.40 |
| EURUSD | i | 47 / 74.30 | 55 / 68.30 | 56 / 60.25 |
| EURUSD | iii | 32 / 93.95 | 36 / 75.05 | 34 / 80.50 |
| EURUSD | v | 8 / 90.95 | 5 / 52.60 | 2 / 82.75 |
| GBPJPY | i | 50 / 160.35 | 54 / 177.65 | 43 / 135.60 |
| GBPJPY | iii | 33 / 207.80 | 38 / 224.20 | 26 / 191.10 |
| GBPJPY | v | 2 / 134.55 | 8 / 239.55 | 7 / 165.80 |

2023年の変更ありの中央値はUSDJPY 44.20・EURUSD 113.55・GBPJPY 303.10 pips。
i・iiiは各期間27〜56区間だが、vは2〜10区間しかなく、特にGBPJPYの2023年は2区間である。
USDJPYのvは153.95→201.50→64.40、EURUSDは90.95→52.60→82.75 pipsとなり、単一の値幅基準へまとめる根拠はまだ弱い。
2023年は全ペアでiii中央値がiを上回るが、USDJPYの2024年では逆転する。波番号だけで固定的な大小関係を仮定しない。
この比較は採用標本の記述統計であり、独立した売買成績や将来予測、有意差検定の結果ではない。

### 欠測・除外・年をまたぐ確認

2023年の保存観測は各6,215件。正常はUSDJPY 6,213・EURUSD 6,213・GBPJPY 6,206件、
失敗は2・2・9件で、すべて `TARGET_MISSED`。
最初の2023-01-02 01:00も遅延失敗として保持し、開始日からその直前までの未観測区間も別途GAPとして保持した。
週末や年初に架空の観測を補わず、失敗後の正常観測から追跡を続けている。

主集計の起点から初回完了確認までにGAPがある区間はUSDJPY 0・EURUSD 0・GBPJPY 6。
GBPJPYの内訳はiが171.5・140.4・157.8・134.7 pips、iiiが244.7・134.4 pips。
補助集計では全6区間を除外し、iiiの134.4 pipsだけが欠測条件単独による追加除外だった。
主集計からも6区間を除いた参考集計は80区間となり、i中央値は160.35→163.35、iii中央値は207.80のまま。
vも2区間・134.55 pipsを維持した。正式ルールは変更せず、参考値を別に保存している。

2023年内に終点と初回完了確認が揃った形状では、EURUSDの61.8 pipsを1区間、
`CROSS_GEOMETRY_IDENTITY` で除外した。親第1波のiと親第3波のiiiが同じ形状に関連し、
関連キーの初回完了形状が一致しないためで、識別キーや履歴を統合せず保持する。

次の4区間は終点が2023年でも初回完了確認が2024年であり、2023年・2024年どちらの正式年別集計にも含めない。
45か月全体の形状集計には含み、持ち越し明細として区別する。4区間とも初回出現時に完了していた記録である。

| ペア | 副次波 | 値幅（pips） | 終点 | 初回完了確認 |
| --- | --- | ---: | --- | --- |
| EURUSD | i | 140.4 | 2023-11-21 06:00 | 2024-02-26 16:00 |
| EURUSD | iii | 164.9 | 2023-11-29 03:00 | 2024-02-26 16:00 |
| GBPJPY | iii | 142.5 | 2023-11-13 15:00 | 2024-01-03 19:00 |
| GBPJPY | i | 153.5 | 2023-12-29 13:00 | 2024-01-02 04:00 |

### 旧33か月との境界照合

旧33か月の最初の2024-01-02 00:00は、分析結果自体は正常でも開始日からの未観測により
DB検証で `START_NOT_OBSERVED` となり、副次波抽出を行っていなかった。
今回の45か月では前の観測が存在するため正常となる。
その3観測について旧新の元DBから分析テーブルを直接読み、準備情報だけを除いた内容が完全一致することを確認した。
新たに抽出された候補はUSDJPY 16・EURUSD 5・GBPJPY 19行。分析の変更や新規収集による差ではない。

それ以外の重複観測は各17,111件、計51,333件で、全815,377候補・失敗内容・対象外ラベルの件数が旧結果と一致した。
境界3観測も含む重複期間は計51,336観測である。
既存主集計250・259・283区間は追加・削除・分類変更・初回値変更なし。
既存補助集計61・68・63件もキー・初回完了時刻・区分・値幅・GAP証跡が一致した。
したがって、2024年の主集計80・103・112と補助19・28・27、既存12か月の主集計92・97・81と補助21・21・17も変わらない。

### 全件検証と成果物

- 45か月の全69,981観測・1,103,412候補を元DBと照合した。元ポイント参照は4,055,992件。
  反復観測・参照を含む数であり、独立した標本数ではない。
- 起終点・反転点・別Waveの境界、native pip sizeとDecimalによる値幅、確定足・実点性、
  初回完了値の固定、重複排除・識別変更の除外、GAP境界を再検証した。
- 2023年の候補は287,995行。7点列はUSDJPY 13,860・EURUSD 5,067・GBPJPY 8,058行、
  9点列はEURUSD 9行に存在した。未対応の点数や長い列の構造不整合は発生しなかった。
- 3期間の主・補助集計と欠測除外の参考集計について、件数・値幅・経過時間の全体・波番号別・親番号別・方向別統計を独立に再計算した。
- 入力3DBと旧33か月の入力DB・結果JSON・観測JSONLのSHA-256は実行前後で一致した。
  既存ファイルを上書きせず、新しい出力先へ保存した。

保存先は `output/elliot-subwave-study-3pairs-20230101-20260930-v3/`。
各ペアの `result.json`・`observations.jsonl` が45か月結果、`validation-audit.json` が全件照合、
`window-2023.json`・`window-2024.json`・`window-recent12.json` が期間別の採用明細・月別・方向別・持ち越し・参考集計、
`overlap-comparison.json` が旧33か月との比較と境界観測の証跡、`previous-window-changes.json` が既存2期間の維持確認である。
共通の `year-comparison.json` に3ペア・3期間の比較を保存した。
`run_saved_study.py`・`audit_saved_results.py`・`compare_windows.py` で再集計・照合・期間別比較を再現できる。

次に保存仕様を固める際は、副次波の初回完了形状、観測・変更履歴、採用ルールと期間別集計を分け、
今回の247区間と既存期間の結果、持ち越し4区間をDBから再現できることを確認対象とする。

## 副次波DBの基本設計・初版（2026-12-06）

本節は基本設計。後述の段階1〜3として **専用スキーマ・元観測登録・副次波追跡の保存/再開/検証・採否と期間別集計のDB保存を実装済み**。
USDJPY・H1の3か月分に続き、45か月・3ペアの保存結果と期間別集計を照合済み。
実装済みの `study_elliot_subwaves.py` と、45か月・3ペアのV3検証結果を保存仕様の基準とする。
親波動の第1・第3・第5波と、副次波のi・iii・vは別の識別・判定体系として扱う。

### 1. 保存先と初版の範囲

副次波専用の研究用SQLite `elliot-subwave-history.sqlite` を新設する。
初回の保存先は `output/elliot-subwave-history-study/` を想定し、1DBに複数ペア・複数収集期間を登録できる構成とする。
ただし追跡・集計の入力は必ず一つの収集単位とし、重複する再収集結果を自動結合しない。

既存の `import_elliot_wave_history.connect_database()` はスキーマ版1・application ID・9テーブルの完全一致を要求する。
既存DBへ副次波テーブルを追加すると親波動の取込・検証・集計ツールが接続を拒否するため、初版は独立DBとする。
既存の元観測DBは `mode=ro` と読取トランザクションで参照し、副次波DBだけへ書き込む。
数GB単位の元payloadは複製せず、観測メタデータ・ハッシュ・元points行参照を副次波DBへ保存する。

- 初版の対象はH1、親第1/3/5波の内部i/iii/v、`H1_INTERNAL_SUBWAVE_PILOT_V3`。
- 内部列3/5/7/9点、別Wave反転、初回完了固定、主・補助集計、GAPと識別変更の条件はV3を維持する。
- 年別にDBを分割せず、年をまたぐ履歴を一つの追跡実行に保存し、期間は集計側で指定する。
- MQL5からの直接保存、EA条件変更、他時間足、任意の過去時点への打ち切り変更、差分圧縮は初版の対象外。
- 基本経路は **元DBからV3を再生して保存**。保存済みJSON/JSONLは照合基準として使い、検証せずに内容を採用するインポーターは作らない。

```mermaid
flowchart LR
    A[元観測DB・読取専用] --> B[V3抽出・追跡の再生]
    B --> C[副次波DB・観測とイベント]
    C --> D[初回完了と形状の関連]
    D --> E[期間別の主集計・補助集計]
    E --> F[明細・統計のJSON出力]
    A --> G[元ポイント照合]
    C --> G
```

### 2. 識別・数値・元DBとの結び付け

元DBの登録は、manifestの `source_hash`、cohort、元collection ID、観測の対応を保持する。
対応はsequence順の `(元observation ID, sequence_no, anchor_time, payload_hash)` を正規化したものとし、
そのハッシュを含む `source_binding_hash` で元データとの結び付きを固定する。
絶対パスは識別に含めず、移動先の元DBは利用者が明示し、同じ対応・ハッシュであることを確認する。
別DBへ再取込してIDが変わったものは暗黙に同一視せず、別登録とする。
ファイル全体のSHA-256は実行前後の不変確認に使うが、親波動の集計追加だけでも変化し得るため副次波の論理識別には使わない。

副次波キーは追跡実行内の `timeframe + direction + parent_number + parent_start_time + sub_label + sub_start_time`。
現行キー文字列 `H1:UP:1:...:sub:i:...` も保持する。価格や終点、配列のwave_indexをキーに加えない。
親番号・副次ラベルの変更は別キーとして履歴を保持し、同じ形状に関連してもキーを統合しない。

形状は現行V3と同じ `(direction, start_time, end_time, normalize(start_price), normalize(end_price))`。
銘柄・時間足・cohort・収集単位は追跡実行のscopeで固定する。
現行 `segment_id` の計算に使う元collection IDとscopeを維持し、副次波DB内の新しいIDへ置換しない。
同じ `segment_id` でも異なる追跡実行・集計実行は別レコードにする。

価格・pip size・pipsはDecimalで検証できる **TEXTを正値** とし、元候補の文字列表現もpayloadに残す。
形状キー用にはDecimal正規化値を別途保持する。REALや文字列の辞書順で形状一致を判定しない。
集計の平均・中央値・分位点は現行Pythonの計算方式を維持し、丸めは表示時だけ行う。
時刻はサーバー時刻を表す現行整数値のまま、期間は開始以上・終了未満。初版でJST変換しない。

### 3. 論理テーブル案

SQL名は既存のPython/SQLと同じsnake_caseとする。以下の13テーブルは新DBだけに作成する。
全子テーブルで登録元・追跡実行・集計実行の一致を複合外部キーとUNIQUEで保証する。

| テーブル | 主な保存内容 | 識別・制約 |
| --- | --- | --- |
| `subwave_sources` | source hash、binding hash、元collection ID、cohort、観測期間・予定件数、元schema/application ID、来歴、登録状態 | UNIQUE binding hash。元パスは参考情報 |
| `subwave_source_observations` | 登録元、元observation ID、sequence、anchor/evaluated/closed時刻、元validation状態・理由、payload hash | UNIQUE `(source_id, sequence_no)` と `(source_id, anchor_time)`。失敗観測も保存 |
| `subwave_tracking_runs` | 登録元、V3版、エンジン・依存・保存処理のハッシュ、設定、進捗、処理状態、データ品質 | UNIQUE `(source_id, policy_version, implementation_hash, config_hash)` |
| `subwave_keys` | 追跡実行、副次波キー構成、元キー文字列、最初の一意候補を受理したsequence | UNIQUE `(tracking_run_id, legacy_key)`。曖昧候補だけなら受理sequenceはNULL |
| `subwave_candidate_observations` | 観測ごとの候補、起終点・価格・pips・親内部列、status、完了状態・理由、反転根拠、元points参照、候補JSON/hash | UNIQUE `(tracking_run_id, observation_id, candidate_ordinal)` |
| `subwave_events` | 更新・消失・再出現・完了解除・初回完了・曖昧・根拠変更、元イベントJSON、前後候補参照 | UNIQUE `(tracking_run_id, event_sequence_no)` |
| `subwave_gaps` | 観測失敗・未観測区間、上下端・包含フラグ・理由、検出観測と順番 | UNIQUE `(tracking_run_id, gap_sequence_no)` |
| `subwave_first_completions` | キー別の最初の完了候補、完了区分、完了観測・sequence・anchor・payload hash、元初回値JSON | UNIQUE `(tracking_run_id, key_id)`。確定後は上書きしない |
| `subwave_geometry_links` | 有効候補の形状とキーの対応、最初にその組合せを観測した候補参照 | UNIQUE `(tracking_run_id, geometry_key, key_id)` |
| `subwave_aggregation_runs` | 追跡実行、ルール版・実装hash、期間・打切り・分位点方式・参考集計条件、処理状態、summary JSON | UNIQUE `(tracking_run_id, aggregator_hash, parameters_hash)` |
| `subwave_shape_items` | 集計時点の形状・segment ID、代表初回完了、i/iii/v/CHANGED、親・方向、期間区分、採否と全除外理由 | UNIQUE `(aggregation_run_id, segment_id)` |
| `subwave_shape_members` | 形状と元キーの対応、SOURCE/RELATEDの役割、形状を観測した候補・初回完了参照 | UNIQUE `(shape_item_id, key_id)`。2役割は別フラグで共存可 |
| `subwave_tracking_items` | 全追跡キーの初回完了・最新候補、補助集計の採否・理由、更新/解除/再出現数、GAP参照 | UNIQUE `(aggregation_run_id, key_id)` |

候補ordinalはJSONLの候補配列の0始まり位置とする。同じキーの候補数・キー内ordinalも保存し、複数候補を全件保持する。
元pointsの `row` はpayloadの0始まり行番号であり、MQL5の `point_index` とは別フィールドとして扱う。
起点・終点・反転点・別Wave起点の参照、成立しなかった別Wave候補と理由も候補JSONへ保存する。
候補が不正でも行自体を捨てず、正の値幅や時刻順序の制約は有効候補・完了候補に対して検証する。

`subwave_keys` は曖昧候補だけで出現したキーも格納できるが、V3のstatesに未登録のものを通常の追跡レコードへ補わない。
JSON再出力時は「最初の一意候補を受理したsequence」があるものだけを現行 `records` へ戻し、曖昧候補は観測・イベントに残す。
`subwave_geometry_links` は完了した形状だけでなく、statusがOBSERVEDの全候補から作る。
これにより未完了時に出現した別解釈や、後に終点が伸びたキーとの関連を失わない。

元DBと副次波DBの間にはSQLiteの外部キーを張れないため、元observations/pointsの参照はアプリ側の検証が必須。
副次波DB内の参照は、例えば `(candidate_id, tracking_run_id, key_id, observation_id)` の複合UNIQUE/外部キーで別実行の混入を拒否する。
参照先source/tracking runのIDを必要な子行にも持たせ、主キー単体だけで整合を判断しない。
削除はRESTRICT、上書きによる履歴の置換は行わない。

### 4. 初回値・イベント・最新状態

初回完了区分は `FIRST_SEEN_COMPLETE`・`OBSERVED_TRANSITION`・`AFTER_GAP`・`AFTER_DISAPPEARANCE`・
`AFTER_INVALID_ENDPOINT`・`AFTER_AMBIGUOUS_EVIDENCE` をそのまま保存する。
親波動用のCOMPLETEDなどへ読み替えない。
初回完了後のUPDATEDやREOPENED、新しい反転根拠、完了への復帰は新しい候補・イベントとして追記する。
最大値・最新値で初回値を更新しない。初回値と最新値は別の候補行を参照する。

イベントは現行V3の配列順を保持する。同一観測にUPDATEDとREOPENEDがあってもまとめない。
V3が出していない親波動用のDISCOVEREDや消失理由を推測して追加しない。
V3ではGAPはeventsと別配列なので `subwave_gaps` に保存し、再出力でも別配列を維持する。
開始境界の区間と最初の失敗観測は別記録として保持し、同じ理由というだけで統合しない。
失敗観測をLOSTや価格候補へ置き換えない。

現在の `active` は「最後の成功観測での在否」であり、直近が失敗・曖昧なら最新時点の在否を保証しない。
現行出力の復元ではこの値を保持する。別途UIを作る場合のUNKNOWN判定は今回の保存仕様で暗黙に追加しない。

### 5. 主集計・補助集計と期間区分

形状の採否は `subwave_shape_items`、キー単位の連続追跡の採否は `subwave_tracking_items` に分ける。
キーや初回完了テーブルへ恒久的な `is_adopted` は持たせない。
主集計は初見完了やGAPを含む有効な初回形状も対象、補助集計はOBSERVED_TRANSITIONかつ全除外条件なし。
補助集計は主集計と重複するため合算しない。

集計は一つの完了済み追跡実行を使い、初版の打切りはその実行の末尾に固定する。
`processed_cutoff_sequence` は失敗も含む最後の処理観測、`classification_cutoff` は現行V3の最後の成功観測として両方保存する。
最後が失敗でもGAPを落とさず、classificationの時刻を架空の成功観測へ進めない。
将来任意時点の集計を追加する場合は、そのsequenceまで再生して形状関連・曖昧状態・GAPを再構築する。
最終結果のレコードを時刻だけで切って、将来のラベル変更を過去へ混入させない。

集計parametersには期間、両打切り、採用ルール版、元データbinding、追跡実装hash、
`LINEAR_N_MINUS_ONE`、native pips、欠測除外の参考集計有無を含めて正規化・ハッシュ化する。
主集計の全除外理由、補助集計の全除外理由をJSON配列で残し、一つの優先理由だけに縮約しない。

形状明細の期間区分は次のとおり。区分と採否は別フィールドとし、持ち越しと識別不整合などの理由を同時に保持する。

| 期間区分 | 条件 | 正式集計 |
| --- | --- | --- |
| IN_PERIOD | 初回の終点と初回完了確認がともに期間内 | V3の他の除外理由がなければ採用 |
| CARRYOVER | 初回の終点は期間内、初回完了確認は期間末以降 | 除外し、持ち越し明細に掲載 |
| OUTSIDE_PERIOD | それ以外 | 除外。期間前の終点を後から確認した場合も含む |

未完了キーは形状を捏造せず、tracking明細に `NEVER_COMPLETE` で残す。
初版の明細は打切りまでの全形状・全追跡キーを保持し、期間外を削除しない。
現在の `window-2023.json` などへ出力する際は、IN_PERIODの明細とcarryover一覧をそれぞれ選ぶ。
形状のSOURCEキーとRELATEDキー、同時初回完了キー、親解釈一覧を保存し、CHANGEDとCROSS_GEOMETRY_IDENTITYを再判定できるようにする。

正式summaryは全体、i/iii/v/CHANGED、親番号・ラベル別、方向別を現行どおり生成し、月別も保存する。
GAPを含む形状を除いた参考summaryは別フィールドとし、正式な採用フラグを変更しない。
件数0の統計値はNULL、1件はその値。中央値やpipsをSQLの文字列ソートで計算しない。

### 6. 保存・再開・検証の流れ

1. 元DBを読取専用で開き、既存のcollection検証、FINISHED、H1/cohort、manifestと観測の対応を検証する。
   既知の欠測を含むPARTIALは許可するが、途中収集やハッシュ不一致は許可しない。
2. 新DBのsourceと観測メタデータを登録する。同じ登録なら全項目を照合して再利用し、不一致を上書きしない。
3. 現行 `extract()` と `PilotTracker` を同じ順序で再生し、1観測分の候補・新キー・イベント・GAP・初回完了・形状関連・進捗を一つのトランザクションで保存する。
4. 中断後は先頭からコミット済みsequenceまで再生し、保存行と逐一照合して状態を復元する。その後だけを追記する。
   保存済み末尾の候補だけからstatesや形状関連を推測して再開しない。
5. 全観測の処理・照合後に追跡実行をREADYへ変更する。欠測の有無は `data_quality=READY/PARTIAL` として処理状態から分離する。
6. 集計明細・summary・READYへの更新は一つのトランザクションで確定する。
   同じ条件なら既存結果を全項目照合し、同じIDで返す。条件・実装が変われば別runにする。
7. 検証は副次波DBも読取専用で開き、DBからの復元と元DBからの再生を比較する。保存済みsummaryだけを正解として照合しない。

副次波のスキーマ初版は `user_version=1`、専用application IDは `0x454C5357`（ELSW）を予定する。
専用接続処理で両値・テーブル一覧・外部キー有効化を検査し、既存の親波動用接続処理は変更しない。
原則単一writerとし、再開中の同じrunの進捗が変わった場合は競合として止める。
BUILDING/FAILEDは正式結果として公開せず、失敗の詳細を残す。途中失敗をREADYな旧runへ書き戻さない。
READYな履歴行は不変とし、`INSERT OR REPLACE`・既存値へのUPDATEによる整合取りはしない。

元DBなしでも保存明細と統計の参照・内部整合確認は可能とするが、元pointsまでの完全検証はできない。
検証結果にはINTERNALとSOURCE_REPLAYの範囲を明記し、元DB不在を完全検証OKにしない。
再生コードのハッシュが異なる場合もSOURCE_REPLAYを拒否し、旧結果を暗黙に新ルールへ読み替えない。
バックアップは副次波DBと、参照する元DB・照合に使う実装版を一組として扱う。

主な追加インデックスは候補の `(tracking_run_id, key_id, observation_id)`、イベントの `(tracking_run_id, observation_id, event_sequence_no)`、
形状関連の `(tracking_run_id, geometry_key)`、形状明細の `(aggregation_run_id, period_bucket, disposition, label)`、
tracking明細の `(aggregation_run_id, disposition)` とする。

### 7. 実装順と合格条件

| 段階 | 実装対象 | 合格条件 |
| --- | --- | --- |
| 1 | 専用DDL・接続・元DB参照登録 | 既存DB不変、元観測ID/hash対応一致、別登録元を指す不正参照の拒否、再登録で重複なし |
| 2 | 副次波の観測・イベント・初回完了・形状関連の保存/再開 | USDJPY・3か月の1,584観測を保存し、中断再開と一括実行の履歴一致。初回完了値固定 |
| 3 | 主/補助集計・持ち越し・採否理由の保存 | 同じ3か月V3で主23区間・補助5件、変更あり2区間をDBから再現 |
| 4 | 45か月・3ペアと期間別の再現 | 69,981観測・1,103,412候補、全期間の主1,043・補助270、2023年247・78、2024年295・74、既存12か月270・59が一致 |
| 5 | 元データ照合と異常系 | 元ポイント改変、同じキーの複数候補、別run参照、欠測、途中失敗、処理版不一致を検出し、既存履歴を上書きしない |

数だけでなく採用キー・形状・初回値・初回完了区分/時刻・除外理由・GAPの端点・イベント順序を照合する。
2023年の持ち越し4区間、2024年の持ち越し4区間（1区間は別理由でも除外）、
2024年開始境界で正常化した3観測と40候補も回帰確認の対象とする。
複数ペアの件数を合計して検証しても、pipsの中央値はペア別に保持する。

予定ファイルは `elliot_subwave_history_schema.sql`、`persist_elliot_subwave_history.py`、
`aggregate_elliot_subwave_history.py` と、それぞれの意味のある整合性・再開テスト。
現行 `study_elliot_subwaves.py` は抽出・追跡ルールを引き続き担当し、必要な共通化は保存段階で小さく行う。
ルール変更とDB保存を同時に行わず、まず段階1のスキーマと元観測参照の登録から実装する。

## 副次波DB・段階1の実装と元観測登録検証（2026-12-06）

[elliot_subwave_history_schema.sql](../../Scripts/Mstng/Analysis/WaveHistory/elliot_subwave_history_schema.sql) に専用13テーブル、
[persist_elliot_subwave_history.py](../../Scripts/Mstng/Analysis/WaveHistory/persist_elliot_subwave_history.py) に専用接続・元DB検証・登録・登録検証を実装した。
`application_id=0x454C5357`、`user_version=1` とテーブル一覧を確認し、既存の親波動DBや未対応版を拒否する。
元DBは既存の読取専用接続を使い、既存スキーマ・インポーター・V3分析処理は変更していない。

### 実装範囲

- `read_source()` は一つの読取スナップショット内でSQLite整合性、collectionのFINISHED、manifest、期間・件数、H1/cohort、
  全payloadのhashと保存済みエラー理由を再検証する。欠測を含むPARTIALは保存するが、未完走・不整合・正常なH1観測がない収集は拒否する。
- `register_source()` は検証後に1トランザクションで登録元と全観測参照を保存する。
  中断時は登録元も観測行もロールバックし、次回は登録を最初からやり直す。観測単位での追跡再開は次段階で実装する。
- bindingには元collection ID、cohort、source hash、元observation ID・sequence・時刻・payload hashに加え、
  エラー理由・closed-bar時刻など登録する全メタデータも含める。パスは含めない。
- 同じ元DBの移動・再登録では全項目を照合して既存IDを再利用し、パスヒントも更新しない。
  別DBへ再取込して元observation IDが変わった場合は別bindingとして登録し、既存登録と混ぜない。
  既存bindingの不整合を新しい登録で隠さず、照合失敗として停止する。
- `verify_source()` は元DBを指定しない場合にINTERNAL、明示した元DBの全観測を再検証して比較する場合にSOURCE_REPLAYと表示する。
  現段階のSOURCE_REPLAYは **元観測参照の照合** であり、副次波追跡の再生・検証はまだ実装していない。
- 登録処理が書き込むのは `subwave_sources` と `subwave_source_observations` の2テーブルだけ。
  残り11テーブルは後続段階のために作成し、追跡・集計結果は保存しない。
- DDLには別収集元・別追跡実行の参照を拒否する複合外部キー、候補重複のUNIQUE、初回完了行のUPDATE拒否を設定した。
  反転点の意味的な照合・初回完了や集計の保存処理は後続段階で追加する。

### 検証結果

[test_persist_elliot_subwave_history.py](../../Scripts/Mstng/Analysis/Tests/Persistence/test_persist_elliot_subwave_history.py) の13テストが成功した。
登録・再登録・移動・異なる元ID、PARTIALのエラー保持、元DBなしの内部検証、読取専用接続、メタデータ破損・行欠落、
登録途中のロールバックと再実行、元payload改変・エラー理由改変・未完了・H1以外の拒否、
元DBと出力先の同一ファイル指定・不正スキーマ・未対応版、複合外部キー・候補重複・初回値のUPDATE拒否を確認した。

実データはUSDJPY・H1の2026-07-01以上・2026-10-01未満、
`output/elliot-wave-history-study/elliot-wave-history.sqlite` のcollection ID 1を使用した。

| 項目 | 結果 |
| --- | --- |
| 登録先 | `output/elliot-subwave-history-study/elliot-subwave-history.sqlite` |
| 登録元ID | 1 |
| 初回登録 | 1,584観測、正常1,584・失敗0 |
| 登録処理状態 / データ品質 | READY / READY |
| 再登録 | 追加0・再利用1,584、元登録IDを維持 |
| INTERNAL / SOURCE_REPLAY | 両方OK |
| 副次波追跡・集計の保存行数 | 0（未実装） |

登録前後の元DBのSHA-256は一致した。再登録・検証の前後では登録済み副次波DBもバイト単位で同一だった。
元payloadの価格履歴は副次波DBへコピーしていない。
結果・テーブル件数・ハッシュは `output/elliot-subwave-history-study/registration-stage1-audit.json` に保存した。

再実行例は以下。同じ元データ・登録先なら既存登録を照合・再利用する。

```powershell
python -X utf8 -B Scripts/Mstng/Analysis/WaveHistory/persist_elliot_subwave_history.py register --source output/elliot-wave-history-study/elliot-wave-history.sqlite --collection-id 1 --database output/elliot-subwave-history-study/elliot-subwave-history.sqlite
python -X utf8 -B Scripts/Mstng/Analysis/WaveHistory/persist_elliot_subwave_history.py verify --database output/elliot-subwave-history-study/elliot-subwave-history.sqlite --source-id 1 --source output/elliot-wave-history-study/elliot-wave-history.sqlite
python -X utf8 -B -m unittest discover -s Scripts/Mstng/Analysis -p test_persist_elliot_subwave_history.py
```

次は段階2として、同じ1,584観測から副次波候補・イベント・GAP・初回完了・形状関連を保存する。
1観測単位のトランザクションと中断再開を追加し、V3の観測JSONL・追跡結果と一致することを確認する。

## 副次波DB・段階2の追跡保存と再開検証（2026-12-06）

[persist_elliot_subwave_tracking.py](../../Scripts/Mstng/Analysis/WaveHistory/persist_elliot_subwave_tracking.py) を追加し、
元観測の登録処理から副次波追跡の保存・再開・読取検証を分離した。
既存の `study_elliot_subwaves.extract()` と `PilotTracker` を再利用し、V3の判定・初回値・採用ルールは変更していない。
スキーマの変更・移行は不要で、段階1で登録したsource ID 1をそのまま使用した。

### 保存内容と処理単位

- `persist_tracking()` が処理版・設定・元データbindingで追跡実行を識別し、候補・イベント・GAP・初回完了・形状関連を保存する。
  保存処理・登録処理・エンジン・依存ファイル・スキーマのハッシュを実行情報へ固定する。
- `TrackingStore.save_step()` は1観測分の全候補と、そこから生じた変更を保存する。
  同じキーの複数候補も全件保持し、曖昧候補だけのキーを一意な追跡状態へ置き換えない。
- 初回完了は最初の有効観測を参照し、後の終点更新・再完了で置換しない。
  イベントJSONには元observation ID、テーブル間参照には副次波DB内のIDを使い分ける。
- 形状とキーの関連は有効な未完了候補も含め、最初にその対応を観測した候補を参照する。
  同じキーで終点が変わった場合も、以前の形状との関連を消さない。
- 観測失敗はGAPへ保存し、その観測を理由にLOSTを発生させない。GAPとイベントはV3と同じ別配列として復元する。
- 候補・関連・イベント・初回完了と `last_committed_sequence_no` を同一トランザクションで確定する。
  観測途中の例外ではその観測の書込をロールバックし、最後に確定した観測までを維持する。

### 再開・再実行・検証

`replay()` は保存済みcheckpointまで元DBから再生し、候補JSONと展開列、イベントの順序・前後参照、初回値、GAP、形状関連を全項目照合する。
保存件数と最初の一意候補の受理sequenceも照合し、checkpointより後の余分な保存行も拒否する。
一致した後だけ新しい観測を書き込む。保存値を修正して再生結果へ合わせる処理はない。
`--max-new-observations` で意図的に区切った実行はBUILDINGのままにし、同じコマンドで再開できる。

全観測を確定して照合が完了した場合にREADYへ変更する。既存READYの再実行は照合だけで、追加・上書きを行わない。
元データのPARTIALは処理状態から分けた `data_quality` に残す。
更新前にcheckpointを再確認し、同じrunが他の処理から進められていた場合は書き込まない。

`verify_tracking()` は元DB・副次波DBをともに読取専用で開き、処理版を確認して保存済み部分を再生する。
READYに加えてBUILDING/FAILEDの確定済み部分も検証できるが、それを完了済みの公開結果とはしない。
保存状態 `status` と処理済み件数による `calculated_status` を分離し、末尾まで保存済みでもFAILEDを読取検証だけでREADYへ変更しない。
末尾が失敗観測の場合、処理済みsequenceと最後の成功観測である `classification_cutoff` は別々に維持する。

検証結果に含む `tracking_result` は、保存行との全件照合を通過したV3の再生結果。
その主集計・補助集計は照合用の参考出力であり、まだ集計テーブルへ保存していない。
`subwave_aggregation_runs`・`subwave_shape_items`・`subwave_shape_members`・`subwave_tracking_items` は空のままとする。

### USDJPY・3か月の実データ確認

元DBは段階1と同じ `output/elliot-wave-history-study/elliot-wave-history.sqlite` のcollection ID 1。
登録先 `output/elliot-subwave-history-study/elliot-subwave-history.sqlite` のsource ID 1に対して、tracking run ID 1を作成した。
400観測でいったん区切り、保存済み部分の照合後に残り1,184観測を保存した。

| 保存内容 | 件数 |
| --- | ---: |
| 処理観測 | 1,584 |
| 副次波キー | 59 |
| 候補観測 | 28,568 |
| イベント | 988 |
| GAP | 0 |
| キー別の初回完了 | 45 |
| 形状とキーの対応 | 89 |

保存した候補JSONは既存V3・3か月のJSONLの全28,568候補と一致した。
V3のrecords・events・gaps・形状明細・分類・除外理由・各summaryも再生結果と一致し、主集計23区間・補助集計5件を維持した。
完了済みrunの再実行は追加0・再利用1,584観測で、検証・再実行前後の副次波DBのSHA-256は一致した。
元DB、既存V3結果JSON/JSONL、段階1で登録したsource/観測メタデータも変更されていない。

別の `stage2-uninterrupted.sqlite` に同じ1,584観測を一括保存し、追跡run・キー・候補・イベント・GAP・初回完了・形状関連の全行が、
400観測から再開したDBとIDを含めて一致することを確認した。
実データにはGAPがないため、観測失敗と末尾失敗の保存は単体テストの入力で確認した。

[test_persist_elliot_subwave_tracking.py](../../Scripts/Mstng/Analysis/Tests/Persistence/test_persist_elliot_subwave_tracking.py) の10テストと、
登録13・V3集計35を合わせた58テストが成功した。
中断時のロールバック、再開と一括実行の一致、初回値固定、消失・再出現、曖昧候補からの一意受理、GAP、
保存済み値の破損・余分な行・処理版違いの拒否、FAILEDを読取検証で公開しないことを確認した。

### 実行例と成果物

```powershell
python -X utf8 -B Scripts/Mstng/Analysis/WaveHistory/persist_elliot_subwave_tracking.py track --database output/elliot-subwave-history-study/elliot-subwave-history.sqlite --source-id 1 --source output/elliot-wave-history-study/elliot-wave-history.sqlite
python -X utf8 -B Scripts/Mstng/Analysis/WaveHistory/persist_elliot_subwave_tracking.py verify --database output/elliot-subwave-history-study/elliot-subwave-history.sqlite --tracking-run-id 1 --source output/elliot-wave-history-study/elliot-wave-history.sqlite
```

`track` の `--max-new-observations 400` は新規保存件数の上限。続行時はこの指定を外す。
`--result-json` には新しいファイルを指定でき、保存状態・件数・照合用のV3再生結果を出力する。
既存ファイルは上書きしない。元DBがない場合や保存時の処理版と一致しない場合の追跡検証は受け付けない。

実データ検証の証跡は `output/elliot-subwave-history-study/tracking-stage2-audit.json`、
読取再生結果は `tracking-stage2-result.json`、一括保存の比較用DBは `stage2-uninterrupted.sqlite` に保存した。
MQL5の変更はないためMetaEditorのコンパイル対象はない。
次は段階3として、採用ルール・期間・打切りと、形状/連続追跡の採否明細・集計値をDBへ保存する。

## 副次波DB・段階3の採否と期間別集計の保存（2026-12-06）

[aggregate_elliot_subwave_history.py](../../Scripts/Mstng/Analysis/WaveHistory/aggregate_elliot_subwave_history.py) を追加した。
段階2の追跡保存とは分離し、既存V3の採用条件・統計計算を再利用する。スキーマ変更はない。

### 保存内容と検証範囲

- `rebuild_tracking()` は保存候補から追跡を復元し、候補の展開列・イベント・GAP・初回値・形状関連を全件照合する。
  元観測の登録情報、処理版、全件処理済みのREADY状態も確認する。
- `aggregate()` はさらに元DBからの再生結果との完全一致を必須とする。
  採否明細・形状とキーの対応・集計値・READYへの変更を一つのトランザクションで保存し、途中の失敗では全件戻す。
  同条件の再実行は保存済み全項目を照合して同じIDを返し、修正・重複追加をしない。
- `subwave_shape_items` に主集計の採用・除外と全理由、`subwave_shape_members` にSOURCE/RELATEDの対応、
  `subwave_tracking_items` に連続追跡の採否と未完了キーを保存する。期間外の形状も明細から削除しない。
- `subwave_aggregation_runs` にルール版、期間、処理・分類の両打切り、実装ハッシュ、パラメーター、summaryを保存する。
  summaryには全体・i/iii/v/CHANGED・親番号とラベル・方向・終点月別、全除外理由件数、持ち越し明細を含む。
  GAPを含む採用形状を除いた参考集計は別欄に保存する。
- `verify_aggregation()` は読取専用。元DB指定ありは `SOURCE_REPLAY`、なしは `INTERNAL` と報告する。
  INTERNALは副次波DBの内部整合性の検証であり、元価格ポイントとの一致を保証したという意味ではない。

`--start` 以上、`--end` 未満のサーバー日時を集計期間とする。省略時は元収集期間全体。
初回終点だけが期間内で、完了確認が期間末以降ならCARRYOVERとして除外し、持ち越し明細へ残す。
処理版の初期仕様どおり、**分類の打切りは指定期間末ではなく、完了済み追跡runの末尾**。
例えば7月集計にも9月までに観測したラベル変更の情報が含まれる。7月末時点の売買判断再現には使用しない。
期間ごとの集計は別runとして保存し、初回完了値・追跡履歴は更新しない。

### USDJPY・H1の確認結果

段階2の1,584観測・28,568候補を使い、同じ専用DBのtracking run ID 1から保存した。

| 対象期間（終了は含まない） | 集計ID | 主集計 | 連続追跡の補助集計 | 持ち越し |
| --- | ---: | ---: | ---: | ---: |
| 2026-07-01〜2026-10-01 | 1 | 23 | 5 | 0 |
| 2026-07-01〜2026-08-01 | 2 | 9 | 1 | 0 |

主集計と補助集計は重複するため合算しない。値幅は通貨ペア本来のpips。
各runに形状43件・形状とキーの対応45件・追跡キー59件を保存した。採用数との差は除外明細である。
3か月のrecords・events・gaps・形状・各summaryは、既存V3の結果JSONと全項目一致した。
再実行・両検証モードの前後で専用DBのバイト列は一致し、元DB・既存V3結果・登録と追跡の全テーブルも変更されていない。
SQLiteのintegrity_checkとforeign_key_checkも正常だった。

[test_aggregate_elliot_subwave_history.py](../../Scripts/Mstng/Analysis/Tests/Aggregate/test_aggregate_elliot_subwave_history.py) の8テストを追加し、
V3・登録・追跡保存と合わせて66テストが成功した。
期間境界、持ち越し、初回値の固定、GAPの参考集計、末尾失敗時の両打切り、保存途中の全件取消し、
再実行時の不変性、破損した集計値・明細・対応行・候補の拒否、BUILDING/FAILEDの公開拒否を確認した。

### 実行例と成果物

```powershell
python -X utf8 -B Scripts/Mstng/Analysis/WaveHistory/aggregate_elliot_subwave_history.py aggregate --database output/elliot-subwave-history-study/elliot-subwave-history.sqlite --tracking-run-id 1 --source output/elliot-wave-history-study/elliot-wave-history.sqlite
python -X utf8 -B Scripts/Mstng/Analysis/WaveHistory/aggregate_elliot_subwave_history.py aggregate --database output/elliot-subwave-history-study/elliot-subwave-history.sqlite --tracking-run-id 1 --source output/elliot-wave-history-study/elliot-wave-history.sqlite --start 2026-07-01 --end 2026-08-01
python -X utf8 -B Scripts/Mstng/Analysis/WaveHistory/aggregate_elliot_subwave_history.py verify --database output/elliot-subwave-history-study/elliot-subwave-history.sqlite --aggregation-id 1 --source output/elliot-wave-history-study/elliot-wave-history.sqlite
python -X utf8 -B Scripts/Mstng/Analysis/WaveHistory/aggregate_elliot_subwave_history.py verify --database output/elliot-subwave-history-study/elliot-subwave-history.sqlite --aggregation-id 1
```

`--result-json` は新規ファイルだけに出力でき、採否明細・summary・検証範囲を含む。
実データの証跡は `output/elliot-subwave-history-study/aggregation-stage3-audit.json`、
3か月の結果は `aggregation-stage3-result.json`、7月の結果は `aggregation-stage3-july-result.json` に保存した。
MQL5の変更はないためMetaEditorのコンパイル対象はない。
次は保存対象を45か月・3ペアへ拡張し、既存V3の期間別結果・CHANGED・持ち越しを照合する。

## 副次波DB・45か月と3ペアへの保存拡張（2026-12-06）

元収集DBのUSDJPY・EURUSD・GBPJPYについて、2023-01-01以上・2026-10-01未満を対象に、
登録・追跡保存・採否集計を実行した。保存先は
`output/elliot-subwave-history-3pairs-20230101-20260930/<symbol>/elliot-subwave-history.sqlite`。
通貨ペアごとに別の専用DBを作り、先行したUSDJPY・3か月DBと元収集DBは更新しない。
保存ロジック・V3の採用ルール・スキーマの変更はない。

### 追跡履歴と全期間の照合

| ペア | 観測 | 保存候補 | キー | イベント | GAP | 初回完了 | 形状とキーの対応 |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| USDJPY | 23,327 | 356,601 | 476 | 16,865 | 5 | 354 | 1,198 |
| EURUSD | 23,327 | 351,245 | 522 | 13,663 | 6 | 386 | 1,277 |
| GBPJPY | 23,327 | 395,566 | 552 | 18,973 | 35 | 408 | 1,500 |
| 合計 | 69,981 | 1,103,412 | 1,550 | 49,501 | 46 | 1,148 | 3,975 |

全1,103,412候補のJSONと並び順を既存V3の観測JSONLと照合し、一致を確認した。
初回完了値・records・イベント・GAP・形状明細・分類・除外理由・統計値も既存結果JSONと一致した。
既知の失敗観測はUSDJPY 4・EURUSD 5・GBPJPY 34件で、データ品質は各DBともPARTIAL。
処理完了のREADYとは区別する。GAPにはこの43件に加え、3ペアそれぞれの開始時未観測区間も残る。

| ペア | 全期間の主集計 | 連続追跡の補助集計 | 主集計のCHANGED |
| --- | ---: | ---: | ---: |
| USDJPY | 320 | 82 | 18 |
| EURUSD | 352 | 98 | 17 |
| GBPJPY | 371 | 90 | 26 |
| 合計 | 1,043 | 270 | 61 |

主集計と補助集計は重複し、CHANGEDも主集計の内数。値幅は通貨ペア本来のpipsで、
異なる通貨ペアの値幅を混ぜた分布は作っていない。

### 期間別の採否・持ち越し

各ペアの集計IDは全期間=1、2023年=2、2024年=3、直近12か月=4。
直近12か月は2025-10-01以上・2026-10-01未満で、2025年1〜9月は年別比較の3期間には含めない。

| ペア | 2023年 主/補助 | 2024年 主/補助 | 直近12か月 主/補助 | 2023年 持ち越し | 2024年 持ち越し |
| --- | ---: | ---: | ---: | ---: | ---: |
| USDJPY | 70 / 21 | 80 / 19 | 92 / 21 | 0 | 0 |
| EURUSD | 91 / 30 | 103 / 28 | 97 / 21 | 2 | 1 |
| GBPJPY | 86 / 27 | 112 / 27 | 81 / 17 | 2 | 3 |
| 合計 | 247 / 78 | 295 / 74 | 270 / 59 | 4 | 4 |

既存の `window-2023.json`・`window-2024.json`・`window-recent12.json` と、
期間内の形状/追跡明細、全体・波番号別・親番号別・方向別統計、月別、欠測除外の参考集計、持ち越しを照合した。
各年とも持ち越し4件は正式な年別採用数へ加えず、CARRYOVERとして保存する。
2024年のGBPJPY 233.8 pipsは `CROSS_GEOMETRY_IDENTITY` と `COMPLETION_OUTSIDE_PERIOD` の両方を保存した。

旧window出力は全期間の明細を抽出する方式のため、持ち越し明細の除外理由には期間外理由が含まれていなかった。
DB保存版では期間固有の `COMPLETION_OUTSIDE_PERIOD` を追加する。
照合ではこの明示的な違いだけを除き、キー・形状・ラベル・初回値・完了時刻・その他の除外理由を比較した。
期間内の明細と統計は全項目一致。期間外の明細もDBに残し、初回完了値を書き換えていない。
分類の打切りは全期間の追跡末尾に固定し、各年末時点の売買判断を再現した結果とは区別する。

### 保存後の検証と再実行

3ペア×4期間の12集計を読取専用で再検証した。
各集計の作成時は元DB再生との照合（SOURCE_REPLAY）、保存後は副次波DBからの復元照合（INTERNAL）を行った。
さらに各ペアの全期間集計を再実行し、元DB再生との照合と既存集計IDの再利用を確認した。
全ペアで再実行・読取検証の前後の専用DBのSHA-256が一致し、重複登録・保存値の置換はなかった。

元DB、既存V3の結果JSON・観測JSONL・3期間のwindow JSONも、実行前後でSHA-256が一致した。
集計前後の登録・追跡全テーブルを行単位のハッシュで比較し、不変であることを確認した。
各DBのintegrity_checkはok、foreign_key_checkは違反0件。
保存明細は3DB合計で形状4,396行・形状とキーの対応4,672行・追跡採否6,200行となった。
この数は4期間それぞれの採否を含む延べ行数で、独立した波動数ではない。

成果物は保存先直下の `persistence-audit.json` が3ペア全体の検証記録、各ペア配下の同名ファイルが個別の照合内容・入力ハッシュ・保存件数。
`full-summary.json`・`2023-summary.json`・`2024-summary.json`・`recent12-summary.json` に各期間の集計値・持ち越しを保存した。
`persist_and_validate.py` は登録・再開・全候補照合・期間別保存・再読込・不変性確認の実行手順を再現する。

```powershell
python -X utf8 -B output/elliot-subwave-history-3pairs-20230101-20260930/persist_and_validate.py USDJPY
python -X utf8 -B output/elliot-subwave-history-3pairs-20230101-20260930/persist_and_validate.py EURUSD
python -X utf8 -B output/elliot-subwave-history-3pairs-20230101-20260930/persist_and_validate.py GBPJPY
```

既存の専用DBがあれば保存済み行を照合し、同一の処理版・条件の結果を再利用する。
再実行時に上書きするのは今回の専用出力先の進捗・集計・検証JSONで、元DBや既存V3の結果は変更しない。
今回は既存Python処理の実行と検証記録の追記のみ。MQL5のコンパイル対象はない。

## 2021・2022年追加の69か月収集準備（2026-12-06）

USDJPY・EURUSD・GBPJPYの観測期間を2021-01-01以上・2026-10-01未満へ拡張する設定を作成した。
2021・2022年は年初の短期間だけ収集可否を確認済みで、通年収集はこれから行う。
設定準備後、ユーザー操作で **USDJPYの69か月収集を開始**。完了済み45か月の結果と区別する。

- 収集設定: `Scripts/Mstng/Analysis/BacktestPresets/LongTerm/69Months/ElliotAsOfProbe.<symbol>.series69months.ini`。
- 手動読込用パラメーター: `output/elliot-wave-history-3pairs-20210101-20260930/series69months.set`（UTF-16）。
- 実験条件: 同フォルダーの `experiment.json`。USDJPYを先行し、EURUSD・GBPJPYへ展開する。
- EA: `Analysis\ElliotAsOfProbe`、H1、1分足OHLC、最適化なし、ビジュアルなし。
  テスター期間は上位足履歴準備のため2011-01-01〜2026-10-01を維持する。
- 入力: `probeTime=1609459200`、`probeEndTime=1790812800`、許容遅延60秒、要求本数上限200000、Wave数5。

45か月版との設定差は観測開始日時とレポート名だけであることを全3ペアで確認した。
既存EAバイナリのSHA-256は `f66d1962322f5cab562d945f51bb40b5ff50c618c8f14f1c079447f2d50a5153` と一致する。
分析処理の変更・再コンパイルは行っていない。

今回、画面操作環境は `failed to write kernel assets` / `指定されたパスが見つかりません。 (os error 3)` で初期化できなかった。
再試行・初期化し直し・別の画面操作接続でも復旧せず、自動でのテスター開始操作はできなかった。
その後、検証用端末「OANDA MetaTrader 5-Codex」でユーザーがUSDJPYを開始した。
テスターログの開始期間・全5入力と `elliot-series-USDJPY-1609459200-226154046-` の出力を照合し、意図した収集の開始を確認した。
既存の起動中端末を終了したり、他のチャート設定を変更したりはしていない。

収集後は専用の新規DBへインポートし、次を順に確認する。

1. collectionのFINISHED、収集期間、銘柄、分析ハッシュ、モデル、Wave数、許容遅延を確認する。
2. 2021年・2022年・全期間の観測数、遅延、欠測、分析失敗を分けて記録する。
3. 既存45か月と重なる2023年以降の観測を全件照合し、開始境界で差が出れば理由を個別確認する。
4. 69か月を連続追跡し、副次波の初回完了・更新・消失・再出現・形状関連を専用DBへ保存する。
5. 2021年・2022年を年別集計し、主/補助集計、CHANGED、月別、GAP除外の参考値、持ち越しを保存・照合する。

元DBと既存45か月の集計は保持し、初回完了値を新しい期間の結果で上書きしない。

### USDJPYの69か月収集・元観測DB検証

USDJPYは2021-01-01以上・2026-10-01未満の収集を完了した。
テスターログでH1・1分足OHLC・全5入力・テスト終了を確認した。収集時間は10分30秒。
collectionはFINISHED、最終観測は2026-09-30 23:00、観測数35,783件。
元観測DBの取り込み・読取検証は完了し、正常35,775件、除外8件、品質PARTIALとなった。

| 年 | 観測 | 正常 | DB上の除外 |
| --- | ---: | ---: | ---: |
| 2021 | 6,240 | 6,238 | 2 |
| 2022 | 6,216 | 6,214 | 2 |
| 2023 | 6,215 | 6,213 | 2 |
| 2024 | 6,240 | 6,239 | 1 |
| 2025 | 6,216 | 6,216 | 0 |
| 2026年1〜9月 | 4,656 | 4,655 | 1 |

収集EAの失敗7件はすべてTARGET_MISSEDで、ティック到着が許容60秒を超えていた。
追加期間では2021-07-05 00:00が90秒、2022-06-27 00:00が210秒、2022-08-01 00:00が180秒。
これとは別に、2021-01-04 00:00の最初の観測は分析自体は正常だが、開始日からの未観測により
DB検証でSTART_NOT_OBSERVEDとなり、合計8件を除外した。後の価格で欠測を補わず保持する。

既存45か月と重なる2023年以降の23,327観測を全件照合し、索引・分析ポイント・波動区間・価格・方向・波番号が一致した。
検証状態・除外理由の変化も0件。比較から外したのは実行固有のファイル名と、従来どおりの履歴準備情報だけ。
元の45か月DBのSHA-256は比較前後で一致し、新DBのintegrity_checkはok、foreign_key_checkは違反0件だった。

保存先は `output/elliot-wave-history-3pairs-20210101-20260930/USDJPY/elliot-wave-history.sqlite`。
同フォルダーの `collection-audit.json` に年別件数・失敗理由・重複期間の照合結果、
`collection-verification.json` に読取検証結果を保存した。実行手順は親フォルダーの `process_collection.py`。
副次波の追跡・年別集計は同じ場所の `process_subwaves.py` から実行する。

### USDJPYの副次波保存・2021年と2022年の集計結果

USDJPYの69か月を連続追跡し、全期間・2021年・2022年の3集計を保存して読取再検証した。
処理状態はREADY、データ品質はPARTIAL。初回完了値・採用ルール・Wave数は既存V3のまま。

| 保存内容 | 件数 |
| --- | ---: |
| 副次波キー | 750 |
| 候補観測 | 558,549 |
| イベント | 26,974 |
| GAP | 9 |
| キー別初回完了 | 561 |
| 形状とキーの対応 | 1,928 |

GAPはティック遅延7件、最初の観測のSTART_NOT_OBSERVED、開始日から初回観測直前までの区間を別々に保持した9件。
失敗観測をLOSTへ置き換えたり、後の値で補完したりはしていない。

| 期間 | 集計ID | 主集計 | 補助集計 | 持ち越し | 主集計のi / iii / v / CHANGED |
| --- | ---: | ---: | ---: | ---: | --- |
| 2021-01-01〜2026-10-01未満 | 1 | 503 | 117 | 0 | 270 / 174 / 31 / 28 |
| 2021年 | 2 | 95 | 19 | 5 | 50 / 35 / 3 / 7 |
| 2022年 | 3 | 83 | 16 | 0 | 52 / 24 / 4 / 3 |

主・補助集計は重複するため合算しない。CHANGEDは主集計の内数で、値幅はUSDJPY本来のpips。
2021年・2022年の主集計にはそれぞれGAPを含む形状が2件あり、それらを除く参考集計は別欄に保存した。
分類打切りは69か月追跡の末尾であり、2021年末・2022年末時点の売買判断の再現とはしない。

2021年からの持ち越し5形状は、終点が2021年で初回完了確認が2022年だった。
2021年・2022年の正式年別集計からは除外し、69か月全体では採用した。
全期間の主503は、既存45か月の320、2021年の95、2022年の83、持ち越し5に分かれる。

| 副次波 | 値幅（pips） | 終点 | 初回完了確認 |
| --- | ---: | --- | --- |
| i | 165.0 | 2021-11-24 03:00 | 2022-03-11 03:00 |
| iii | 69.7 | 2021-11-24 21:00 | 2022-03-11 03:00 |
| i | 117.6 | 2021-11-30 18:00 | 2022-02-21 00:00 |
| iii | 121.9 | 2021-12-07 15:00 | 2022-02-21 00:00 |
| i | 99.3 | 2021-12-29 13:00 | 2022-02-21 00:00 |

重複する45か月の全356,601候補を既存V3の観測JSONLと照合し、内容・順序が一致した。
同じ45か月を選択した主320・補助82は、採用キー・形状・ラベル・初回完了区分・完了日時・値幅に追加/削除/変更なし。
全体・波番号別・親番号別・方向別・月別・GAP除外参考集計も一致した。
既存2023年・2024年・直近12か月の集計も同じ条件で一致し、元DBと既存結果ファイルのSHA-256は変化していない。

副次波DBは `output/elliot-subwave-history-3pairs-20210101-20260930/USDJPY/elliot-subwave-history.sqlite`。
同フォルダーの `persistence-audit.json` が保存・再読込・入力不変性の検証、`overlap-full-comparison.json` が重複45か月全体、
`overlap-comparison.json` が既存3期間と候補の照合結果。
`tracking-result.json`、`full-result.json`、`2021-result.json`、`2022-result.json` に明細・集計値を保存した。
保存後の読取検証でDBのSHA-256は不変、integrity_checkはok、foreign_key_checkは違反0件。

USDJPY先行検証終了時点で、69か月の収集・保存・集計まで完了したのはUSDJPYのみだった。
EURUSD・GBPJPYは設定準備済みだが収集未開始だった。画面操作環境が使えないため、検証用MT5で銘柄をEURUSDへ変更し、
他の条件を維持して開始する操作を依頼した。全体の状態は元観測出力先の `experiment.json` と `expansion-results.json` に記録した。

### EURUSD・GBPJPYの69か月拡張

その後、ユーザー操作でEURUSD、続いてGBPJPYを開始した。
テスターログで両ペアのH1・1分足OHLC・期間・全5入力を確認した。
EURUSDの収集は35,783観測・EA失敗12件で完了し、GBPJPYの収集と並行してDB保存を進めた。
系列はEURUSDが `elliot-series-EURUSD-1609459200-233738531-`、GBPJPYが `elliot-series-GBPJPY-1609459200-234647859-`。

EURUSD以降の取り込みでは、実行用 `process_collection.py` でSQLite接続の `cache_size=-262144`（256 MiB）を指定する。
接続内のメモリキャッシュだけを増やし、元インポーター・検証処理・スキーマ・1観測ごとのコミットは変更しない。
journal_mode=delete、synchronous=2は設定前後で同一であることを確認し、実行設定をimport結果・監査JSONへ保存する。
小規模な正常入力で通常設定とキャッシュ変更後の結果・DBバイト列が一致した。証跡は `cache-setting-check.json`。
実データについても全件の再読込・重複期間比較を実施し、キャッシュ設定だけで結果の一致を推定しない。

EURUSDは元観測の取り込み・読み戻し・重複期間の照合、副次波の追跡・3期間の集計・保存後検証まで完了した。
元観測は正常35,770件・除外13件。除外はTARGET_MISSED 12件と、最初の観測のSTART_NOT_OBSERVED 1件。
追加した2021年は6,240観測中4件、2022年は6,216観測中4件を除外した。
既存45か月の23,327観測と351,245副次波候補は一致し、検証状態の変化は0件だった。

| EURUSDの期間 | 主集計 | 補助集計 | 持ち越し | 主集計のi / iii / v / CHANGED | GAPを含む主形状 |
| --- | ---: | ---: | ---: | --- | ---: |
| 69か月全期間 | 519 | 142 | 0 | 291 / 182 / 24 / 22 | 10 |
| 2021年 | 76 | 18 | 0 | 46 / 26 / 1 / 3 | 5 |
| 2022年 | 91 | 26 | 0 | 55 / 30 / 4 / 2 | 3 |

全期間の主519は、既存45か月の352、2021年の76、2022年の91に分かれる。
既存45か月全体・2023年・2024年・直近12か月の採用明細に追加/削除/変更はなく、統計値・月別・GAP除外参考集計も一致した。
集計の読み戻し検証でDBのSHA-256は不変、入力ファイルのSHA-256も不変、integrity_checkはok、外部キー違反は0件だった。
証跡は各69か月出力先の `EURUSD/collection-audit.json` と `EURUSD/persistence-audit.json`。

GBPJPYも35,783観測・EA失敗38件で収集を完了し、専用DBへの取り込みを開始した。
テスターログでは全5入力・H1・1分足OHLC・終了を確認した。収集時間はEURUSDが8分39秒、GBPJPYが42分33秒。
GBPJPYの値はEURUSDのDB処理と並行実行した実測であり、通貨ペア単体の速度比較には使わない。

### 69か月・3ペアの保存と検証完了（2026-12-06）

GBPJPYの取り込み・副次波追跡・全期間/2021年/2022年の集計・読み戻し検証も完了した。
3ペアとも処理は完了し、データ品質は既知の除外観測を保持したPARTIAL。除外を正常へ置き換えたり、後の価格で補完したりしていない。
分析コード・Wave数5・許容遅延60秒・採用ルールV3は変更していない。

| ペア | 元観測 | 正常 | 除外 | 副次波候補観測 | キー | イベント | GAP |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| USDJPY | 35,783 | 35,775 | 8 | 558,549 | 750 | 26,974 | 9 |
| EURUSD | 35,783 | 35,770 | 13 | 494,784 | 765 | 20,732 | 14 |
| GBPJPY | 35,783 | 35,744 | 39 | 576,155 | 843 | 29,200 | 40 |
| 合計 | 107,349 | 107,289 | 60 | 1,629,488 | 2,358 | 76,906 | 63 |

除外60観測はTARGET_MISSED 57件と各ペア最初のSTART_NOT_OBSERVED 1件ずつ。
GAPには開始日から初回観測直前までの未観測区間も各ペア1件ずつ含むため、合計63件になる。
GBPJPYの追加期間は2021年6,240観測中4件、2022年6,216観測中1件を除外した。
2021年の遅延は7月5日・7月19日・9月6日の00:00で各90秒、2022年は6月27日00:00で150秒。
日時はMT5サーバー時刻であり、PCのローカル時刻への変換は行わない。

| ペア | 2021年 主/補助 | 2022年 主/補助 | 全69か月 主/補助 | 2021年の持ち越し | 2022年の持ち越し |
| --- | ---: | ---: | ---: | ---: | ---: |
| USDJPY | 95 / 19 | 83 / 16 | 503 / 117 | 5 | 0 |
| EURUSD | 76 / 18 | 91 / 26 | 519 / 142 | 0 | 0 |
| GBPJPY | 82 / 28 | 108 / 20 | 561 / 138 | 0 | 0 |
| 合計 | 253 / 65 | 282 / 62 | 1,583 / 397 | 5 | 0 |

主集計は形状単位、補助集計は連続追跡キー単位。両者には重複があり、件数を合算しない。
2021年のUSDJPYの持ち越し5形状は前述のとおり両年の正式年別集計から除外し、69か月全体では採用した。
全期間の主1,583は既存45か月の1,043、2021年の253、2022年の282、持ち越し5に分かれる。
年別集計は終点・初回完了確認がともに対象年内の形状を採用し、分類の打切りは2026年9月末。
各年末時点での売買判断を再現する集計とは区別する。

| ペア | 年 | 主集計のi / iii / v / CHANGED | GAPを含む主形状 |
| --- | --- | --- | ---: |
| USDJPY | 2021 | 50 / 35 / 3 / 7 | 2 |
| USDJPY | 2022 | 52 / 24 / 4 / 3 | 2 |
| EURUSD | 2021 | 46 / 26 / 1 / 3 | 5 |
| EURUSD | 2022 | 55 / 30 / 4 / 2 | 3 |
| GBPJPY | 2021 | 44 / 27 / 11 / 0 | 3 |
| GBPJPY | 2022 | 57 / 36 / 4 / 11 | 1 |

CHANGEDは主集計の内数。GAPを含む形状を除いた参考集計・月別集計も各年のDBと結果JSONへ保存した。
値幅は通貨ペア本来のpipsで、異なる通貨ペアの値幅を混ぜた分布は作っていない。

既存45か月との重複は元観測69,981件・副次波候補1,103,412件を全件照合し、一致した。
検証状態・除外理由の変化は0件。各ペアの45か月全体・2023年・2024年・直近12か月の採用明細に追加/削除/変更はなく、
全体・ラベル別・親番号別・方向別・月別・GAP除外参考集計も一致した。
保存時には元観測からの再実行と照合し、保存後には3ペア計9集計を読み戻して整合性を確認した。
読み戻し前後の各副次波DBのSHA-256、元DB・既存比較入力のSHA-256は不変で、全DBのintegrity_checkはok、外部キー違反は0件だった。

元観測は `output/elliot-wave-history-3pairs-20210101-20260930/<symbol>/elliot-wave-history.sqlite`、
副次波は `output/elliot-subwave-history-3pairs-20210101-20260930/<symbol>/elliot-subwave-history.sqlite`。
各ペアの `collection-audit.json`・`persistence-audit.json`・`overlap-comparison.json` が検証証跡。
元観測側ルートの `experiment.json`・`expansion-results.json` はALL_THREE_VERIFIEDとなり、未処理ペアはない。
集計一覧は同ルートの `summarize_expansion.py` で保存済み証跡から再生成できる。DBや比較元を変更する処理ではない。
今回の追加は実行用プリセットと検証記録で、MQL5ソースや本番の取込・追跡・集計ロジックは変更していない。

## 既存3ペアの親波集計を2021年から統一（2026-12-06）

保存済みのUSDJPY・EURUSD・GBPJPYのH1・69か月観測を使い、親波の追跡とV2集計を追加した。
対象期間は2021-01-01以上2026-10-01未満、各35,783観測。MT5による再収集・再分析は行っていない。
既存45か月と分析ハッシュ・Wave数5・1分足OHLC・追跡処理および集計処理のハッシュが一致することを確認した。

元DBは副次波集計の参照元でもあるため更新せず、専用コピーを
`output/elliot-parent-history-3pairs-20210101-20260930/<symbol>/elliot-wave-history.sqlite` に作成した。
既存の `persist_elliot_wave_history.py` と `aggregate_elliot_wave_history_v2.py` を変更せず使用し、
採用ルールは `FIRST_GAP_FREE_COMPLETION_V2` のまま。元観測の品質PARTIALを維持し、既知の欠測を埋めていない。

| ペア | 親波キー | 波動観測 | イベント | 波番号変更候補 | GAP |
| --- | ---: | ---: | ---: | ---: | ---: |
| USDJPY | 1,856 | 1,245,945 | 79,262 | 535 | 8 |
| EURUSD | 1,926 | 1,086,101 | 61,432 | 584 | 13 |
| GBPJPY | 1,841 | 1,114,797 | 74,296 | 393 | 39 |

| ペア | 2021年採用 | 2022年採用 | 重複45か月採用 | 持ち越し | 全69か月採用 |
| --- | ---: | ---: | ---: | ---: | ---: |
| USDJPY | 67 | 58 | 238 | 1 | 364 |
| EURUSD | 86 | 76 | 259 | 0 | 421 |
| GBPJPY | 65 | 59 | 222 | 0 | 346 |
| 合計 | 218 | 193 | 719 | 1 | 1,131 |

年別は終点・初回完了確認がともに対象年内の波動を採用し、分類打切りは2026年9月末。
USDJPYの持ち越し1件は親第1波・上昇、終点2021-12-07 15:00、初回完了確認2022-02-21 00:00、124.9 pips。
両年の正式年別集計から除外し、全69か月では採用した。時刻はMT5サーバー時刻。

全期間の追跡・採用明細・統計をDBへ保存し、元観測からの全件再実行で保存内容を照合した。
2021年・2022年・重複45か月の集計は同じV2処理の読取専用派生結果としてJSONへ保存し、DBの追加集計runにはしていない。
重複45か月の採用719件は追加・削除・変更0件。実行固有のCSVファイル名だけを除いて採用明細が一致し、
全体・波番号別・方向別・月別の統計も一致した。既存の初回完了値は変えていない。

3ペアとも保存後の読取検証でDBのSHA-256は不変、元観測DB・既存45か月DBと集計JSONのSHA-256も不変。
SQLiteのintegrity_checkはok、foreign_key_checkは違反0件。全処理状態は `ALL_THREE_VERIFIED`。
各ペアの `persistence-audit.json`、`overlap-comparison.json`、`aggregation-v2-verification.json` に証跡を保存した。
専用出力先の `process_parent_history.py` が実行手順、`summarize_parent_history.py` が一覧生成手順。

[2021年からのH1値幅一覧](../Analysis/H1/H1WavePipsSummary20210101To20260930.md)に親波・副次波の件数、中央値、平均、P75・P90をまとめた。
副次波は保存済み69か月の主集計を再利用。親波とは採用・欠測除外ルールが異なるため、その違いを一覧に明記した。
既存の45か月一覧は比較用に保持する。今回の変更は集計の実行・結果記録のみで、MQL5のコンパイル対象はない。
