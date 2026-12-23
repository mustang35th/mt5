# MstngEa仕様書

## 1. 文書情報

| 項目 | 内容 |
|---|---|
| 対象EA | `Experts/MstngEa.mq5` |
| 対象バージョン | `1.15` |
| 対象プラットフォーム | MetaTrader 5 |
| 既定戦略 | `STRATEGY_TYPE_MTF_3IN3` |
| 最終更新日 | 2026-09-19 |

本書は、現行コードを正本として、`MstngEa`の初期化、判定タイミング、エントリー、発注、決済、利益戻し状態の永続化、画面表示およびログ出力をまとめた仕様書です。

特に断りがない限り、「H1エントリー」はH1チャートへEAを設定し、既定の`MTF_3in3`戦略を選択した場合を表します。

## 2. 概要

`MstngEa`は、EAを設定したチャートのシンボルと時間足を対象に、複数時間足のElliott、Stochastic、GMMAおよびEMA200分析から売買を実行します。

主な特徴は次のとおりです。

- チャートの新規バーごとに戦略の決済判定とエントリー判定を行う
- 既定の`LEGACY`モードでは毎ティックで建値移動と利益戻し決済を管理する
- H1・`MTF_3in3`では、任意で確定ZigZagポイントだけを使用するSLトレイル専用モードを選択できる
- 固定ロットの成行注文を使用する
- 初期ストップロスをElliottのロスカット基準から設定する
- 同一シンボル、同一Magic Numberのポジションを1件管理する
- 任意で通貨強弱DBをエントリーフィルタとして使用する
- ライブ運用では利益戻し決済の状態をCommonフォルダへ永続化する

`MTF_3in3`にはH1、M15、M5専用クラスがあり、M1は従来互換の共通クラスで動作します。それ以外の時間足でも初期化を拒否しませんが、M30は分析時間足レジストリに含まれず、H4以上は必要な上位2足を取得できない場合があります。本書で定義する運用対象はH1、M15、M5および従来互換のM1です。

## 3. 処理タイミング

### 3.1 初期化

`OnInit()`で次を初期化します。

- 現在のシンボルと時間足
- H1・M5の`MTF_3in3`ではMN1～現在足、それ以外では従来どおりD1以下のOscillatorハンドルプール
- シグナル回数管理
- EA設定とMagic Number
- 戦略Adapter
- ポジション取得・発注サービス
- 運用ログ、取引CSV、決済専用CSV
- ステータス、シグナル、決済損益、Elliott情報の各表示
- 利益戻し状態と状態ファイルStore
- 任意の通貨強弱DB Provider
- パネル更新用ミリ秒タイマー

初期化直後の最初のティックは、現在バー時刻を新規バー検出器へ記録するだけで、新規バー分析を行いません。`LEGACY`モードでは、既存ポジションの建値移動と利益戻し管理を最初のティックから開始します。

### 3.2 毎ティック処理

毎ティックの処理順は次のとおりです。

1. 自EAポジションを再取得する
2. 待機中のH1 ZigZagトレイル候補があれば再試行する
3. 利益戻し状態を初回同期または復元する
4. 利益戻し状態を現在価格・損益で更新する
5. 建値移動を判定する
6. ポジションを再取得する
7. 利益戻し決済を判定する
8. 新規バーでなければ、ライブ時の通貨強弱DB待ちだけを再試行して終了する
9. 新規バーなら新規バー処理へ進む

利益戻し条件が成立して決済処理へ入った場合、決済受付後の確認待ちの場合、またはH1 ZigZagトレイル候補跨ぎによる成行決済を開始した場合、そのティックでは後続の新規バー処理を行いません。`ACTIVE`でも戻し条件が未成立なら、新規バー処理へ進みます。`ZIGZAG_TRAIL_ONLY`では建値移動と利益戻し決済を無効化します。

### 3.3 新規バー処理

新規バーでは次の順に処理します。

1. 現在時間足までの`ElliotAll`を分析する。H1・M5の`MTF_3in3`ではMN1から開始する。H1では本解析のW1を方向判定とW1診断で共用する
2. 任意の通貨強弱実行情報を読み込む
3. 既存ポジションの戦略決済を判定する。`ZIGZAG_TRAIL_ONLY`では判定結果を決済に使用しない
4. 決済後のポジションを再取得する
5. `ZIGZAG_TRAIL_ONLY`では、保有中ならH1 ZigZagトレイル候補を判定する
6. ZigZag候補跨ぎによる成行決済を開始していなければエントリーを判定する
7. 注文後のポジションと利益戻し状態を更新する
8. 必要なら同一M5内の通貨強弱DB待ちを予約する
9. ステータスとElliott情報を更新する

H1・`MTF_3in3`はMN1・W1の履歴も必要です。履歴不足や指標取得失敗で全時間足分析が完成しなければ、エントリーしません。同じH1内に分析を再試行する機能は追加せず、次の新規H1バーで再評価します。起動直後の処理、シグナル回数、毎ティックのポジション管理、決済順序は変更しません。親子解析の開始足をD1からMN1へ変更するため、H1・H4の波動判定結果やZigZagに基づくSL価格は以前と変わる可能性があります。

`LEGACY`では、戦略決済後に完全なエントリー条件が成立していれば、同じ新規バーで反対方向を含む新規エントリーが成立する可能性があります。`ZIGZAG_TRAIL_ONLY`で候補跨ぎによる成行決済を開始したバーはエントリー判定を行わず、同じバーでは再エントリーしません。

### 3.4 タイマーと取引イベント

- `OnTimer()`はステータスパネルを再描画します。分析・発注は行いません。
- `OnTradeTransaction()`は`TradeExecutor`へ取引イベントを渡し、主にストップロス約定の記録と表示に使用します。

## 4. 入力パラメータ

実運用の入力値は`Experts/MstngEa.mq5`のinput値です。H1・`MTF_3in3`の方向・W1診断・EMA200設定だけは共通`Mtf3In3H1Policy`に固定します。

