# H4波動履歴・値幅集計の保存仕様 V1

設計日：2026-12-11。状態：基本設計を確定。初版のSQL・成果物保存処理を実装し、[USDJPY・3か月の再現検証](H4WaveHistoryStoragePilot20260701To20260930.md)、[3ペア・69か月の登録・再現検証](H4WaveHistoryStorage3Pairs20210101To20260930.md)、[共通64か月の追加集計](H4WaveHistoryAggregation64Months20210601To20260930.md)、[欠測影響の追加除外比較](H4WaveHistoryGapComparison64Months20210601To20260930.md)に成功。[段階別の進捗計測](H4WaveHistoryImportProgress20261211.md)と[残り25ペアの正式DB登録](H4WaveHistoryStorage25Pairs20261211.md)も完了。全28ペアの共通期間集計を保存済み。

## 1. 採用する構成

**元の観測DBを参照する、通貨ペア別の派生SQLite DB**を作る。親波・副次波・集計結果を同じ派生DBに保存する。既存H1 DBを変更せず、全価格payloadも複製しない。

初版の保存先は`output/elliot-frame-wave-history/<SYMBOL>/elliot-frame-wave-history.sqlite`。DBファイル自体を年別に分割せず、Runと集計期間で区別する。年をまたぐ追跡を継続でき、同じ観測データを年ごとに重複登録しなくて済む。

| 項目 | 決定 |
|---|---|
| 初版の集計対象時間足 | H4（MT5値16388） |
| 元の観測間隔 | H1（16385）。H4ごとに間引かない |
| スキーマ | 時間足をRunの属性に持つ新規スキーマV1。初版CLIはH4のみ受け付ける |
| 既存H1親波・副次波DB | 読み取り専用。移行・上書き・制約変更をしない |
| 入力 | 検証済みH4研究成果物＋参照元の観測DB |
| 保存対象 | 全観測の参照、親・副次波の候補、識別解決、追跡、初回完了、採否、集計 |
| 単位 | 保存pipサイズによる通貨ペア固有の通常pips。JPY換算しない |
| パネル・メール | 今回の設計対象外。将来はREADYの指定集計から表示用データを生成する |

既存親波スキーマには`timeframe`がある一方、副次波の`subwave_keys`は`timeframe=16385`固定で、保存・追跡コードにもH1前提がある。その制約だけを緩めてH4を流し込まず、既存の参照登録・外部キー・初回完了固定の構造を新DBに合わせて使う。

```mermaid
flowchart LR
    A[既存観測DB：読み取り専用] --> B[観測ID・payloadハッシュで照合]
    C[検証済みH4成果物] --> B
    B --> D[観測参照・親波・副次波・完了根拠]
    D --> E[追跡イベント・初回完了]
    E --> F[期間別の採否・統計]
    F --> G[READYの指定Runを一覧へ出力]
```

## 2. 元データの識別と参照

`frame_sources`の登録単位は元collection。元DBパスは移動可能なヒントであり識別キーにしない。

`source_binding_hash`は、元`source_hash`、collection ID、schema/application ID、分析条件、サーバー・銘柄等の来歴、収集期間、および全観測のID・連番・時刻・成否・payloadハッシュ対応を正規化して作る。同じ価格でも分析版・判定時刻・成否が変われば別sourceとなる。

| 観測参照に保存する項目 | 意味 |
|---|---|
| original_observation_id / sequence_no | 元DB内のIDと収集順 |
| anchor_time / evaluated_time | H1の要求時刻と実際の評価時刻 |
| closed_bar_time | 元H1の直前保存足時刻。休日を一律欠測にしない根拠 |
| source_status / validation_status / error_detail | 分析失敗、遅延超過、開始未観測等をそのまま保持 |
| payload_version / payload_hash | 元観測との内容照合 |

元DBの全`payload_json`を派生DBへコピーしない。候補の数値と表示・採否に必要な小さな証拠は派生DBに保存する。元DBがなくても保存済み集計は読めるが、元ポイントの再照合はできない。移設後は`source_binding_hash`と全観測対応を再検証してパスを付け替える。

元DBは`mode=ro`・`query_only=ON`のトランザクションで読む。構造検査だけの結果からは正式な保存RunをREADYにしない。登録時には元collection・payload・成否の再検証、SQLite整合性検査を行う。

## 3. 時刻・時間足・数値

