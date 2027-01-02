//+------------------------------------------------------------------+
//|                                                 ZigZagElliot.mq5 |
//|                                  Copyright 2025, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

/**
 * ENTRY判定条件：通常版ZigZagElliot（H1 → M15 → M5 → M1）。
 * 【固定】は通常版の固定条件、【設定可能】はinputで変更できる条件。ON/OFFは初期値を示す。
 * 各項目は比較しやすい順に記載しており、コードの実行順ではない。
 *
 * ■ 読み方・共通ルール
 * ・売買方向の基準は、補正前の現在足のエリオット方向（買い／売り）。
 * ・「シグナル成立」は方向・波動・GMMA等の基本判定を通過した状態。
 *   「ENTRY成立」は対象回数のシグナルが、各足の追加条件も通過した状態。
 *   シグナル成立だけではENTRYにならない。このインジケーター自体は発注しない。
 * ・回数は補正前の現在足の基準ポイント（getLatestPoint2）の時刻と売買方向で管理する。
 *   通常版では初回シグナルだけをENTRY判定の対象とする。
 * ・ZigZag追加点：現在足は不可。採用分析の直上足からD1までは合計1足まで（設定変更可）。
 *   上限超過では初回を消費せず次の現在足で判定する。方向補正の足数とは別に数える。
 * ・上位足補正：元のH4・H1の実測EMA200がともに現在足の売買方向と一致する場合のみ許可。
 *   逆方向の1～2足をまとめて現在足方向に補正し、上位から現在足まで一度だけ再分析する。
 *   逆方向が3足以上、EMA200が逆方向・NONE・未取得の場合は補正しない。
 *   補正後も全条件を満たすこと。実測のEMA200・GMMAは補正で書き換えない。
 * ・EMA200の「方向一致」は既存のEMA200判定値との一致を指す。方向不明・取得失敗は不可。
 * ・通貨強弱を条件に使う場合、有効かつ対象時刻に一致するDB順位が必要。
 *   買いの方向一致：基軸通貨が決済通貨より強い。売りは逆。同順位は一致としない。
 * ・H1値幅注意【初期ON】は全時間足でP50を使う。注意をOFFにしてもENTRY制限は有効。
 * ・通常版M1・M5の背景は準備（ZigZag・GMMA待ち）とENTRYを青／赤の濃淡で表示する。
 *   H1値幅制限による見送りだけは暗いオレンジ、その他の見送り・未成立は黒。
 *
 * ■ H1エントリー条件
 *
 * 【方向一致・補正】設定可能：補正ON
 * ・元H1を基準にD1・H4のうち逆方向の2足まで補正し、採用したD1・H4・H1の売買方向が一致。
 * ・補正OFFでは元分析で一致が必要。MN1・W1は参考表示のみ。
 *
 * 【エリオット波動】固定
 * ・採用したD1・H1の波動方向も売買と一致。買いは▲、売りは▼。
 * ・H1の主波は第1波・第3波・第5波。副次波の有無・番号とD1・H4の波番号は制限しない。
 *
 * 【EMA200】固定
 * ・H4・H1の実測EMA200方向が売買方向と一致。D1のEMA200方向・現在足とEMA200の距離は制限しない。
 *
 * 【GMMA】固定
 * ・H1のトレンド・クロス継続値が、買いは両方2以上、売りは両方-2以下。
 *
 * 【通貨強弱】設定可能：ON
 * ・長中期だけを使用し、買いは基軸通貨が決済通貨より強いこと。売りは逆。
 *
 * 【ポイント・スプレッド】固定
 * ・H1の最新ZigZagポイントが追加点ではないこと。スプレッド5pips以下。
 *
 * 【エントリー回数】固定
 * ・上記を満たした元H1の基準ポイント時刻・売買方向ごとの初回シグナルが対象。
 *
 * 【H1値幅によるENTRY制限】H1用定数：ON／P50
 * ・採用した同方向のH1親波（1・3・5）の区間全体を、銘柄・親波番号別の通常pipsで比較する。
 * ・P50以上なら初回を消費してアラートを残し、ENTRYを見送る。保存時はH1_RANGE_REJECTEDを記録する。
 * ・対象外・統計不明は制限しない。
 *
 * 【H4注意】固定
 * ・H4親波の値幅が参考P50以上、または副次波がv超の場合は注意表示。ENTRYは制限しない。
 *
 * ■ M15エントリー条件
 *
 * 【方向一致・補正】設定可能：補正ON
 * ・D1・H4・H1のうち、元M15と逆方向の2足まで補正可能。
 * ・採用分析ではD1・H4・H1・M15がすべて同方向。補正OFFでは元分析で一致が必要。
 *
 * 【エリオット波動】固定
 * ・H1・M15の主波がそれぞれ第1波・第3波・第5波。副次波の有無は問わない。
 * ・採用したD1の波動方向も売買と一致。買いは▲、売りは▼。D1・H4の波番号は制限しない。
 *
 * 【EMA200】H1固定・H4はM15用定数でON
 * ・H1・H4の実測EMA200方向が売買方向と一致。不一致・NONE・取得不可では初回を消費しない。
 *
 * 【GMMA】固定
 * ・M15のトレンド・クロス継続値が、買いは両方2以上、売りは両方-2以下。
 *
 * 【通貨強弱】設定可能：ON
 * ・長中期・中短期の両方で、買いは基軸通貨が決済通貨より強いこと。売りは逆。
 * ・同順位・欠損・不正・対象時刻の不一致は通過不可。
 *
 * 【ポイント・スプレッド】固定
 * ・M15の最新ZigZagポイントが追加点ではないこと。スプレッド5pips以下。
 *
 * 【エントリー回数】固定
 * ・元M15の基準ポイント時刻・売買方向ごとの初回シグナルが対象。
 *
 * 【H1値幅によるENTRY制限】M15用定数：ON／P50
 * ・採用した同方向のH1親波（1・3・5）の通常pipsが銘柄・親波番号別の閾値以上なら、
 *   初回を消費してENTRYを見送り、アラート保存時にH1_RANGE_REJECTEDを記録する。対象外・不明は許可。
 *
 * 【制限しない条件】
 * ・MN1・W1の方向、H1・H4以外のEMA200方向、EMA200との距離、FE上限、順位差の大きさ・増減。
 *
 * ■ M5エントリー条件
 *
 * 【方向一致・補正】固定：補正あり
 * ・D1・H4・H1・M15のうち、元M5と逆方向の2足まで補正可能。
 * ・採用分析ではD1・H4・H1・M15・M5がすべて同方向。
 *
 * 【エリオット波動】固定
 * ・M15・M5の主波が、それぞれ第1波・第3波・第5波のいずれか。
 * ・採用したD1のElliot波動方向（▲／▼）が売買方向と一致。買いは▲、売りは▼。
 * ・D1のBuySell補正は可能。補正時は再分析後の波動で確認し、D1の波番号・確定状態は制限しない。
 * ・M15・M5は副次波の有無を問わない。M15・M5のA波・C波は対象外。
 *
 * 【EMA200】H1固定・H4はM5用定数でON
 * ・H1・H4とも実測EMA200の方向一致がシグナル成立に必要。H4は補正前の実測値を使用。
 * ・H4が逆方向・NONE・取得不可なら初回シグナルを消費しない。
 *
 * 【GMMA】固定
 * ・M5のトレンド・クロス継続値が、買いは両方2以上、売りは両方-2以下。
 *
 * 【通貨強弱】設定可能：ON
 * ・長中期・中短期の両方で、買いは基軸通貨が決済通貨より強いこと。売りは逆。
 * ・同順位・欠損・不正・対象時刻の不一致は通過不可。
 *
 * 【ポイント・スプレッド】固定
 * ・M5の最新ZigZagポイントが追加点ではないこと。スプレッド5pips以下。
 *
 * 【エントリー回数】固定／H1表示波の回数制限のみ設定可能：OFF
 * ・元M5の基準ポイント時刻・売買方向ごとの初回シグナルが対象。
 * ・H1表示波の回数制限をONにすると、同じH1表示波での再ENTRYも禁止する。
 *
 * 【H1値幅によるENTRY制限】M5用定数：ON／P50
 * ・採用したH1親波（1・3・5）が売買と同方向で、親区間全体の通常pipsが銘柄・親波番号別の
 *   閾値以上なら初回を消費し、ENTRYを見送る。アラート保存時はH1_RANGE_REJECTEDを記録する。
 * ・対象外・統計不明の場合は制限しない。H1表示波の回数登録は値幅制限を通過した後に行う。
 *
 * 【制限しない条件】
 * ・H4・H1以外のEMA200方向、EMA200との距離、M5第3波のFE上限。
 *   FE未取得だけでは拒否しない。FE実測値の表示・保存は継続する。
 * ・通貨強弱の順位差の大きさ、端順位、順位差の増減方向。
 *
 * ■ M1エントリー条件
 *
 * 【方向一致・補正】設定可能：補正ON
 * ・M5は補正前から元M1と同方向が必要。
 * ・D1・H4・H1・M15のうち、元M1と逆方向の2足まで補正可能。
 * ・採用分析ではD1・H4・H1・M15・M5・M1がすべて同方向。
 * ・補正OFFでは、補正前から全6足の方向一致が必要。
 *
 * 【エリオット波動】固定
 * ・M5・M1の主波が、それぞれ第1波・第3波・第5波のいずれか。
 * ・採用したD1のElliot波動方向（▲／▼）が売買方向と一致。買いは▲、売りは▼。
 * ・D1のBuySell補正は可能。補正時は再分析後の波動で確認し、D1の波番号は制限しない。
 *
 * 【EMA200】H1固定・H4は通常版とMonitorの共通定数でON
 * ・H1・H4とも実測EMA200の方向一致がシグナル成立に必要。H4は補正前の実測値を使用。
 * ・逆方向・NONE・取得不可ではアラートを出さず、初回を消費しない。次のM1足でも判定する。
 * ・H1とH4のEMA200の上下関係は問わない。
 *
 * 【GMMA】固定
 * ・対象はM1の既存分析値（shift=0）のみ。M5 GMMAは条件に使用しない。
 * ・買い：M1のトレンド・クロス継続値が、両方2以上。
 * ・売り：M1のトレンド・クロス継続値が、両方-2以下。
 * ・M5 GMMAの表・DB表示は維持する。
 *
 * 【通貨強弱】設定可能：ON
 * ・中短期のみ。買いは基軸通貨が決済通貨より強いこと。売りは逆。
 * ・中短期の同順位・欠損・不正・対象時刻の不一致は通過不可。
 * ・長中期の方向・欠損は判定を妨げない。長中期は表示・メール・DB記録の参考情報。
 *
 * 【ポイント・スプレッド】固定
 * ・M1の最新ZigZagポイントが追加点ではないこと。スプレッド3pips以下。
 *
 * 【エントリー回数】固定
 * ・元M1の基準ポイント時刻・売買方向ごとの初回シグナルが対象。
 *
 * 【H1値幅によるENTRY制限】通常版・Monitor共通定数：ON／P50
 * ・採用したH1親波（1・3・5）が売買と同方向で、親区間全体の値幅が銘柄・親波番号別の
 *   閾値以上ならENTRYを見送る。通常pipsで比較し、対象外・統計不明の場合は制限しない。
 * ・見送りでも初回を消費し、アラートDB保存時はH1_RANGE_REJECTEDを記録する。
 * ・全期間統計を使うため、統計期間内の過去検証には判定時点より後のデータが含まれる。
 *
 * 【制限しない条件】
 * ・M15の波番号、H4・H1以外のEMA200方向、EMA200との距離、FE上限。
 * ・通貨強弱の順位差の大きさ、端順位、順位差の増減方向。
 *
 * ■ 実装の参照先（条件変更時は、この概要も更新する）
 * ・時間足別：Include/Mstng/ExpertAdvisor/ 配下。
 *   H1：ExpertAdvisorMtf3In3H1.mqh、M15：ExpertAdvisorMtf3In3M15Indicator.mqh。
 *   M5：ExpertAdvisorMtf3In3M5Indicator.mqhと基底のExpertAdvisorMtf3In3M5.mqh。
 *   M1：ExpertAdvisorMtf3In3M1Indicator.mqhと基底のExpertAdvisorMtf3In3M1.mqh。
 * ・共通判定：ExpertAdvisorMTF_3in3.mqh・AbstractExpertAdvisor.mqh。
 * ・設定適用：本ファイルのOnInit()・ZigZagElliotConfig.mqh・Mtf3In3AlertController.mqh。
 * ・仕様説明：Docs/Indicator/ZigZagElliot/ZigZagElliot.md。
 */