| 入力値 | 既定値 | 内容 |
|---|---:|---|
| `InpStrategyType` | `STRATEGY_TYPE_MTF_3IN3` | 使用する戦略 |
| `InpLotSize` | `0.01` | 発注ロット。ブローカーの最小・最大・stepへ補正 |
| `InpPanelRefreshMilliseconds` | `1000` | ステータスパネル更新間隔（ms） |
| `InpUseProfitRetracementExit` | `true` | 利益戻し決済（画面表示：`TrailExit`）を使用 |
| `InpProfitRetracementStartR` | `1.5` | 利益戻し監視を開始する初期リスク倍率 |
| `InpProfitRetracementRate` | `0.30` | 最大含み益から許容する戻し率 |
| `InpUseBreakEven` | `true` | 建値移動（画面表示：`BreakEven`）を使用 |
| `InpBreakEvenTriggerR` | `1.0` | 建値移動の発動R倍率 |
| `InpBreakEvenPlusPips` | `1.0` | 建値から利益側へ移動するpips |
| `InpUseCurrencyStrength` | `false` | 通貨強弱DBフィルタを使用 |
| `InpCurrencyStrengthDatabaseProfile` | `AUTO` | 実行環境に応じてLIVE／TESTERを選択する参照Profile |
| `InpCurrencyStrengthDatabaseFileName` | `mstng-currency-strength.sqlite` | 年付与前のDBファイル名 |
| `InpCurrencyStrengthDatabaseSplitByYear` | `true` | 年別DBを使用 |
| `InpCurrencyStrengthDatabaseUseCommonFolder` | `true` | CommonフォルダのDBを使用 |
| `InpCurrencyStrengthRefreshSeconds` | `15` | 同一M5データの再取得間隔（秒） |
| `InpCurrencyStrengthVoteWeightMode` | `WEIGHTED` | 参照する票ウェイト方式 |
| `InpMtf3In3AlertCsvEnabled` | `false` | `MTF_3in3`アラート検証CSVを出力 |
| `InpH1DisplayWaveEntryLimitEnabled` | `false` | M5で同一H1表示波への重複エントリーを制限 |
| `InpH1PositionManagementMode` | `H1_POSITION_MANAGEMENT_LEGACY` | H1ポジションの決済管理モード |
| `InpH1ZigZagTrailBufferPips` | `5.0` | H1 ZigZag基準点からSLを離すpips |

v1.09では`InpH1W1ConfirmationMode`と`InpH1Ema200ConfirmationMode`をinputから削除しました。保存済みset／チャートの旧値では固定方針を変更できません。W1診断は`OBSERVE_ONLY`、EMA200は`H1_AND_H4_AND_D1_REQUIRED`です。

初期化時に明示検証するのは、H1ポジション管理モード、通貨強弱DBファイル名、通貨強弱更新秒、票ウェイト方式、およびTesterでのCommonフォルダ使用です。`ZIGZAG_TRAIL_ONLY`はH1・`STRATEGY_TYPE_MTF_3IN3`だけを許可し、バッファーが0未満の場合も初期化を拒否します。`InpStrategyType`の無効値は明示検証されず、戦略Factoryが`NULL`を返した後に実行時の必須依存チェックで処理を停止します。

ロット、パネル更新間隔、R倍率、戻し率には専用の入力範囲検証がありません。例えば0以下のロットは入力時に拒否されず、発注時のロット正規化で最小ロットになる可能性があります。

## 5. 戦略

### 5.1 戦略一覧

| input値 | 表示名 | 主な判定 |
|---|---|---|
| `STRATEGY_TYPE_MTF_3IN3` | `MTF_3in3` | 複数時間足の方向、波、GMMA、EMA200を組み合わせる既定戦略 |
| `STRATEGY_TYPE_MTF_3IN3_BUY_SELL_D1` | `MTF_3in3_BuySellD1` | D1までの方向一致、D1のStochastic中立、現在足GMMAを使用 |
| `STRATEGY_TYPE_MTF_BUY_SELL_COUNT3` | `MTF_BuySellCount3` | 現在足からH4までのOscillatorがすべて`+3`または`-3`、現在足推進波、GMMAを使用 |

既定の`LEGACY`では、全戦略が共通してスプレッド上限、同一シグナル回数、初期SL、ポジション管理および反対GMMAによる戦略決済を使用します。H1・`MTF_3in3`で`ZIGZAG_TRAIL_ONLY`を選択した場合だけ、決済管理を11.5の仕様へ切り替えます。

### 5.2 `MTF_3in3_BuySellD1`

候補判定では次をすべて要求します。

- スプレッドが3 pips以下
- 現在足からD1までのBUY/SELL方向が一致
- D1の短・中・長Stochastic countについて、値がちょうど`+1`の系列が2本、またはちょうど`-1`の系列が2本という非中立状態ではない
- 現在足のGMMAクロス継続が、BUYなら`+2`以上、SELLなら`-2`以下

エントリー確定時は、上位1足と現在足の最新Elliottラベルが`1`、`3`、`5`のいずれかであることを要求します。

### 5.3 `MTF_BuySellCount3`

候補判定では次をすべて要求します。

- スプレッドが3 pips以下
- 現在足からH4までの各足で、Stochastic 3本がすべてBUYならOscillator countが`+3`、すべてSELLなら`-3`
- 現在足が推進波
- 現在足のGMMAクロス継続が、BUYなら`+2`以上、SELLなら`-2`以下

エントリー確定時は、現在足の最新Elliottラベルが`1`、`3`、`5`のいずれかであることを要求します。

## 6. `MTF_3in3`の共通方向

各時間足のBUY/SELL方向は、短期・中期・長期Stochasticの3本で決定します。

- 各Stochasticは`Main >= Signal`ならプラス方向
- 3本中2本以上がプラスならBUY
- それ以外はSELL
- GMMAはこのBUY/SELL多数決には含めない
- Stochasticの参照shiftは0で、形成中バーを含む

`MTF_3in3`の候補判定では、現在足のこの方向を基準に上位足、Wave、GMMAおよびEMA200を照合します。