- `observation_timeframe=16385`と`analysis_timeframe=16388`を別項目にする。H4を観測した時刻はH1の`anchor_time`で、H4足開始時刻に丸めない。
- `frame_current_bar_time`にはその観測に保存されたH4の`current_time`を保存する。始点・終点・後続点・補正波の起点がこの時刻より前にある実点だけを完了根拠とする。後日取得した価格で補完しない。
- 時刻は従来と同じMT5サーバー時計の整数秒。UTCやJSTへ変換した時刻と混ぜない。サーバー名等が不明な元資料はUNKNOWNのまま来歴に残す。
- 期間は`[period_start, period_end_exclusive)`。同じ境界値をJSON・DB・出力で共用する。
- 始終点価格・pipサイズ・pipsは正規化した10進文字列TEXTを正本とする。比較・計算はPython Decimalで行う。SQLite REALや文字列の大小比較で同一形状・百分位を決めない。
- 親pipsは`abs(end_price-start_price)/pip_size`。内部i〜vのpipsを合計しない。副次波は各隣接区間の値幅。
- 表示のみ小数第1位に丸める。統計の百分位は既存と同じ線形補間（N−1）。件数0は中央値等をNULL、件数は0とし、値幅0と区別する。

## 4. テーブル構成

以下は論理スキーマ。列の省略は説明上のもの。実装時にSQL・インデックス・制約を追加し、この仕様に対するテストで確認する。

| テーブル | 主な内容・一意性 |
|---|---|
| frame_sources | 元collectionと来歴。`source_binding_hash`一意 |
| frame_source_observations | 元観測参照。`(source_id, sequence_no)`、`(source_id, original_observation_id)`、`(source_id, anchor_time)`一意 |
| frame_tracking_runs | source、対象時間足、実装・設定・ポリシー、進捗、品質、入力成果物マニフェスト |
| frame_observations | Runごとの元観測対応、H4足開始時刻、OK/GAP、ポイント数、抽出結果ハッシュ。`(run_id, observation_id)`一意 |
| frame_parent_keys | 時間足・方向・親番号・起点時刻による親の識別 |
| frame_parent_candidates | 観測ごとの親候補、区間・価格・状態・完了根拠。重複元候補も保存 |
| frame_parent_resolutions | 親候補のSINGLE/COALESCED/CONFLICTと元候補メンバー |
| frame_subwave_keys | 時間足・方向・親番号・親起点・副次波ラベル・副次波起点による識別 |
| frame_subwave_candidates | 観測ごとの副次波候補、親情報、区間・価格・状態・完了根拠 |
| frame_events | PARENT/SUBWAVE区分、更新・消失・再出現等、前後候補、元観測。`(run_id, event_sequence_no)`一意 |
| frame_gaps | 欠測の上下限・境界を含むか・理由・検出観測。消失イベントと区別 |
| frame_identity_links | 親波番号変更候補、副次波の同一形状に対する解釈変更候補。自動統合しない |
| frame_first_completions | 親／副次波キーごとの初回完了。根拠候補・観測・完了種類・固定値 |
| frame_aggregation_runs | 追跡Run、標本種別、期間、分類時点、年別方式、採用ルールと実装ハッシュ |
| frame_aggregation_items | 1標本ごとの採否・全除外理由・初回完了・形状キー・親番号・欠測影響 |
| frame_shape_members | 形状標本と関係する副次波キー・解釈候補・初回完了の対応 |
| frame_statistics | 集計Run・分類別の件数、中央値、平均、P25/P75/P90、最小・最大 |

派生DBのスキーマ識別は新しい`application_id`（候補ASCII `ELFW`、`0x454C4657`）と`user_version=1`。実装時に既存IDと衝突しないことを確認し、異なるDBを渡された場合は拒否する。

### 外部キーと更新制約