#property copyright "Copyright 2025, MetaQuotes Ltd."
#property link      "https://www.mql5.com"
#property indicator_chart_window

#property indicator_buffers 7
#property indicator_plots   7

#include <Mstng\Common\IndicatorMemoryTiming.mqh>
#include <Mstng\Common\MarketContext.mqh>
#include <Mstng\Database\DatabaseYear.mqh>
#include <Mstng\Database\ZigZagElliotDatabaseDefaults.mqh>
#include <Mstng\Draw\Chart\ElliotFitChartRange.mqh>
#include <Mstng\Draw\Info\DrawZigZagElliotInfoLayout.mqh>
#include <Mstng\Elliot\Profile\ZigZagElliotVersion.mqh>
#include <Mstng\Indicator\ZigZagElliot\Alert\Policy\ZigZagElliotEntryPolicy.mqh>
#include <Mstng\Indicator\ZigZagElliot\Alert\Policy\ZigZagElliotTimeFramePolicy.mqh>
#include <Mstng\Indicator\ZigZagElliot\Strength\ElliotStrengthDatabaseSettings.mqh>
#include <Mstng\Indicator\ZigZagElliot\ZigZagElliotConfig.mqh>
#include <Mstng\Indicator\ZigZagElliot\ZigZagElliotConfigValidator.mqh>
#include <Mstng\Indicator\ZigZagElliot\ZigZagElliotController.mqh>
#include <Mstng\Log\Logger.mqh>

