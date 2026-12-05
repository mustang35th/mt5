# エリオット波動履歴・値幅集計DB 保存仕様

## 1. 状態と目的

2026-12-05時点で、9テーブルのスキーマ、元CSVの取込・検証・復元、波動追跡結果の保存・再開・読取検証、採用規則と集計明細・集計値の保存・読取検証を実装。MQL5 DAOは未実装。

DDLは [elliot_wave_history_schema.sql](../../Scripts/Mstng/Analysis/elliot_wave_history_schema.sql)、取込処理は [import_elliot_wave_history.py](../../Scripts/Mstng/Analysis/import_elliot_wave_history.py)、追跡保存は [persist_elliot_wave_history.py](../../Scripts/Mstng/Analysis/persist_elliot_wave_history.py)、集計保存は [aggregate_elliot_wave_history.py](../../Scripts/Mstng/Analysis/aggregate_elliot_wave_history.py) を正とする。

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
python -B Scripts/Mstng/Analysis/import_elliot_wave_history.py import "C:/path/series-index.csv"

# 512観測を追加した時点で終了。再度importを実行すると既存行を照合して続行
python -B Scripts/Mstng/Analysis/import_elliot_wave_history.py import "C:/path/series-index.csv" --max-new-observations 512

# 元CSVを参照せず、DB内の観測を検証
python -B Scripts/Mstng/Analysis/import_elliot_wave_history.py verify --database output/elliot-wave-history-study/elliot-wave-history.sqlite --collection-id 1

# READYの元観測を新規フォルダへ復元
python -B Scripts/Mstng/Analysis/import_elliot_wave_history.py restore --database output/elliot-wave-history-study/elliot-wave-history.sqlite --collection-id 1 --output output/elliot-wave-history-study/restored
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
python -B Scripts/Mstng/Analysis/persist_elliot_wave_history.py persist --database output/elliot-wave-history-study/elliot-wave-history.sqlite --collection-id 1 --output output/elliot-wave-history-study/tracking-result.json

# 任意の件数で区切る。次のpersistで既存履歴を照合して再開
python -B Scripts/Mstng/Analysis/persist_elliot_wave_history.py persist --database output/elliot-wave-history-study/elliot-wave-history.sqlite --collection-id 1 --max-new-observations 512

# 保存した全列・完了根拠・関連候補を元観測から再計算して読取専用で照合
python -B Scripts/Mstng/Analysis/persist_elliot_wave_history.py verify --database output/elliot-wave-history-study/elliot-wave-history.sqlite --run-id 1 --output output/elliot-wave-history-study/tracking-verification.json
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
python -B Scripts/Mstng/Analysis/aggregate_elliot_wave_history.py aggregate --database output/elliot-wave-history-study/elliot-wave-history.sqlite --tracking-run-id 1 --output output/elliot-wave-history-study/aggregation-result.json

# 期間指定。開始を含み、終了を含まない。入力はサーバー時刻
python -B Scripts/Mstng/Analysis/aggregate_elliot_wave_history.py aggregate --database output/elliot-wave-history-study/elliot-wave-history.sqlite --tracking-run-id 1 --start 2026-07-01 --end 2026-10-01

# 観測の打切りを指定。以後の完了・関連候補・新しいキーは使わない
python -B Scripts/Mstng/Analysis/aggregate_elliot_wave_history.py aggregate --database output/elliot-wave-history-study/elliot-wave-history.sqlite --tracking-run-id 1 --cutoff-sequence 512

# 保存した採否・全明細列・集計値を読取専用で再計算して照合
python -B Scripts/Mstng/Analysis/aggregate_elliot_wave_history.py verify --database output/elliot-wave-history-study/elliot-wave-history.sqlite --aggregation-id 1 --output output/elliot-wave-history-study/aggregation-verification.json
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
- [保存データ検証](../../Scripts/Mstng/Analysis/verify_elliot_asof_probe.py)
- [波動追跡処理](../../Scripts/Mstng/Analysis/track_elliot_wave_history.py)
- [従来のM5観測DBからのH1集計](../Analysis/H1MotivePipsReport.md)（今回と標本定義が異なる）
- 作業環境内の試験結果：`output/elliot-wave-history-USDJPY-20260701-0930-combined-revalidation.json`、`output/elliot-wave-history-USDJPY-20260701-0930-trial-statistics.json`。outputはGit管理対象外のため別環境では再生成する。

## 2026-12-05：USDJPY・H1を12か月へ拡大

観測期間を **2025-10-01以上2026-10-01未満**（サーバー時刻）へ拡大した。前回の2026年7〜9月と終了日をそろえ、同じ解析結果を再現できるかも確認した。

- EAは既存の `ElliotAsOfProbe` v1.10、解析は `ELLIOT_MN1_V7`、Wave上限5、取得上限200,000本。H1の新足後、最初のティックで観測する。
- テスターはUSDJPY・H1・1分足OHLC、2011-01-01から実行してMN1履歴を準備。注文は行わない。解析・取込・追跡・集計コードの変更はない。
- 通常の12か月設定は [series12months.ini](../../Scripts/Mstng/Analysis/BacktestPresets/ElliotAsOfProbe.USDJPY.series12months.ini)。許容遅延は従来どおり60秒。
- 診断用の [series12months.delay300.ini](../../Scripts/Mstng/Analysis/BacktestPresets/ElliotAsOfProbe.USDJPY.series12months.delay300.ini) は収集EAの許容だけを300秒にした追加検証。現行Python検証の60秒制限を変更するものではなく、正式集計用の設定ではない。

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

- [EURUSD・12か月](../../Scripts/Mstng/Analysis/BacktestPresets/ElliotAsOfProbe.EURUSD.series12months.ini)
- [GBPJPY・12か月](../../Scripts/Mstng/Analysis/BacktestPresets/ElliotAsOfProbe.GBPJPY.series12months.ini)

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

`Scripts/Mstng/Analysis/aggregate_elliot_wave_history_v2.py` に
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
python Scripts/Mstng/Analysis/aggregate_elliot_wave_history_v2.py aggregate `
  --database <検証DBのパス> --tracking-run-id 1 --output <新規結果JSONのパス>
python Scripts/Mstng/Analysis/aggregate_elliot_wave_history_v2.py verify `
  --database <検証DBのパス> --aggregation-id 1 --output <新規検証JSONのパス>
```

`--start` / `--end`はタイムゾーンを付けないサーバー時刻で指定でき、終端は含まない。
`--cutoff-sequence`で観測時点を制限できる。出力JSONは既存ファイルを上書きしない。
V1集計の検証には従来の`aggregate_elliot_wave_history.py verify`を使う。