## 7. H1・`MTF_3in3`エントリー仕様

H1の新規バーで、自EAポジションがない場合に次をすべて満たすとエントリー候補になります。

1. 全時間足分析に成功する
2. 通貨強弱フィルタが有効なら、対象M5データを取得でき、方向が一致する
3. スプレッドが5 pips以下
4. H1のBUY/SELL方向とH1最新Wave方向が一致する
5. H1、H4、D1、W1のBUY/SELL方向が一致し、MN1方向またはW1 EMA200方向の少なくとも片方が同方向
6. H1とH4の最新Elliott波動が`1`、`3`、または短い3波の後の`5`
7. H1 GMMA trend countがBUYなら`+2`以上、SELLなら`-2`以下
8. H1 GMMA cross countがBUYなら`+2`以上、SELLなら`-2`以下
9. H1・H4・D1のEMA200がすべてエントリー方向と一致する
10. 本解析W1による確認結果を記録する（`OBSERVE_ONLY`固定で、追加の制限はしない）
11. 同一シグナルの対象回数と一致する。通常は初回の1回だけ

同一シグナルは、H1の2番目に新しいZigZagポイント時刻と売買方向で識別します。候補成立時に回数を加算するため、ブローカーが注文を拒否しても同一シグナルを自動再発注しません。この回数とM5のH1表示波使用済み情報はメモリ内だけで、EA再起動後には引き継ぎません。

方向条件は共通`W1_TO_H1_WITH_MN1_OR_EMA200_REQUIRED`です。必要な時間足が取得不能・不正、または方向条件不一致ならシグナル回数を加算する前に拒否します。通常`ZigZagElliot`、一覧Alert、`MstngH1Ea`と同じ共通方針を使用しますが、各プログラムの評価時刻・回数状態・通貨強弱設定・発注条件まで同一にする変更ではありません。M5・M15と他戦略の分析範囲・条件は変更しません。

H1とH4の第1波・第3波はそのまま対象とします。第5波は、同じ推進Wave内に数字の第3波が存在し、その第3波に副次波番号・副次波ラベルが設定されていない場合だけ対象とします。この条件では「第3波に副次波がない」ことを短い3波の判定として使用します。形成中・確定済みの違いは、この波動条件では制限しません。

### 7.1 H1 EMA200判定

BUYは次の3条件をすべて満たす場合です。

- `Close[1] > EMA200[1]`
- `EMA200[1] > EMA200[2]`
- `EMA200[2] > EMA200[3]`

SELLは不等号を反転した3条件です。確定足3本を比較し、直近2回とも上昇ならBUY、直近2回とも下降ならSELLの方向条件を満たします。同値を含む場合や直近2回の方向が異なる場合は`NONE`です。形成中の足は使いません。

共通分析`ELLIOT_MN1_V7`（2026-10-17）から、従来の4回多数決をこの2回連続判定へ変更します。傾きの記録は`EMA200[1] - EMA200[3]`、上昇・下降回数は最大2です。終値位置、EMA期間200、最小傾き0.0 pipsは維持し、既存のCSV・DB列および過去の保存結果は変更しません。

MstngEa v1.09では`H1_AND_H4_AND_D1_REQUIRED`に固定し、H1・H4・D1すべてのEMA200方向一致を必須にします。対象足のNONE・両方向成立・方向不一致・取得不能・時間足不整合は拒否します。共通判定クラスは従来の2モードも保持しますが、このEAのH1・`MTF_3in3`では選択できません。

`abs(Close[1] - H1 EMA200[1])`と50.0 pips上限の比較結果は診断用に記録しますが、現行H1のエントリー可否は制限しません。H4・D1のEMA200距離は判定しません。

### 7.2 H1で条件に使用しない表示値

次は表示・診断には使用しますが、H1エントリーの可否を直接制限しません。

- H1最新ZigZagポイントの確定・未確定
- H1構造ランク`S`、`A`、`B`、`C`、`EXCEPTION`
- 構造表示の`LATE`、`DIR`
- `Close[1]`とH1 EMA200[1]の絶対距離
- H4のCloseとEMA200の距離

構造ランクはH1・H4の同じ波動条件を使用します。短い3波の後の第5波は正常構造として評価し、H1または上位足が第5波の場合は`LATE`を付けます。構造表示そのものは、引き続きエントリー可否を直接制限しません。

## 8. H1のW1確認

### 8.1 確認対象

W1確認は、MN1～H1の本解析に含まれるW1を使用します。独立したW1確認専用スナップショットは取得しません。方向条件と診断結果で同じW1を参照します。

- W1方向：形成中W1バーの短・中・長Stochastic 3本の多数決
- W1 EMA200：確定足の終値位置と直近2回連続の上昇・下降による判定（7.1と同じ共通条件）

W1方向はElliott Waveの上昇・下降方向ではありません。

### 8.2 固定モードと方向ゲートの違い

W1追加確認は`OBSERVE_ONLY`固定で、W1方向またはW1 EMA200方向が一致するかを診断として記録するだけです。ただし、別の共通方向ゲートがW1～H1一致と「MN1またはW1 EMA200」を必須にするため、W1分析の取得不能・不正値やW1方向不一致でエントリーできるという意味ではありません。方向ゲートを通過しなければ初回シグナル回数も消費しません。

旧`OFF`／`DIRECTION_OR_EMA200`／`DIRECTION_AND_EMA200`は共通クラスの互換値として残りますが、このEAのinputでは選択できません。

### 8.3 診断状態

| 状態 | 意味 |
|---|---|
| `STRONG` | W1方向とW1 EMA200が両方一致 |
| `DIRECTION_ONLY` | W1方向が一致し、W1 EMA200が`NONE` |
| `EMA_CONFLICT` | W1方向が一致し、W1 EMA200が反対 |
| `EMA_ONLY` | W1方向が反対で、W1 EMA200だけ一致 |
| `REJECT_NONE` | W1方向が反対で、W1 EMA200が`NONE` |
| `REJECT` | W1方向とW1 EMA200がともに不一致 |
| `UNAVAILABLE` | W1スナップショットを取得できない |
| `INVALID` | W1方向またはEMA200フラグが不整合 |
| `OFF` | W1確認を無効化 |
| `NOT_APPLICABLE` | H1以外など未適用 |