#property version   ZIGZAG_ELLIOT_PROGRAM_VERSION

#property indicator_type1   DRAW_LINE
#property indicator_type2   DRAW_LINE
#property indicator_type3   DRAW_LINE
#property indicator_type4   DRAW_LINE
#property indicator_type5   DRAW_LINE
#property indicator_type6   DRAW_LINE
#property indicator_type7   DRAW_LINE

/**
 * 右側情報欄の表示幅。
 */
enum ElliotInfoWidth {
    ELLIOT_INFO_COMPACT,  // コンパクト（240px）
    ELLIOT_INFO_STANDARD  // 標準（280px）
};

/**
 * 副次波ラベルに添える親情報の表示範囲。
 */
enum ZigZagElliotParentInfoMode {
    ZZE_PARENT_HIDDEN = 0,        // 非表示
    ZZE_PARENT_LATEST_POINT = 1,  // 最新点のみ
    ZZE_PARENT_LATEST_WAVE = 2,   // 最新Wave内
    ZZE_PARENT_VISIBLE_RANGE = 3  // 表示範囲内
};

/**
 * 保存アラートの表示対象。指定RunでIDが0の場合は最新Runを使う。
 */
enum ZigZagElliotSavedAlertMode {
    ZZE_SAVED_ALERT_HIDDEN = 0,    // 非表示
    ZZE_SAVED_ALERT_SELECTED = 1,  // 指定Run／最新Run
    ZZE_SAVED_ALERT_ALL = 2        // 期間内の全Run
};

