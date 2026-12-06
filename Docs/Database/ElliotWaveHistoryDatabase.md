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

実装は `Scripts/Mstng/Analysis/study_elliot_subwaves.py`、試験ルール名は `H1_INTERNAL_SUBWAVE_PILOT_V1`。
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
python -X utf8 -B Scripts/Mstng/Analysis/study_elliot_subwaves.py --database output/elliot-wave-history-study/elliot-wave-history.sqlite --collection-id 1 --output output/elliot-subwave-study-repeat
python -X utf8 -B -m unittest discover -s Scripts/Mstng/Analysis -p test_study_elliot_subwaves.py
```

次の判断点は、後からラベルが付いた副次波をどの統計に採用するかである。
まず「初出完了を含む過去形状の参考分布」と「未完了から追跡した初回完了」を別集計として維持する。
母数拡大の前に、今回のラベル変更2組と後続点による完了解除を踏まえて同一性・完了ルールを固める。