保存列とViewer表示の詳細は[ZigZagElliotアラートデータベース仕様書](../Database/ZigZagElliotAlertDatabase.md)を参照してください。

## 9. M15・M5の`MTF_3in3`差分

M5はv1.10から、H1と共通の`Mtf3In3HigherTimeFrameDecision`による上位足フィルタを必須とします。M5方向を基準に、W1・D1の分析方向一致、MN1分析方向またはW1 EMA200の同方向一致、D1 EMA200の同方向一致が必要です。M5固有の分析方向条件等とANDで適用し、Signal Count加算前に判定します。上位足の波動番号や確定状態は問いません。

M5はv1.14から、分析方向をW1＝D1＝M15＝M5、かつH4またはH1がM5と同方向とします。H4・H1が両方同方向でも許可し、両方逆方向なら拒否します。両足の分析データは必要です。EMA200は引き続きD1・H4・H1・M15・M5の5足すべてがM5方向と一致することを要求します。

M5・MTF_3in3もMN1からハンドルと本解析を準備します。上位足の履歴不足・分析失敗ではエントリーしません。分析開始足の変更により波動やZigZag由来SLが変わる場合があります。初回処理・再試行・注文・決済の順序は維持します。M15と他戦略は対象外です。

| 項目 | M15 | M5 |
|---|---|---|
| 対象波 | H4、H1、M15が`1`または`3` | M5主波が`1`・`3`・`A`・`C`（H1・M15の波動番号は制限なし） |
| ZigZag確定 | 現在足の確定を要求 | 現在足の確定を要求 |
| EMA200 | 上位2足・上位1足・現在足の共通条件 | D1・H4・H1・M15・M5がすべてM5方向と一致（v1.11以降） |
| EMA200距離 | 25 pips以内 | v1.12から制限なし（診断のみ） |
| 追加条件 | なし | M5第3波・C波のFEが161.8%以下 |
| 表示波重複制限 | なし | input有効時、同一H1表示波へ1回 |
| `isSendMail`判定値 | `false` | `true`（EA自身は実送信しない） |

M5はv1.15から、元H4・H1の片方だけがM5と逆方向の場合、その足の方向を補正した別の`ElliotAll`をMN1からM5まで生成してから`isJudge()`を実行します。両方一致は元の分析を使用し、両方逆方向は拒否します。`selectJudgmentElliotAll()`で判定用分析を1回選択して現在足・上位足・最新点などを一括設定し、分析方向条件、EMA200・GMMA・Spread・通貨強弱、Wave方向・通常点・主波・FEを同じ採用分析で判定します。指標値は元の観測値をコピーしています。新規エントリーの損切りも同じ採用分析の`lossCut.lc5`を使用します。Signal Countの識別キー、H1表示波の重複キー、分析CSVと通常版ZigZagElliotの既存DB分析列は別に保持した元分析を使用します。決済判定は補正を選択せず元分析を使用します。上位足の許可波動番号は追加しません。

補正では元のOHLC・Oscillatorを保持し、方向変更をH4またはH1だけに限定して、下位足をM5まで再分析します。全7足の直近2本のOHLC・バー時刻を再分析前後に照合し、変更・取得不能・再分析失敗時はエントリーを見送ります。過去履歴全体の固定再計算ではありません。元のM5波動で先に候補を除外せず、最終判定通過後のCount加算→FE判定という既存順序を維持します。通常版ZigZagElliotのAlert DBには補正前後を追加保存しますが、MstngEaの保存経路には追加しません。既存のAlert検証CSVなどの分析値・損切り欄は元分析のままなので、補正採用時の新規注文SLとは異なる場合があります。

通常版`ZigZagElliot`のM5チャートアラート文字は採用分析を使用し、補正時に`[H1補正]`または`[H4補正]`を付けます。MstngEaは内部戦略のチャート描画を実行しないため、この変更はEA自身のシグナル表示には適用しません。EAが使用する`alertText`と既存分析出力は元分析を維持します。通常版M5のメールは、補正時にチャート文字と同じアラート件名を使用し、共通情報・方向変更概要に続けて補正後全体（判定・損切りに採用）と補正前全体（比較用）を記載します。両方とも損切りと全7足の同じ項目を含み、実送信とメール検証ファイルで件名・本文を共有します。補正なしは従来の1セットです。MstngEa自身は引き続きメールを送信しません。

M5はv1.13から最新主波ラベルだけで1・3・A・C波を許可します。副次波ラベルは使用せず、`C.iii`はC波として判定します。3波・C波はFEが有効な正数で、小数1桁へ丸めて161.8%以下であることが必要です。未取得・無効値・0以下は拒否し、上限ちょうどは許可します。1波・A波はFE制限なしです。入口と最終Entry判定に同じM5専用波動判定を使用します。FE拒否コードは3波が`M5_ELLIOT3_FE_REJECTED`、C波が`M5_ELLIOTC_FE_REJECTED`です。

H1はEMA200距離の50 pips比較結果を診断用にのみ保存します。M15は25 pips以内をエントリー条件に使用します。M5はv1.12から25 pipsの距離制限を一旦無効にし、距離と上限比較結果の計算・記録のみ維持します。EMA200方向の5足一致は引き続き必須です。

M15の共通EMA200条件では、上位2足はエントリー方向または`NONE`、上位1足と現在足はエントリー方向を要求します。M5はv1.11からH4の同方向一致を追加し、H1のNONE許容を廃止します。5足のいずれかがNONE・逆方向・取得不能・フラグ／ラベル／時間足不整合なら拒否します。

`InpH1DisplayWaveEntryLimitEnabled`は名称にH1を含みますが、現在の実装で重複制限するのはM5エントリーです。

## 10. 発注仕様

### 10.1 新規注文