/**
 * 保存波動の表示とM5観測の参照元。
 */
enum ZigZagElliotSavedWaveMode {
    ZZE_SAVED_WAVE_HIDDEN = 0,  // 非表示
    ZZE_SAVED_WAVE_AUTO = 1,    // 自動（通常LIVE／テスターTESTER）
    ZZE_SAVED_WAVE_TESTER = 2   // TESTER記録
};

/** MTF_3in3アラート検証CSVの出力は無効に固定する。 */
const bool mtf3In3AlertCsvEnabled = false;

/** テスター用Elliott分析CSVの出力は無効に固定する。 */
const bool testerAnalysisCsvEnabled = false;

/** 通常版M1では通貨強弱の順位差増減を条件に使用しない。 */
const M1CurrencyStrengthGapDirectionMode m1CurrencyStrengthGapDirectionMode =
    M1_CURRENCY_STRENGTH_GAP_OFF;

/** M5は方向一致のみ。同順位を除外する最小差を保存用に固定する。 */
const int m5CurrencyStrengthMinimumRankDifference = ZZE_DEFAULT_M5_MIN_RANK_DIFFERENCE;

/** M5の増減方向はENTRY条件に使用しない。表示・メール用の集計は独立して継続する。 */
const bool m5LongMediumGapDirectionEnabled = false;

/** M15では順位差の増減方向をENTRY条件に使用しない。 */
const bool m15LongMediumGapDirectionEnabled = false;

/** H1・M15・M5・M1は個別設定を使い、その他の時間足では方向一致を条件にしない。 */
const bool currencyStrengthEntryFilterEnabled = false;

/** 通常版のアラート・通貨強弱・M5観測・補正DBはCommonフォルダを使用する。 */
const bool databaseUseCommonFolder = true;

/** 通常版の通貨強弱情報の再取得間隔（秒）。 */
const int currencyStrengthRefreshSeconds = 15;

/** メインチャート下部の長中期・中短期の順位差増減帯は非表示に固定する。 */
const bool currencyStrengthRankDeltaBandVisible = false;

/** 既存のアラートRunの初期設定と照合するための旧固定値。P50判定には使用しない。 */
const double h1RangeWarningJpyPips = 100.0;

input group "01. エントリー条件・方向補正"

/** 判定足より上の時間足で許容する最新ZigZag追加点の数。 */
input(name="上位足のZigZag追加点上限（D1まで）")
ZigZagElliotAddedPointLimit higherAddedPointLimit = ZZE_ADDED_POINT_ONE;

/** 現在足方向を基準に、H1はD1・H4、M15はD1・H4・H1の逆方向の最大2足を補正する。 */
input(name="H1・M15の方向補正（最大2足）")
bool h1DirectionCorrectionEnabled = true;

/** M1を基準にM5一致を必須とし、D1・H4・H1・M15の逆方向の最大2足を補正する。 */
input(name="M1の方向補正（最大2足）")
bool m1DirectionCorrectionEnabled = ZZE_DEFAULT_M1_CORRECTION;

/** H1表示波ごとのエントリー回数制限を使用する場合true。 */
input(name="H1表示波の回数制限")
bool h1DisplayWaveEntryLimitEnabled = ZZE_DEFAULT_H1_WAVE_LIMIT;

input group "02. 通貨強弱条件"

/** 通貨強弱を利用する場合true。 */
input(name="通貨強弱を使用") bool currencyStrengthEnabled = true;

/** 通常版H1で長中期の方向一致だけを使用する場合true。 */
input(name="H1　長中期の方向一致")
bool h1CurrencyStrengthEntryFilterEnabled = true;

/** M15で長中期・中短期の方向一致だけを必須にする場合true。 */
input(name="M15　長中期・中短期の方向一致")
bool m15CurrencyStrengthEntryFilterEnabled = true;

/** M5で長中期・中短期の方向一致だけを必須にする場合true。 */
input(name="M5　長中期・中短期の方向一致")
bool m5CurrencyStrengthEntryFilterEnabled = ZZE_DEFAULT_M5_STRENGTH_FILTER;