- `PRAGMA foreign_keys=ON`。Run→source、候補→Run・観測・キーを複合外部キーで結び、別銘柄・別Run・別観測の候補参照を防ぐ。
- 親／副次波を共有する表では`kind`と対応するFKを持つ。親は親FKのみ、副次波は副次波FKのみ。GAPイベントだけは波動キーを持たない。
- 同じイベントの「変更後候補」はそのイベントの観測に属することを複合FKで保証する。「変更前候補」は同じRun・同じキーに属することを保証する。
- キーの時間足はRunの`analysis_timeframe`と一致させる。列を重複保持する場合は複合FKまたはトリガーで不一致を拒否する。
- 全親候補の区間は`source_interval_no`で識別する。現行H4出力の`source_leg_row_no`は**派生H4区間配列の位置**であり、元DBのH1 `legs`行番号と混同しない。
- `frame_first_completions`は1キー1件で、登録後のUPDATE・DELETEを拒否する。後日の再開・更新はイベントと後続候補へ保存する。
- READYのRun・集計とその配下は不変とする。訂正・条件変更・実装変更は新Run。参照先の削除はRESTRICT。
- 頻繁に使う`(run_id, observation_id)`、`(run_id, key_id, observation_id)`、`(aggregation_run_id, disposition)`に索引を設ける。

## 5. 波動の識別と親・副次波の関係

親の識別は`(run_id, timeframe, direction, wave_number, start_time)`。副次波は`(run_id, timeframe, direction, parent_number, parent_start_time, sub_label, sub_start_time)`。分析中に動く`wave_index`や配列順を永続IDにしない。

同じ識別に複数候補がある場合は全候補を保存する。同内容の確定／未確定候補は既存の解決結果COALESCEDを保持し、内容の異なるCONFLICTを適当に1件へ絞らない。元候補の参照も残す。

副次波は親の1・3・5番号と親起点を必須保存する。親候補に同じ識別が存在する場合だけ親キーFKを結ぶ。対応する親候補が今回の出力範囲にない場合は、FKはNULL、元の親キー文字列・番号・起点を残す。親を架空登録して親波の標本数を増やさない。親が集計から除外された場合も、副次波を連動して除外しない。

形状の識別は同一Run内の`(direction, start_time, end_time, start_price, end_price)`。価格はDecimal正規化後に同一性を判定する。pipサイズの不一致は形状集計の除外理由に残す。異なるRun・時間足・通貨ペアの同じ価格区間を統合しない。

形状に複数の副次波ラベルまたは親キーが関係した場合、既存V3に従いCHANGEDへ分類する。親番号が複数なら`parent_number=0`を使用する。単一の親番号なら、CHANGEDであってもその番号を保持する。すべての解釈元を`frame_shape_members`へ残す。

## 6. 完了根拠・欠測・イベント

候補の証拠は元payloadのH4ポイントに戻せる形で保存する。元観測ID・payloadハッシュ、元`points`配列の0始まり行位置、時間足、区間の時刻・価格・実点／仮想／補正フラグを保持する。親の後続点等の詳細は元行参照から再照合し、副次波は既存出力のポイント詳細も保持する。全証拠ポイントの詳細を元DBなしで検証できる形式にはしない。

親は始点・終点・後続点・必要時の補正波起点と、構成区間の元ポイント行一覧を保存する。副次波は始点・終点・後続点・必要時の後続波起点、別解釈の証拠を保存する。参照位置は内部処理で作るH1スロットの行番号ではなく、元payloadの行番号。

新スキーマの対象時間足はH4だが、初版の抽出処理は検証済み`frame_view()`／`publish_evidence()`を使える。H1専用エンジンを変更せず、内部の複製ビューと公開するH4キー・元行番号を明確に分ける。実装ハッシュとこの変換方式をRunへ記録する。

`FAILED_SOURCE_OBSERVATION`は失敗時刻を含む欠測として保持し、`MISSING_H1_OBSERVATION`は保存足の連続性から判定する。下限・上限とinclusiveフラグを保存し、週末の経過時間だけで欠測を作らない。初回観測が遅れている場合は期間開始からの欠測も保持する。

親の`COMPLETE_AFTER_GAP`は、既存Trackerでは消失後の再出現も含む。DBでは元イベント名をそのまま保持し、実際の観測欠測は`frame_gaps`への参照で区別する。LOST/REAPPEAREDとデータ欠測を合計して「失敗数」にしない。

## 7. 採用ルールと期間

初版は[3ペア検証](H4WavePips3Pairs20210101To20260930.md)の採用条件をそのまま保存する。既存H1の親V2/V3と同じ名前だけを付けて同一扱いにはしない。