- 成行注文
- 既定ロット`0.01`
- ロットは`SYMBOL_VOLUME_MIN`、`MAX`、`STEP`へ正規化
- 許容deviationは10 points固定
- brokerのfilling modeに合わせる
- 固定TPは設定しない
- 注文コメントには戦略名を使用

### 10.2 初期ストップロス

初期SLは、現在足の1つ前のZigZag基準点から損失側へ5 pipsの`lossCut.lc5`です。M5で補正分析を採用した場合は補正後の値を使用し、補正不要の場合は元分析の値を使用します。

- BUY：基準点から5 pips下
- SELL：基準点から5 pips上

正のSLが市場価格の反対側にない、またはbrokerの`SYMBOL_TRADE_STOPS_LEVEL`を満たさない場合は注文を拒否します。SL値が0以下の場合は、現行実装ではSLなしの注文を許可します。

補正後SLの適用は新規注文が対象です。保有中ポジションのSL更新・トレーリング・決済ロジックは変更しません。新規ポジションの初期リスクと利益戻し状態は、実際のポジションSLから従来どおり取得します。取引結果CSV・決済結果CSVに独立したSL列はありません。

### 10.3 Magic Numberとポジション範囲

Magic Numberは次を連結して生成します。

- EAコード`11`
- 基軸通貨コード
- 決済通貨コード
- 時間足コード
- 戦略コード

自EAポジションは「同一シンボルかつ同一Magic Number」で判定します。他Magicの手動・他EAポジションはMstngEaの保有判定に含めません。

ヘッジ口座で同じシンボル・Magic Numberのポジションが複数ある場合、最初に見つかった1件だけを管理します。この構成で複数ポジションを同時保有する運用は非対応です。

## 11. 決済・利益保護

### 11.1 優先順位

既定の`LEGACY`設定での優先順位は次のとおりです。

1. broker側の初期SLまたは移動後SL
2. 毎ティックの建値移動
3. 毎ティックの利益戻し決済
4. 新規バー時の戦略決済

EAは固定TP、時間切れ、金曜クローズ、EMA200反転、Elliott完了だけを理由とする決済を行いません。

### 11.2 建値移動

本項は`LEGACY`の仕様です。`ZIGZAG_TRAIL_ONLY`ではinput値にかかわらず無効化します。

初期リスクを`R = |建値 - 初期SL|`として判定します。

- BUYはBid、SELLはAskで到達を判定
- 既定では`1.0R`到達で発動
- BUYはSLを建値`+1 pip`へ移動
- SELLはSLを建値`-1 pip`へ移動
- すでに同等以上に保護されている場合は変更しない

利益戻し決済を併用するライブ運用では、初期状態を永続化できるまで建値移動を保留します。先にSLを建値へ移動して初期リスクを失うことを防ぐためです。Testerでは状態Storeが無効でも保存成功相当として扱い、メモリ状態の初期化後に建値移動を管理します。

### 11.3 利益戻し決済

本項は`LEGACY`の仕様です。`ZIGZAG_TRAIL_ONLY`ではinput値にかかわらず無効化します。

利益戻し決済は価格幅ではなく、`POSITION_PROFIT`の最大値に対する戻し率で判定します。

- 既定では価格が`1.5R`へ到達すると監視を有効化
- 有効化後も最大含み益を更新
- `最大含み益 - 現在含み益 >= 最大含み益 × 30%`で全量成行決済を要求
- 決済理由は`PROFIT_RETRACEMENT`
- 部分利確を能動的には行わない

brokerが決済を受け付けても同一`POSITION_IDENTIFIER`が残っている場合は状態を削除せず、1秒後以降に決済確認・再試行を行います。部分約定や外部部分決済で数量が減った場合は、最大含み益を残存数量比で補正します。

### 11.4 戦略決済

新規バー時に、現在足のGMMAクロス継続が保有方向と反対へ2段階以上進んだ場合に全量成行決済を要求します。

- BUY保有：GMMA cross countが`-2`以下
- SELL保有：GMMA cross countが`+2`以上
- GMMA参照shiftは0で、形成中の新規バーを含む

H1では、W1確認、EMA200、Elliottラベル、D1・H4方向、通貨強弱を決済時に再判定しません。決済CSVのreasonは戦略名で、既定戦略では`MTF_3in3`です。

`ZIGZAG_TRAIL_ONLY`では、反対GMMAを含む戦略決済の判定結果を成行決済に使用しません。

### 11.5 H1 ZigZagトレイル専用モード

`InpH1PositionManagementMode=H1_POSITION_MANAGEMENT_ZIGZAG_TRAIL_ONLY`は、H1チャートかつ`STRATEGY_TYPE_MTF_3IN3`だけで使用できます。他の時間足または戦略で選択すると初期化を拒否します。既定の`H1_POSITION_MANAGEMENT_LEGACY`および他の時間足・戦略の動作は変更しません。

このモードでは、エントリー時の現行初期SLを維持し、建値移動、利益戻し決済および反対GMMAによる成行決済を無効化します。その後は、新しいH1バーごとに次の条件をすべて満たす場合だけSL候補を作成します。

- 最新点と1つ前の点が取得でき、価格と時刻が有効
- 両ポイントが`isAddedPoint=false`
- 両ポイントが確定H1上にあり、`barIndex>=1`
- 1つ前の点が最新点より古く、ポジションのエントリー時刻より後
- BUYは「1つ前が谷、最新が山」、SELLは「1つ前が山、最新が谷」
- 候補SLが現在SLより最小価格刻み1tick以上利益側

最新点は1つ前のポイントが確定したことの確認にだけ使い、実際のSL基準には1つ前のポイントを使用します。既定バッファーは5 pipsです。

```text
BUY  : 1つ前の谷 - 5 pips
SELL : 1つ前の山 + 5 pips
```

候補SLはBUYでは下方向、SELLでは上方向へbrokerの最小価格刻みにそろえます。一度登録したSL候補は利益側にだけ更新し、損失側へ戻しません。