/** M1で中短期の方向一致だけをエントリー条件として使用する場合true。 */
input(name="M1　中短期の方向一致")
bool m1CurrencyStrengthEntryFilterEnabled = ZZE_DEFAULT_M1_STRENGTH_FILTER;

input group "03. チャート・波動表示"

/** 同方向のH1親波の値幅がP50以上の場合に注意を表示する。成立条件は変更しない。 */
input(name="H1値幅注意を表示（P50）") bool h1RangeWarningEnabled = true;

/** 新規ENTRYとDB表示対象の保存済みENTRYへ縦線を表示する場合true。 */
input(name="ENTRY縦線を表示") bool entryVerticalLineEnabled = true;

/** チャートへ波動ラベルを表示する上位時間足数。 */
input(name="波動ラベルの上位足数")
ElliotHigherTimeFrameDisplayCount elliotHigherTimeFrameDisplayCount =
    ELLIOT_HIGHER_TIME_FRAME_DISPLAY_THREE;

/** 現在足と上位足の副次波に添える親情報の表示範囲。 */
input(name="副次波の親情報") ZigZagElliotParentInfoMode parentInfoMode = ZZE_PARENT_VISIBLE_RANGE;

/** 保存パネルから現在へ戻すまでの無操作秒数。0は無効。 */
input(name="保存パネルの自動復帰秒数（0=無効）") int savedPanelAutoReturnSeconds = 60;

input group "04. 右側情報・順位パネル"

/** 価格・時計・通貨強弱・操作ボタンで共用する表示幅。 */
input(name="表示幅") ElliotInfoWidth infoWidth = ELLIOT_INFO_COMPACT;

/** 価格・時計・通貨強弱・操作ボタンで共用する右端からの余白。 */
input(name="右余白（px・最小5）") int currencyStrengthRankPanelXDistance = 5;

/** 通貨強弱順位パネルを表示する場合true。 */
input(name="通貨強弱順位パネルを表示") bool currencyStrengthRankVisible = true;

input group "05. 保存アラート表示"

/** 保存アラートの表示とRunの選択。M1はENTRYのみ表示する。 */
input(name="保存アラート（H1・M15・M5・M1）")
ZigZagElliotSavedAlertMode savedAlertMode = ZZE_SAVED_ALERT_HIDDEN;

/** 指定Run／最新Runで使用。0は現在の条件に一致する最新Run。 */
input(name="アラートRun ID（0=最新、全Runでは無効）") long databaseAlertDisplayRunId = 0;

/** 表示開始サーバー日付。時刻部分は使用しない。 */
input(name="表示開始日（サーバー日付、0=制限なし）") datetime databaseAlertDisplayStartDate = 0;

/** 表示終了サーバー日付。当日を含む。 */
input(name="表示終了日（当日を含む、0=制限なし）") datetime databaseAlertDisplayEndDate = 0;

/** DB表示をENTRY成立だけに限定する場合true。M1では設定によらずENTRYのみ。 */
input(name="ENTRY成立のみ表示（M1は常にENTRYのみ）") bool databaseAlertDisplayEntryOnly = false;

input group "06. 保存波動表示"

/** D1・H4・H1・M15・M5・M1での保存波動の表示と参照元。 */
input(name="保存波動（M5観測）") ZigZagElliotSavedWaveMode savedWaveMode = ZZE_SAVED_WAVE_AUTO;

/** 0は銘柄・サーバー・モードが一致する最新Runへ読込ごとに追従する。 */
input(name="M5観測Run ID（0=最新）") long m5ObservationDisplayRunId = 0;

input group "07. アラートDB"

/** MTF_3in3アラートをデータベースへ保存する場合true。 */
input(name="アラートをDBに保存") bool mtf3In3AlertDatabaseEnabled = true;

/** MTF_3in3アラートデータベースファイル名。 */
input(name="アラートDBファイル名") string mtf3In3AlertDatabaseFileName =
    ZZE_DATABASE_ALERT;

/** H1観測と共通の保存先をサーバー暦年で分割する。 */
input(name="アラートDBの年別自動切替（LIVE）") bool alertYearly = ZZE_DATABASE_YEARLY;

/** 年別DBへの切替を開始するサーバー暦年。 */
input(name="アラートDBの年別開始年") int alertFirstYear = ZZE_DATABASE_FIRST_YEAR;

input group "08. 通貨強弱DB・集計"

/** 通貨強弱DBファイル名。 */
input(name="通貨強弱DBファイル名") string currencyStrengthDatabaseFileName =
    "mstng-currency-strength.sqlite";

/** 通貨強弱DBを年単位で分割する場合true。 */
input(name="年別DBを使用") bool currencyStrengthDatabaseSplitByYear = true;

/** 通貨強弱DB参照プロファイル。 */
input(name="参照元（LIVE／TESTER）")
CurrencyStrengthRankDatabaseProfile currencyStrengthDatabaseProfile =
    CURRENCY_STRENGTH_RANK_DATABASE_PROFILE_LIVE_THEN_TESTER;