| 標本種別 sample_type | 採用条件 |
|---|---|
| PARENT_CONTINUOUS | 初回完了がCOMPLETED、終点・初回完了観測が期間内、完了までの欠測交差なし、番号変更候補・曖昧識別なし |
| SUBWAVE_SHAPE | 同一形状をまとめた既存V3の条件。初見完了・欠測影響も含み得る。CHANGEDを別分類 |
| SUBWAVE_CONTINUOUS | 初回完了がOBSERVED_TRANSITION、期間内、欠測交差・曖昧識別・識別変更候補なし |

親は全識別キーについて採否を保存し、未完了もNEVER_COMPLETEとして残す。副次波の連続完了標本も全キーについて採否を保存する。形状標本は初回完了がある形状だけを対象とする。

`disposition`はADOPTED/EXCLUDED、`exclusion_reasons_json`に重複を含む全理由を保存する。理由の並びも既存結果を保持する。表示用の主理由が必要なら別列とし、全理由を置き換えない。

形状標本の欠測影響は`gap_exposed`と根拠gap IDで保存する。欠測影響を除いた参考集計を作る場合は`gap_filter=EXCLUDE`の別集計Runとし、主集計を上書きしない。形状標本と連続完了標本を合算しない。

既存成果物の`H4_FROM_H1_OBSERVED_POINTS_PILOT_V1`と副次波エンジン名`H1_INTERNAL_SUBWAVE_PILOT_V3`は来歴として原文保存する。後者のH1という文字列をH4へ書き換えない。実際の対象時間足はRunの16388、変換方式とコードハッシュで保証する。将来採用条件を変更した場合は別ポリシー・別Runとする。

### 期間の決定

| 用途 | 期間・条件 |
|---|---|
| 追跡 | 元collection全期間、2021.01.01〜2026.10.01未満。失敗も含めて保持 |
| 検証済み3ペアの再現 | 69か月の初回完了・採否をそのまま再現 |
| 28ペアの主比較 | **2021.06.01〜2026.10.01未満の64か月**。既存H1の比較期間に合わせる |
| 拡張可能性 | 2021年5月開始は別Runの候補。主比較の期間を暗黙に変更しない |
| 分類時点 | 元観測の最終sequence、最終イベント、最終有効な分類観測を保存。過去時点統計とは表示しない |

共通期間用に追跡を2021年6月からやり直さない。全期間の初回完了・解釈・欠測を維持し、終点と初回完了観測の両方を期間条件で絞る。2021年前半に分析失敗した4ペアも、その失敗を捨てずに追跡する。

年別の初版方式は`ENDPOINT_YEAR_OF_PERIOD_ADOPTIONS`。指定集計期間の採用標本を終点年で分けるため、年別件数の合計は全期間採用件数と一致する。終点年と完了確認年が違う件数も保存する。2021年は6〜12月、2026年は1〜9月と表示する。

これは現行H4試験の年別方式であり、既存H1の「終点・完了確認の両方が年内」の方式とは異なる。両方を年内に絞る年別比較を追加する場合は`year_mode`の異なる別集計として扱い、同じ年別系列に混在させない。

## 8. Runの状態・再実行・容量

| 項目 | 値・意味 |
|---|---|
| status | BUILDING / READY / FAILED。保存処理が完了したか |
| data_quality | READY / PARTIAL。元観測の失敗・欠落の有無。処理状態とは独立 |
| verification_level | INTERNAL / SOURCE_REPLAY。派生DB内照合のみか、元価格ポイントまで再照合したか |
| last_committed_sequence_no | 候補・観測・進捗を同一トランザクションで確定した連番 |
| input_artifacts_json | result、summary、圧縮観測JSONL、verificationのパスヒント・ハッシュ・各実装ハッシュ |
| verification_json | 元DB・payload・価格・完了根拠・出力読戻し・件数検査の結果 |

初版の新規RunをREADYにする条件は、全予定観測の保存、価格・完了根拠の元DB照合、DBからの結果再現、外部キー・整合性検査の成功。`status=READY, data_quality=PARTIAL`は許可し、欠測を隠さない。構造監査の成功だけでSOURCE_REPLAYとはしない。

追跡Runの再実行キーはsource binding、対象時間足、抽出・親追跡・副次波追跡・変換の実装ハッシュ、設定ハッシュ、完了／欠測ポリシー。集計Runは追跡Run・標本種別・採用実装・期間・分類時点・年別方式・欠測フィルターを含める。

同一キーのREADYがあれば内容と入力ハッシュを比較して再利用し、`INSERT OR REPLACE`しない。同一キーで内容が違えば失敗とする。