候補が`SYMBOL_TRADE_STOPS_LEVEL`と`SYMBOL_TRADE_FREEZE_LEVEL`の大きい方に1tickを加えた距離を満たさない場合、候補をpendingとして保持し、毎ティック、最短1秒間隔で再試行します。SL変更要求が失敗した場合も同様に再試行します。SLをbrokerへ設定する前に現在価格が候補を跨いだ場合は、reason=`H1_ZIGZAG_TRAIL_CROSSED`で全量成行決済を要求します。この成行決済を開始したH1バーではエントリー判定をスキップするため、同じバーで再エントリーしません。

## 12. 利益戻し状態の永続化

本章は`LEGACY`で利益戻し決済を有効にした場合の仕様です。`ZIGZAG_TRAIL_ONLY`では利益戻し状態を使用しません。

### 12.1 有効範囲

永続化はライブ運用で有効です。Strategy Testerでは無効化し、メモリ上だけで利益戻しと建値移動を管理します。

保存先はCommonフォルダです。

```text
MstngEa\Trades\State\ProfitRetracement\
  MstngEa_<server>_<login>_<symbol>_<timeframe>_<magic>_profitRetracementV1.state
```

ファイルはアカウントサーバ、ログイン、シンボル、時間足、Magic Numberごとに分離します。スキーマバージョンは`1`です。

### 12.2 保存内容

| 項目 | 用途 |
|---|---|
| `position_identifier` | ポジションの安定識別子 |
| `position_ticket` | 現在チケットの診断・更新 |
| `open_time_msc` | ポジション開始時刻 |
| `is_buy` | 売買方向 |
| `open_price` | 建値 |
| `initial_stop_loss` | 初期SL |
| `position_volume` | 最終確認数量 |
| `best_price` | BUYの最高BidまたはSELLの最安Ask |
| `max_floating_profit` | 最大含み益 |
| `initial_risk_distance` | 初期Rの価格幅 |
| `initial_risk_available` | 初期Rを利用できるか |
| `activated` | 利益戻し監視開始済みか |
| `configured_start_r` | 状態保存時の開始R |
| `configured_rate` | 状態保存時の戻し率 |

ファイルにはaccount、server、symbol、timeframe、magicおよび更新サーバ時刻も保存し、復元時にスコープと形式を検証します。

### 12.3 書き込み方式

- UTF-16の一時ファイルへ全量を書き込む
- `FileFlush()`後に書込バイト数を確認する
- 一時ファイルを確定ファイルへ置換する
- 最大利益だけの高頻度更新は通常1秒以内の連続書込を抑制する
- 初期化、ticket・数量・有効化状態の変更、設定変更、EA終了時は強制保存する

### 12.4 復元と整合

復元状態は次を満たす場合だけ現在ポジションへ適用します。

- `POSITION_IDENTIFIER`が一致
- BUY/SELL方向が一致
- 建値差が2 points以内
- ファイルのschema、スコープ、数値、真偽値、初期リスクが有効

ticketだけが変わった場合は同じ状態を継続します。数量が減った場合は最大含み益を数量比で縮小し、数量が増えた場合は別状態として初期化します。保存時と現在の開始Rが異なる場合は、保存済み最良価格で`activated`を再判定します。

通常の決済処理では、ポジション消滅を確認してからメモリ状態、確定ファイル、一時ファイルを削除します。利益戻し機能をOFFにした場合は保有中でも状態を削除し、復元ファイルが現在ポジションと一致しない場合は旧ファイルを削除して現在ポジションの状態を再初期化します。EA終了時は状態を削除せず、最終状態を強制保存します。

### 12.5 エラー時の動作

- 既存ファイルの一時的な読込失敗時は、そのファイルを現在SLの値で上書きしない
- 同期できるまで建値移動と利益戻し決済を保留する
- 戦略の新規バー処理とGMMA決済は継続する
- 初期状態を一度も保存・復元できていない間は建値移動を保留する。初期状態がすでに永続化済みなら、後続の保存失敗後も建値移動は動作し得る
- 初回同期後の保存失敗では、メモリ内の初期Rが有効なら利益戻し決済自体は継続し得る
- 状態ファイルがなく、SLなし、またはSLが正しい損失側にない場合（BUYは`SL < 建値`、SELLは`SL > 建値`を満たさない場合）は、初期Rを推測せず`UNAVAILABLE`にする
- 保存・復元エラーはパネルの`Error`と運用ログへ出力する

パネルの`TrailExit`状態は主に次を表示します。

| 表示 | 意味 |
|---|---|
| `OFF` | 利益戻し決済を無効化 |
| `READY` | 初期Rを保持し、開始R待ち |
| `ACTIVE` | 開始R到達後、戻しを監視中 |
| `PERSIST ERROR` | 初期状態を保存できていない |
| `UNAVAILABLE` | 初期Rを復元できない |

### 12.6 永続化の限界

- EAまたはターミナル停止中に到達した最大価格・最大含み益は観測できない
- FILE_COMMONの同一状態ファイルに対する複数EAインスタンスの同時書込は想定しない
- 状態ファイルは利益戻し管理用であり、取引履歴DBではない

状態Storeの単体検証用Scriptは[ProfitRetracementStateStoreSmokeTest.mq5](../../Scripts/Mstng/ExpertAdvisor/Common/ProfitRetracementStateStoreSmokeTest.mq5)です。

## 13. 通貨強弱フィルタ

通貨強弱フィルタは既定で無効です。有効にすると、Elliott候補判定の前に次を要求します。

- 指定されたDB・Profile・票ウェイト方式のレコードを取得できる
- レコードの対象M5時刻が今回の判定対象M5時刻と完全一致する
- BUYは長中期と中短期の順位差がともに正
- SELLは長中期と中短期の順位差がともに負
- 同順位、方向混在、欠損、古い時刻、取得エラーは不通過

ライブでは、新規バーの分析時点で対象M5レコードがまだ保存されていない場合、同じチャートバー・同じM5内だけ再取得を試みます。Testerではこの保存待ち再試行を行いません。