/** 通貨強弱の投票ウェイト方式。 */
input(name="投票方式") CurrencyStrengthVoteWeightMode currencyStrengthVoteWeightMode =
    CURRENCY_STRENGTH_VOTE_WEIGHT_WEIGHTED;

input group "09. M5観測DB・補正DB"

/** 読み取り専用で参照するM5観測DB。 */
input(name="M5観測DBファイル名") string m5ObservationDisplayFileName =
    ZZE_DATABASE_M5_OBSERVATION;

/** LIVE保存観測の年別参照。 */
input(name="M5観測DBの年別自動切替（LIVE）") bool m5ObservationYearly = ZZE_DATABASE_YEARLY;

/** サーバー暦年での切替開始年。 */
input(name="M5観測DBの年別開始年") int m5ObservationFirstYear = ZZE_DATABASE_FIRST_YEAR;

/** 年別開始年前の既存DBを参照する。 */
input(name="M5観測の旧DBを参照") bool m5ObservationReadLegacy = true;

/** LIVEの保存観測に紐づく補正DB。M5観測DBと同じCommonフォルダを参照する。 */
input(name="LIVE補正DBファイル名") string m5ObservationCorrectionLiveFileName =
    ZZE_DATABASE_CORRECTION_LIVE;

input group "10. メール設定"

/** エントリー条件の有効化と独立して、両期間の増減をメールに表示する場合true。 */
input(name="メールに順位差の増減を表示（長中期・中短期）")
bool currencyStrengthGapMailEnabled = true;

/** Mail内容を検証用ファイルへ出力する場合true。 */
input(name="メール検証ファイルを出力")
bool mailValidationFileEnabled = false;

input group "11. テスター・判定検証"

/** テスターでAlert DB保存を開始するサーバー時刻。0は日時制限なし。 */
input(name="テスターのDB保存開始日時（サーバー時刻、0=制限なし）")
datetime mtf3In3AlertTesterSaveStartTime = 0;

/** M5テスターで既存補正判定を記録。LIVE・最適化では無効。 */
input(name="M5テスターの補正検証を保存") bool correctionHistoryEnabled = false;

/** TESTERの補正収集・保存観測比較の専用DB。既存SETと入力名を共用する。 */
input(name="TESTER補正DBファイル名") string correctionHistoryDatabaseFileName =
    ZZE_DATABASE_CORRECTION_TEST;

/** M1・M5の判定比較に使う詳細ログ。 */
input(name="判定比較ログを出力") bool decisionLogEnabled = false;

/** ZigZagElliot全体制御。 */
ZigZagElliotController *gController = NULL;

/**
 * M1・M5・M15・H1のパネル、メール、保存用の注意閾値をENTRY判定と揃える。
 * その他の時間足でも同じ銘柄・親波番号の中央値（P50）を使用する。
 */
H1RangeWarningMode resolveH1RangeWarningMode(const ENUM_TIMEFRAMES fromTimeFrame) {
    ZigZagElliotEntryPolicy policy;
    if (policy.load(fromTimeFrame)) {
        return policy.rangeMode;
    }

    return H1_RANGE_WARNING_P50;
}

/**
 * H1値幅注意と通知・CSV出力を反映する。
 */
void applyAlertSettings(ZigZagElliotConfig &fromConfig) {
    fromConfig.decisionLogEnabled = decisionLogEnabled;
    fromConfig.h1RangeWarningEnabled = h1RangeWarningEnabled;
    fromConfig.h1RangeWarningJpyPips = h1RangeWarningJpyPips;
    fromConfig.mailValidationFileEnabled = mailValidationFileEnabled;
    fromConfig.mtf3In3AlertCsvEnabled = mtf3In3AlertCsvEnabled;
    fromConfig.testerAnalysisCsvEnabled = testerAnalysisCsvEnabled;
}

/**
 * アラート・補正の保存先とDBアラートの表示条件を反映する。
 */
void applyDatabaseSettings(ZigZagElliotConfig &fromConfig) {
    fromConfig.correctionHistoryEnabled = correctionHistoryEnabled;
    fromConfig.correctionHistoryDatabaseFileName = correctionHistoryDatabaseFileName;
    fromConfig.mtf3In3AlertDatabaseEnabled = mtf3In3AlertDatabaseEnabled;
    fromConfig.mtf3In3AlertDatabaseFileName = mtf3In3AlertDatabaseFileName;
    fromConfig.mtf3In3AlertDatabaseUseCommonFolder = databaseUseCommonFolder;
    fromConfig.mtf3In3AlertTesterSaveStartTime = mtf3In3AlertTesterSaveStartTime;

    fromConfig.databaseAlertDisplayEnabled = savedAlertMode != ZZE_SAVED_ALERT_HIDDEN;
    fromConfig.databaseAlertDisplayRunScope = DATABASE_ALERT_RUN_SELECTED;
    if (savedAlertMode == ZZE_SAVED_ALERT_ALL) {
        fromConfig.databaseAlertDisplayRunScope = DATABASE_ALERT_RUN_ALL;
    }

    fromConfig.databaseAlertDisplayRunId = databaseAlertDisplayRunId;
    fromConfig.databaseAlertDisplayStartDate = databaseAlertDisplayStartDate;
    fromConfig.databaseAlertDisplayEndDate = databaseAlertDisplayEndDate;
    fromConfig.databaseAlertDisplayEntryOnly = databaseAlertDisplayEntryOnly;
}