共通期間の追加は`aggregate_elliot_frame_wave_history.py`で行う。READYの追跡Runを明示し、元の全期間集計を設定ハッシュで特定する。追加集計の3標本種別を1トランザクションで保存し、元集計を更新しない。追加時は派生DB内の完了根拠・欠測・採否・統計を検証するINTERNALであり、元価格のSOURCE_REPLAYを再実行したとは記録しない。

初版は検証済み成果物の登録から実装する。圧縮JSONLを順に読み、観測単位でまとめて保存する。中断したBUILDINGは同じ入力ハッシュで先頭から再読込し、確定済み範囲を照合して続行する。トラッカーの内部状態の途中復元は初版に含めない。イベント・初回完了・形状・採否を格納して最終検証した後にREADYへ切り替える。

原観測payloadの複製を避けても候補表は大きくなる。まずUSDJPY・3か月で実DB容量・候補行数・保存時間を計測し、69か月→全ペアの見積りを出す。JSONLの圧縮サイズをSQLite容量とみなさない。同一観測の候補を間引く最適化は初版に入れない。

バックアップはSQLite backup API等で整合したコピーを作り、READYのRun・成果物ハッシュ・元DB参照マニフェストを一緒に保管する。Dドライブの具体的な配置・移動は別作業とし、この設計段階ではファイルを移動しない。

## 9. 実装順と受入基準

1. **スキーマ・元観測参照の登録**：新DBのみ作成し、別銘柄・別Run・別観測の混入を拒否する。
2. **USDJPY・3か月の保存**：候補・解決結果・イベント・初回完了・親番号・採否を保存し、DBから既存結果を再現する。
3. **69か月・3ペアの再現**：実装済み検証成果物を使い、正常／失敗観測数・採用件数・値幅・年別結果を照合する。
4. **64か月の比較Runを作成**：全期間追跡を維持し、期間を絞った新しい採否と統計を検証する。
5. **残り25ペアへ展開**：各ペアで全価格・完了根拠の検証を行い、同じ保存・集計処理を適用する。

| 再現対象 | 親1・3・5の採用件数 | 副次波形状 | 副次波の連続完了 |
|---|---|---:|---:|
| USDJPY・2026年7〜9月 | 3 / 2 / 0 | 5 | 1 |
| USDJPY・69か月 | 54 / 28 / 14 | 123 | 35 |
| EURUSD・69か月 | 47 / 32 / 14 | 127 | 38 |
| GBPJPY・69か月 | 51 / 23 / 13 | 145 | 29 |

件数だけでなく全標本のキー、初回完了種類・時刻・値幅、採否・除外理由、親番号、形状構成員を照合する。元浮動小数点出力とのpips差は既存許容値1e-6以内、統計はDecimalで再計算して表示丸めも照合する。64か月の件数はまだ確定していないため、69か月の件数を期待値として流用しない。

回帰検証には、H4未確定足、仮想／補正点、確定・未確定候補の併存、親が採用外でも残る副次波、親番号変化、欠測境界、初見完了、年またぎ、標本0件、二重実行、中断後再開、入力改変・参照切れ・外部キー違反を含める。

初版ではH1保存処理・採用結果・インジケーターを変更しない。新しい時間足へ拡張する場合は、その時間足の確定境界と保存ポイントを別途検証してから有効化する。

## 10. 参照

- [既存親波スキーマ](../../../Scripts/Mstng/Analysis/WaveHistory/elliot_wave_history_schema.sql)、[識別解決の追加スキーマ](../../../Scripts/Mstng/Analysis/WaveHistory/elliot_wave_identity_schema.sql)
- [既存副次波スキーマ](../../../Scripts/Mstng/Analysis/WaveHistory/elliot_subwave_history_schema.sql)、[元観測参照の登録処理](../../../Scripts/Mstng/Analysis/WaveHistory/persist_elliot_subwave_history.py)
- [H4抽出・追跡試験](../../../Scripts/Mstng/Analysis/WaveHistory/study_h4_from_saved_points.py)、[年別集計](../../../Scripts/Mstng/Analysis/WaveHistory/report_h4_saved_points.py)
- [3か月の検証記録](H4WavePipsPilot20260701To20260930.md)、[69か月・3ペア比較](H4WavePips3Pairs20210101To20260930.md)、[残り25ペアの構造検査](H4SourceAudit25Pairs20261211.md)