通貨強弱DBのファイル分割、Profile、Run検索および計算方式は[通貨強弱データベース仕様書](../Database/CurrencyStrengthDatabase.md)を参照してください。

## 14. 表示・メール・ログ

### 14.1 チャート表示

ステータスパネルには次を表示します。

- 稼働状態、シンボル、時間足、戦略、ロット
- スプレッド、Magic Number、ポジション、SL、含み益
- JST、サーバ時刻
- `BreakEven`の設定と`READY`／`DONE`
- `TrailExit`の設定、状態、最大含み益、現在含み益
- 最終ActionとError

`ZIGZAG_TRAIL_ONLY`では、`BreakEven`へ`OFF / H1 ZIGZAG ONLY`を表示します。`TrailExit`は`ZIGZAG ONLY / <buffer>p`に続けて、未保有の`WAIT POSITION`、候補待ちの`MONITORING`、SL反映待ちの`PENDING`を表示します。

Elliott情報パネルには、戦略が保持する時間足別の方向、Oscillator、Stochastic、GMMAおよびElliottラベルを表示します。エントリー判定成立時は、発注前にチャートへシグナルテキストを描画します。注文が拒否された場合も描画は残ります。

### 14.2 メール

H1・M5戦略のエントリー判定成立時には`isSendMail = true`が設定されます（M5は2026-09-13に送信対象へ変更）。ただしMstngEaの戦略Adapterは内部戦略を描画・メール実行なしで生成し、MstngEa自身にも`Mail::sendMail()`呼び出しがありません。

したがって、現行MstngEaは実メールを送信しません。`isSendMail`は検証結果上の診断フラグです。

### 14.3 運用ログと取引CSV

すべてCommonフォルダへ保存します。

| 種別 | 相対パス |
|---|---|
| 運用ログ | `MstngEa\Logs\MstngEa_<symbol>_<timeframe>.log` |
| 取引CSV | `MstngEa\Trades\MstngEa_<symbol>_<timeframe>_<magic>.csv` |
| 決済専用CSV | `MstngEa\Trades\MstngEa_<symbol>_<timeframe>_<magic>_close_only.csv` |
| 保有中の分析文字列（一時ファイル） | `MstngEa\Trades\State\MstngEa_<symbol>_<timeframe>_<magic>_entryCsvText.txt` |

取引CSVと決済専用CSVの列は次のとおりです。

```text
jst_time,server_time,symbol,timeframe,magic,strategy,action,side,
volume,price,position_ticket,deal_ticket,profit,reason,entry_csv_text
```

`profit`はEA成行決済では発注直前の`POSITION_PROFIT`です。broker約定後の手数料、swap、feeを含む確定net損益とは限りません。

3つの戦略アダプタは、エントリー条件を満たした場合（`isEntry=true`）だけ、補正前の元分析から取引用の詳細CSV文字列を作成します。`InpMtf3In3AlertCsvEnabled`は検証CSV専用の設定です。既定の`false`でも次の記録は残ります。

| 処理 | 分析文字列の扱い |
|---|---|
| 新規注文の成功応答 | `TradeExecutor.openPosition`が文字列を`_entryCsvText.txt`に保存します。取引CSVの`OPEN`行では`entry_csv_text`は空です。 |
| EAによる成行決済・SL約定の検出 | 一時ファイルを読み、取引CSVと決済専用CSVの`CLOSE`行の`entry_csv_text`に同じ内容を記録してから、一時ファイルを削除します。 |
| エントリーなし | 取引用の文字列生成を省きます。アラート検証が有効な場合は、下記の条件で検証CSVに記録します。 |

H1・`MTF_3in3`の`entry_csv_text`には、MN1・W1を含む分析CSVを引用済みの1フィールドとして保存します。取引CSV／決済CSVの外側15列と検証CSVの80列は変更しません。`ElliotAllFile`の複数足列数契約はこのEAの保存経路では使用しません。

### 14.4 `MTF_3in3`検証CSV

`InpMtf3In3AlertCsvEnabled = true`の場合、`isAlert = true`の候補を80列の検証CSVへ保存します。V4でH1方向一致診断8列を追加しています。最終列の`elliot_csv_text`には同じ判定の取引用文字列を再利用します。エントリーを伴わないアラートなどで未生成の場合は、検証CSVの出力時に元分析から作成します。

```text
Logs\Mtf3In3AlertValidation\MTF3IN3_ALERT_V4\<date>_<symbol>_<timeframe>.csv
```

Strategy Testerの最適化中は複数Agentの同時書込を避けるため出力しません。

### 14.5 通常版ZigZagElliotのAlert DBとの関係

通常版ZigZagElliotのAlert DBはschemaVersion 7で、元分析を既存領域へ保持し、補正採用時の全7足・各足の最新Waveポイント・補正メタデータを同じ`alert_id`へ一括保存します。新規記録は`NONE`または`APPLIED`、補正情報のない旧行は`UNRECORDED`です。重複保存では最初の全体を保持します。元と採用後のSLは分析時点の候補であり、brokerの実SLとは区別します。既存親Alertの判定結果列は採用分析、既存アラート文字・SL・時間足・ポイントは元分析という意味を維持します。

追加先は`zigzag_elliot_alert_corrections`、`zigzag_elliot_alert_corrected_timeframes`、`zigzag_elliot_alert_corrected_points`です。元の`signalReferencePointTime`を比較キーとして維持し、補正基準点は`correctedReferencePointTime`へ分離します。採用後のアラート文字は追加メタデータ、元の文言は親Alertの`alert_text`へ保持します。元・補正後の`getText()`全文も保存します。保存対象は`isAlert`成立時であり、`isJudge()`拒否は対象外です。

この追加はMstngEaの取引CSV・決済CSV・Alert検証CSV・利益戻し状態ファイルを変更しません。H1/M5観測DBも対象外です。Viewerの補正前後比較表示は未対応です。詳細は[ZigZagElliot仕様書](../Indicator/ZigZagElliot/ZigZagElliot.md)を参照してください。