/**
 * 保存M5観測の表示と補正DBの参照先を反映する。
 */
void applyObservationSettings(ZigZagElliotConfig &fromConfig) {
    fromConfig.m5ObservationDisplayEnabled = savedWaveMode != ZZE_SAVED_WAVE_HIDDEN;
    fromConfig.m5ObservationDisplayTesterData = savedWaveMode == ZZE_SAVED_WAVE_TESTER;

    fromConfig.m5ObservationDisplayFileName = m5ObservationDisplayFileName;
    fromConfig.m5ObservationDisplayUseCommonFolder = databaseUseCommonFolder;
    fromConfig.m5ObservationDisplayRunId = m5ObservationDisplayRunId;
    fromConfig.m5ObservationYearly = m5ObservationYearly;
    fromConfig.m5ObservationFirstYear = m5ObservationFirstYear;
    fromConfig.m5ObservationReadLegacy = m5ObservationReadLegacy;
    fromConfig.m5ObservationCorrectionLiveFileName = m5ObservationCorrectionLiveFileName;
}

/**
 * 波動・通貨強弱の共通条件を設定し、続いてチャート時間足の判定条件を反映する。
 */
void applyEntrySettings(ZigZagElliotConfig &fromConfig) {
    ZigZagElliotTimeFramePolicy::applyEntryInputs(fromConfig, _Period, h1DirectionCorrectionEnabled,
        currencyStrengthEnabled, currencyStrengthEntryFilterEnabled);
    fromConfig.higherAddedPointLimit = higherAddedPointLimit;
    fromConfig.m1DirectionCorrectionEnabled = m1DirectionCorrectionEnabled;
    fromConfig.h1DisplayWaveEntryLimitEnabled = h1DisplayWaveEntryLimitEnabled;
    if (_Period == PERIOD_H1) {
        fromConfig.currencyStrengthEntryFilterEnabled = h1CurrencyStrengthEntryFilterEnabled;
    }

    fromConfig.m5LongMediumGapDirectionEnabled = m5LongMediumGapDirectionEnabled;
    fromConfig.m15LongMediumGapDirectionEnabled = m15LongMediumGapDirectionEnabled;
    fromConfig.m1CurrencyStrengthGapDirectionMode = m1CurrencyStrengthGapDirectionMode;
    fromConfig.currencyStrengthGapMailEnabled = currencyStrengthGapMailEnabled;

    ZigZagElliotTimeFramePolicy::apply(fromConfig, _Period, m1CurrencyStrengthEntryFilterEnabled,
        m5CurrencyStrengthEntryFilterEnabled, m15CurrencyStrengthEntryFilterEnabled,
        m5CurrencyStrengthMinimumRankDifference);
}

/**
 * 通貨強弱の表示・更新間隔・参照DBを反映する。
 */
void applyStrengthSettings(ZigZagElliotConfig &fromConfig) {
    fromConfig.currencyStrengthRankVisible = currencyStrengthRankVisible;
    fromConfig.currencyStrengthRankDeltaBandVisible = currencyStrengthRankDeltaBandVisible;
    fromConfig.currencyStrengthRankPanelXDistance = currencyStrengthRankPanelXDistance;
    fromConfig.currencyStrengthRefreshSeconds = currencyStrengthRefreshSeconds;
    ElliotStrengthDatabaseSettings::apply(fromConfig, currencyStrengthDatabaseFileName,
        currencyStrengthDatabaseSplitByYear, databaseUseCommonFolder,
        currencyStrengthDatabaseProfile, currencyStrengthVoteWeightMode);
}

/**
 * 波動ラベル・エントリー縦線・パネルの表示条件を反映する。
 */
void applyDisplaySettings(ZigZagElliotConfig &fromConfig) {
    fromConfig.elliotParentInfoVisible = parentInfoMode != ZZE_PARENT_HIDDEN;
    fromConfig.elliotParentDisplayRange = ELLIOT_PARENT_VISIBLE_RANGE;
    if (parentInfoMode == ZZE_PARENT_LATEST_POINT) {
        fromConfig.elliotParentDisplayRange = ELLIOT_PARENT_LATEST_POINT;
    } else if (parentInfoMode == ZZE_PARENT_LATEST_WAVE) {
        fromConfig.elliotParentDisplayRange = ELLIOT_PARENT_LATEST_WAVE;
    }

    fromConfig.elliotHigherTimeFrameDisplayCount = elliotHigherTimeFrameDisplayCount;
    fromConfig.entryVerticalLineEnabled = entryVerticalLineEnabled;
    fromConfig.savedPanelAutoReturnSeconds = savedPanelAutoReturnSeconds;
}

/**
 * 入力検証後の設定を通常版の共通設定と時間足別条件に反映する。
 */
void applyInputSettings(ZigZagElliotConfig &fromConfig) {
    applyAlertSettings(fromConfig);
    applyDatabaseSettings(fromConfig);
    applyObservationSettings(fromConfig);
    applyEntrySettings(fromConfig);
    applyStrengthSettings(fromConfig);
    applyDisplaySettings(fromConfig);
}

/**
 * 初期化失敗時と終了時にコントローラーを一度だけ解放する。
 */
void releaseZigZagElliotController() {
    if (gController != NULL) {
        delete gController;
        gController = NULL;
    }
}

/**
 * インジケータを初期化する。
 *
 * @return 初期化結果
 */
int OnInit() {
    const H1RangeWarningMode rangeMode = resolveH1RangeWarningMode(_Period);
    string error = ZigZagElliotConfigValidator::validateInputs(_Period, rangeMode,
        h1RangeWarningJpyPips, m1CurrencyStrengthGapDirectionMode,
        ZigZagElliotTimeFramePolicy::getM15H1MaxFibonacciExpansionPercent());
    if (error != "") {
        Logger logger(LOG_ERROR);
        logger.error(__FUNCTION__, error);

        return INIT_PARAMETERS_INCORRECT;
    }

    ZigZagElliotConfig config;
    applyInputSettings(config);
    config.h1RangeWarningMode = rangeMode;
    bool useAlertYears = alertYearly && !Util::isStrategyTester()
        && (config.mtf3In3AlertDatabaseEnabled || config.databaseAlertDisplayEnabled);
    if (!DatabaseYear::configure(useAlertYears, alertFirstYear, config.alertFirstYear)) {
        return INIT_PARAMETERS_INCORRECT;
    }

    DrawZigZagElliotInfoLayout::configure(infoWidth == ELLIOT_INFO_COMPACT);
    MarketContext marketContext(_Symbol, _Period);
    gController = new ZigZagElliotController();

    if (gController == NULL) {
        return INIT_FAILED;
    }

    int initializeResult = gController.initialize(
        marketContext,
        config
    );

    if (initializeResult != INIT_SUCCEEDED) {
        releaseZigZagElliotController();
    }

    return initializeResult;
}

/**
 * インジケータ終了時の解放処理を行う。
 *
 * @param reason 終了理由
 */
void OnDeinit(const int reason) {
    releaseZigZagElliotController();
}

/**
 * チャートイベントを処理する。
 *
 * @param id イベントID
 * @param lparam long型イベント値
 * @param dparam double型イベント値
 * @param sparam string型イベント値
 */
void OnChartEvent(
    const int id,
    const long &lparam,
    const double &dparam,
    const string &sparam
) {
    ulong eventStarted = GetMicrosecondCount();
    if (gController != NULL) {
        gController.onChartEvent(id, sparam, (int)lparam, (int)dparam);
        gController.completeEventTiming(ZigZagElliotEventTiming::chartEventType(id), eventStarted);
    }
}

/**
 * ティック更新時の描画処理を行う。
 *
 * @param rates_total 全バー数
 * @param prev_calculated 前回計算済みバー数
 * @param time 時刻配列
 * @param open 始値配列
 * @param high 高値配列
 * @param low 安値配列
 * @param close 終値配列
 * @param tick_volume ティック出来高配列
 * @param volume 出来高配列
 * @param spread スプレッド配列
 * @return 次回計算用の処理済みバー数
 */
int OnCalculate(
    const int32_t rates_total,
    const int32_t prev_calculated,
    const datetime &time[],
    const double &open[],
    const double &high[],
    const double &low[],
    const double &close[],
    const long &tick_volume[],
    const long &volume[],
    const int32_t &spread[]
) {
    ulong eventStarted = GetMicrosecondCount();
    if (gController == NULL) {
        return rates_total;
    }

    datetime currentBarTime = 0;
    if (rates_total > 0 && ArraySize(time) == rates_total) {
        int currentBarIndex = rates_total - 1;
        if (ArrayGetAsSeries(time)) {
            currentBarIndex = 0;
        }

        currentBarTime = time[currentBarIndex];
    }

    ElliotFitChartRange::capture(rates_total, prev_calculated, currentBarTime, high, low);
    gController.recordLiveCalculation(rates_total, prev_calculated, currentBarTime, time, tick_volume);
    gController.updateRankDeltaBand(rates_total, prev_calculated, time);

    int calculated = gController.onCalculate(rates_total, prev_calculated, currentBarTime);
    gController.completeEventTiming(elliotCalculateEvent, eventStarted);

    return calculated;
}

/**
 * タイマー更新時の描画および解析処理を行う。
 */
void OnTimer() {
    ulong eventStarted = GetMicrosecondCount();
    if (gController != NULL) {
        gController.onTimer();
        gController.completeEventTiming(elliotTimerEvent, eventStarted);
        IndicatorMemoryTiming::recordTimer(eventStarted);
    }
}