## 15. Strategy Testerとの差異

| 項目 | ライブ | Strategy Tester |
|---|---|---|
| 利益戻し状態ファイル | Commonへ保存・復元 | 無効。メモリ内のみ |
| 通貨強弱DB待ち再試行 | 同一M5内で実施 | 実施しない |
| 通貨強弱DBフォルダ | inputに従う | 有効時はCommon必須 |
| `MTF_3in3`検証CSV | input有効時に出力 | 単独runでは出力、最適化では省略 |
| 建値移動・利益戻し | 毎ティック | Testerが生成したティックごと |

建値移動と利益戻し決済はティック依存です。「始値のみ」などティックの少ないモードでは、ライブまたは「実ティックに基づく全ティック」と結果が変わる可能性があります。

## 16. 運用上の注意

- EA装着直後は次の新規バーまでエントリー・戦略決済を行わない
- 同一シグナルは通常1回だけ評価され、注文拒否後の自動再発注はない
- 同一シグナル回数とM5表示波の重複情報は再起動でリセットされる
- 固定TPはないため、EA停止中に機能する利益保護は最後にbrokerへ設定済みのSLだけ
- H1 ZigZagトレイルのpending候補はメモリ内だけに保持する。EAを再起動すると未反映候補を失い、既にbrokerへ設定済みのSLは残るが、失った候補は次の新規H1バーまで再評価されない
- H1 ZigZagトレイルで設定したSLがbroker側で約定した場合、取引CSVと決済専用CSVのreasonは`H1_ZIGZAG_TRAIL`ではなく`STOP_LOSS`になる
- 利益戻し決済はEA稼働中の観測値に依存する
- `LEGACY`のGMMA戦略決済はshift 0のため、新規バーの形成中値を含む
- 入力R倍率、戻し率、ロットには十分な範囲検証がない
- 同一シンボル・Magic Numberの複数ポジションは管理しない
- ネッティング口座で同一シンボルに他Magicの手動・他EAポジションがある場合、新規成行によって既存ポジションを増減・相殺・反転させる可能性がある。MstngEaは口座モードや他Magicポジションを発注前に拒否しない
- 発注結果の`DONE_PARTIAL`と`PLACED`も受付成功として扱う。利益戻し決済は残存ポジションを再確認するが、通常の戦略決済は同じpending管理を持たない
- 手動決済や他EAによる決済は、`DEAL_REASON_SL`以外では決済CSVとチャート損益表示の対象にならない
- Magic Numberの通貨コード対象外通貨はコード0となり、組み合わせによっては衝突する可能性がある
- JST表示はOANDAのサーバUTC+2／+3と夏時間規則を前提とする
- `TradeTimeInfo`の時刻情報は分析・ログに含まれるが、現行MstngEaには金曜やロールオーバーの強制決済条件がない

## 17. 実装参照

| 領域 | 実装 |
|---|---|
| EAエントリーポイント・input | [MstngEa.mq5](../../Experts/MstngEa.mq5) |
| ティック・新規バー・決済制御 | [EaController.mqh](../../Include/MstngEa/App/EaController.mqh) |
| 設定 | [EaConfig.mqh](../../Include/MstngEa/Config/EaConfig.mqh) |
| 戦略生成 | [StrategyFactory.mqh](../../Include/MstngEa/App/StrategyFactory.mqh) |
| 既定戦略Adapter | [ExpertAdvisorMtf3In3Adapter.mqh](../../Include/MstngEa/Strategy/ExpertAdvisorMtf3In3Adapter.mqh) |
| H1 `MTF_3in3` | [ExpertAdvisorMtf3In3H1.mqh](../../Include/Mstng/ExpertAdvisor/Strategy/ExpertAdvisorMtf3In3H1.mqh) |
| M15 `MTF_3in3` | [ExpertAdvisorMtf3In3M15.mqh](../../Include/Mstng/ExpertAdvisor/Strategy/ExpertAdvisorMtf3In3M15.mqh) |
| M5 `MTF_3in3` | [ExpertAdvisorMtf3In3M5.mqh](../../Include/Mstng/ExpertAdvisor/Strategy/ExpertAdvisorMtf3In3M5.mqh) |
| D1方向一致戦略 | [ExpertAdvisorMTF_3in3_BuySellD1.mqh](../../Include/Mstng/ExpertAdvisor/ExpertAdvisorMTF_3in3_BuySellD1.mqh) |
| Oscillator `±3`戦略 | [ExpertAdvisorMTF_BuySellCount3.mqh](../../Include/Mstng/ExpertAdvisor/ExpertAdvisorMTF_BuySellCount3.mqh) |
| W1確認判定 | [H1W1ConfirmationDecision.mqh](../../Include/Mstng/ExpertAdvisor/H1/H1W1ConfirmationDecision.mqh) |
| 共通H1固定方針 | [Mtf3In3H1Policy.mqh](../../Include/Mstng/ExpertAdvisor/Entry/Mtf3In3H1Policy.mqh) |
| H1ポジション管理モード | [H1PositionManagementMode.mqh](../../Include/MstngEa/Config/H1PositionManagementMode.mqh) |
| H1 ZigZagトレイル判定 | [H1ZigZagTrailDecision.mqh](../../Include/MstngEa/Strategy/H1ZigZagTrailDecision.mqh) |
| 共通エントリー・決済判定 | [AbstractExpertAdvisor.mqh](../../Include/Mstng/ExpertAdvisor/AbstractExpertAdvisor.mqh) |
| 発注 | [TradeExecutor.mqh](../../Include/MstngEa/Trade/TradeExecutor.mqh) |
| ポジション取得 | [PositionService.mqh](../../Include/MstngEa/Trade/PositionService.mqh) |
| 利益戻し状態 | [ProfitRetracementState.mqh](../../Include/MstngEa/Domain/ProfitRetracementState.mqh) |
| 利益戻し状態Store | [ProfitRetracementStateStore.mqh](../../Include/MstngEa/Persistence/ProfitRetracementStateStore.mqh) |
