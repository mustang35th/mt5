//+------------------------------------------------------------------+
//|                                             ZigZagElliotList.mq5 |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#property copyright "Copyright 2026, MetaQuotes Ltd."
#property link      "https://www.mql5.com"
#property indicator_chart_window
#property indicator_buffers 1
#property indicator_plots   1
#property indicator_label1  "ZigZagElliotListHidden"
#property indicator_type1   DRAW_NONE

#include <Mstng\Common\MarketContext.mqh>
#include <Mstng\Database\DatabaseDestination.mqh>
#include <Mstng\Database\ZigZagElliotDatabaseDefaults.mqh>
#include <Mstng\Elliot\ElliotListSortType.mqh>
#include <Mstng\Elliot\Profile\ZigZagElliotVersion.mqh>
#include <Mstng\Indicator\ZigZagElliot\Chart\ZigZagElliotVersionLabel.mqh>
#include <Mstng\Indicator\ZigZagElliot\List\ZigZagElliotListController.mqh>
#include <Mstng\Indicator\ZigZagElliot\ZigZagElliotConfig.mqh>
#include <Mstng\Util\Util.mqh>

#property version   ZIGZAG_ELLIOT_LIST_VERSION

/**
 * ZigZag Elliott一覧の基準時間足モード。
 */
enum ZigZagElliotListMode {
    ZIGZAG_ELLIOT_LIST_MODE_CHART = 0, // チャート時間足
    ZIGZAG_ELLIOT_LIST_MODE_D1 = 1,    // D1固定（D1 EMA200一致必須）
    ZIGZAG_ELLIOT_LIST_MODE_H4 = 2,    // H4固定
    ZIGZAG_ELLIOT_LIST_MODE_H1_M5_INDEPENDENT = 3 // H1＋M5独立2段
};

/** D1・H4モードと全H1モードで使用する上位時間足一致条件。 */
enum ZigZagElliotListD1AlignmentMode {
    ZIGZAG_ELLIOT_LIST_D1_ALIGNMENT_W1_ONLY = 0, // W1＝D1
    ZIGZAG_ELLIOT_LIST_D1_ALIGNMENT_MN1_AND_W1 = 1, // MN1＝W1＝D1
    ZIGZAG_ELLIOT_LIST_D1_ALIGNMENT_W1_WITH_MN1_OR_EMA200 = 2 // W1＝D1 ＋（MN1 または W1 EMA200）
};

/** H1の上位時間足一致条件。 */
enum ZigZagElliotListH1AlignmentMode {
    ZIGZAG_ELLIOT_LIST_H1_ALIGNMENT_D1_TO_H1 = 0, // D1＝H4＝H1
    ZIGZAG_ELLIOT_LIST_H1_ALIGNMENT_MN1_TO_H1 = 1, // MN1～H1すべて一致
    ZIGZAG_ELLIOT_LIST_H1_ALIGNMENT_W1_TO_H1_WITH_MN1_OR_EMA200 = 2, // W1～H1一致 ＋（MN1 または W1 EMA200）
    ZIGZAG_ELLIOT_LIST_H1_ALIGNMENT_D1_WITH_H4_OR_H1 = 3 // D1条件 ＋（H4 または H1）
};

input group "01. 一覧表示"

/** CHARTモードの並び替え基準。D1・H4・H1は各専用順を使用する。 */
input(name="並び順（CHARTのみ）") ElliotListSortType sortType =
    ELLIOT_LIST_SORT_M15_ELLIOT_EMA;

/** 一覧の基準時間足モード。 */
input(name="一覧モード") ZigZagElliotListMode listMode =
    ZIGZAG_ELLIOT_LIST_MODE_CHART;

input group "02. 一覧の方向一致"

/** D1・H4モードと全H1モードで使用する上位時間足一致条件。 */
input(name="D1条件（D1/H4・全H1モード）")
ZigZagElliotListD1AlignmentMode d1AlignmentMode =
    ZIGZAG_ELLIOT_LIST_D1_ALIGNMENT_W1_ONLY;

/** H1の方向一致条件。全モードにD1条件とD1 EMA200一致をAND追加する。 */
input(name="H1条件（CHART・H1／H1＋M5上段）")
ZigZagElliotListH1AlignmentMode h1AlignmentMode =
    ZIGZAG_ELLIOT_LIST_H1_ALIGNMENT_D1_TO_H1;

input group "03. Alert DB（CHART・H1・Testerのみ）"

/** 28通貨のMTF_3in3 Alertを共通DB Runへ保存する場合true。 */
input(name="DB保存を有効化") bool mtf3In3AlertDatabaseEnabled = false;

/** LIVEでは常に標準DBを使用する。 */
input(name="テスターDB保存先") TesterDatabaseTarget testerDatabaseTarget = TESTER_DB_VERIFICATION;

/** 28通貨MTF_3in3 Alert DBで共通フォルダを使用する場合true。 */
input(name="Commonフォルダを使用（必須）")
bool mtf3In3AlertDatabaseUseCommonFolder = true;

input group "04. Alert収集期間（DB有効時のみ）"

/** TESTER設定の開始サーバー時刻。Alert有効時は必須。 */
input(name="Tester開始時刻") datetime mtf3In3AlertTesterStartTime = 0;

/** TESTERで28通貨Alert連続評価を開始するサーバー時刻。0はTesterStart。 */
input(name="連続評価開始（0=Tester開始）")
datetime mtf3In3AlertTesterEvaluationStartTime = 0;

/** TESTERでAlert保存を開始するサーバー時刻。Alert有効時は必須。 */
input(name="DB保存開始時刻") datetime mtf3In3AlertTesterSaveStartTime = 0;

/** TESTERで収集を完了させる最後のH1バー開始時刻。 */
input(name="収集最終H1バー時刻")
datetime mtf3In3AlertTesterExpectedLastH1BarTime = 0;

/** Alert保存前に連続評価を必須とするH1本数。 */
input(name="保存前WarmUp（H1本数）")
int mtf3In3AlertTesterMinimumWarmUpH1Bars = 5000;

/** TESTERモデルを「1 minute OHLC」に設定済みの場合true。 */
input(name="1 minute OHLC設定確認")
bool mtf3In3AlertTesterOneMinuteOhlcConfirmed = false;

input group "05. Alertエントリー条件（DB有効時のみ）"

/** Alert判定でH1表示波ごとのエントリー回数制限を使用する場合true。 */
input(name="H1表示波の回数制限")
bool alertH1DisplayWaveEntryLimitEnabled = false;

/** 描画専用インジケーターの非表示バッファ。 */
double gHiddenBuffer[];

/** 複数通貨Elliott一覧コントローラー。 */
ZigZagElliotListController *gZigZagElliotListController = NULL;

/** このチャートの稼働版表示。 */
ZigZagElliotVersionLabel gVersionLabel;

/**
 * インジケーターを初期化する。
 *
 * @return 初期化結果
 */
int OnInit() {
    if (!SetIndexBuffer(0, gHiddenBuffer, INDICATOR_DATA)) {
        return INIT_FAILED;
    }

    bool h1M5IndependentModeEnabled = listMode
        == ZIGZAG_ELLIOT_LIST_MODE_H1_M5_INDEPENDENT;

    if (Util::isStrategyTester()
            && listMode == ZIGZAG_ELLIOT_LIST_MODE_D1
            && PeriodSeconds(_Period) > PeriodSeconds(PERIOD_D1)) {
        return INIT_PARAMETERS_INCORRECT;
    }

    if (Util::isStrategyTester()
            && listMode == ZIGZAG_ELLIOT_LIST_MODE_H4
            && PeriodSeconds(_Period) > PeriodSeconds(PERIOD_H4)) {
        return INIT_PARAMETERS_INCORRECT;
    }

    if (Util::isStrategyTester()
            && h1M5IndependentModeEnabled
            && PeriodSeconds(_Period) > PeriodSeconds(PERIOD_M5)) {
        return INIT_PARAMETERS_INCORRECT;
    }

    if ((listMode == ZIGZAG_ELLIOT_LIST_MODE_H4
                || h1M5IndependentModeEnabled)
            && mtf3In3AlertDatabaseEnabled) {
        return INIT_PARAMETERS_INCORRECT;
    }

    bool h1AlignmentSettingsEnabled = h1M5IndependentModeEnabled
        || (listMode == ZIGZAG_ELLIOT_LIST_MODE_CHART
            && _Period == PERIOD_H1);

    if ((listMode == ZIGZAG_ELLIOT_LIST_MODE_D1
                || listMode == ZIGZAG_ELLIOT_LIST_MODE_H4
                || h1AlignmentSettingsEnabled)
            && d1AlignmentMode != ZIGZAG_ELLIOT_LIST_D1_ALIGNMENT_W1_ONLY
            && d1AlignmentMode
                != ZIGZAG_ELLIOT_LIST_D1_ALIGNMENT_MN1_AND_W1
            && d1AlignmentMode
                != ZIGZAG_ELLIOT_LIST_D1_ALIGNMENT_W1_WITH_MN1_OR_EMA200) {
        return INIT_PARAMETERS_INCORRECT;
    }

    if (h1AlignmentSettingsEnabled
            && h1AlignmentMode
                != ZIGZAG_ELLIOT_LIST_H1_ALIGNMENT_D1_TO_H1
            && h1AlignmentMode
                != ZIGZAG_ELLIOT_LIST_H1_ALIGNMENT_MN1_TO_H1
            && h1AlignmentMode
                != ZIGZAG_ELLIOT_LIST_H1_ALIGNMENT_W1_TO_H1_WITH_MN1_OR_EMA200
            && h1AlignmentMode
                != ZIGZAG_ELLIOT_LIST_H1_ALIGNMENT_D1_WITH_H4_OR_H1) {
        return INIT_PARAMETERS_INCORRECT;
    }

    ENUM_TIMEFRAMES h1AlignmentStartTimeFrame = PERIOD_D1;
    ElliotDirectionAlignmentRule h1AlignmentRule =
        ELLIOT_DIRECTION_ALIGNMENT_RULE_ALL_TIME_FRAMES;
    string h1AlignmentText = "D1-H1";

    if (h1AlignmentSettingsEnabled
            && h1AlignmentMode
                == ZIGZAG_ELLIOT_LIST_H1_ALIGNMENT_MN1_TO_H1) {
        h1AlignmentStartTimeFrame = PERIOD_MN1;
        h1AlignmentText = "MN1-H1";
    } else if (h1AlignmentSettingsEnabled
            && h1AlignmentMode
                == ZIGZAG_ELLIOT_LIST_H1_ALIGNMENT_W1_TO_H1_WITH_MN1_OR_EMA200) {
        h1AlignmentStartTimeFrame = PERIOD_MN1;
        h1AlignmentRule =
            ELLIOT_DIRECTION_ALIGNMENT_RULE_H1_W1_WITH_MN1_OR_EMA200;
        h1AlignmentText = "W1-H1&(MN1|W1EMA)";
    } else if (h1AlignmentSettingsEnabled
            && h1AlignmentMode
                == ZIGZAG_ELLIOT_LIST_H1_ALIGNMENT_D1_WITH_H4_OR_H1) {
        h1AlignmentStartTimeFrame = PERIOD_W1;
        h1AlignmentRule =
            ELLIOT_DIRECTION_ALIGNMENT_RULE_D1_W1_AND_H4_OR_H1;
        h1AlignmentText = "W1-D1&(H4|H1)";

        if (d1AlignmentMode
                == ZIGZAG_ELLIOT_LIST_D1_ALIGNMENT_MN1_AND_W1) {
            h1AlignmentStartTimeFrame = PERIOD_MN1;
            h1AlignmentRule =
                ELLIOT_DIRECTION_ALIGNMENT_RULE_D1_MN1_W1_AND_H4_OR_H1;
            h1AlignmentText = "MN1-D1&(H4|H1)";
        } else if (d1AlignmentMode
                == ZIGZAG_ELLIOT_LIST_D1_ALIGNMENT_W1_WITH_MN1_OR_EMA200) {
            h1AlignmentStartTimeFrame = PERIOD_MN1;
            h1AlignmentRule =
                ELLIOT_DIRECTION_ALIGNMENT_RULE_D1_W1_MN1_OR_EMA_AND_H4_OR_H1;
            h1AlignmentText = "W1-D1&(MN1|W1EMA)&(H4|H1)";
        }
    }

    ENUM_TIMEFRAMES h1D1AlignmentStartTimeFrame = PERIOD_CURRENT;
    ElliotDirectionAlignmentRule h1D1AlignmentRule =
        ELLIOT_DIRECTION_ALIGNMENT_RULE_ALL_TIME_FRAMES;

    if (h1AlignmentSettingsEnabled) {
        h1D1AlignmentStartTimeFrame = PERIOD_W1;
        string d1ConditionText = "W1";

        if (d1AlignmentMode == ZIGZAG_ELLIOT_LIST_D1_ALIGNMENT_MN1_AND_W1) {
            h1D1AlignmentStartTimeFrame = PERIOD_MN1;
            d1ConditionText = "MN1+W1";
        } else if (d1AlignmentMode
                == ZIGZAG_ELLIOT_LIST_D1_ALIGNMENT_W1_WITH_MN1_OR_EMA200) {
            h1D1AlignmentStartTimeFrame = PERIOD_MN1;
            h1D1AlignmentRule =
                ELLIOT_DIRECTION_ALIGNMENT_RULE_D1_W1_WITH_MN1_OR_EMA200;
            d1ConditionText = "W1&(MN1|W1EMA)";
        }

        h1AlignmentText += "&D1[" + d1ConditionText + "+EMA]";
    }

    ENUM_TIMEFRAMES listTimeFrame = _Period;
    ENUM_TIMEFRAMES alignmentStartTimeFrame = PERIOD_D1;
    ElliotDirectionAlignmentRule alignmentRule =
        ELLIOT_DIRECTION_ALIGNMENT_RULE_ALL_TIME_FRAMES;
    ElliotListSortType effectiveSortType = sortType;
    bool testerHistoryWarmUpEnabled = false;
    bool d1Ema200Required = false;
    string alignmentText = "W1";

    if (listMode == ZIGZAG_ELLIOT_LIST_MODE_D1) {
        listTimeFrame = PERIOD_D1;
        alignmentStartTimeFrame = PERIOD_W1;
        effectiveSortType = ELLIOT_LIST_SORT_D1_ELLIOT_EMA;
        testerHistoryWarmUpEnabled = true;
        d1Ema200Required = true;

        if (d1AlignmentMode
                == ZIGZAG_ELLIOT_LIST_D1_ALIGNMENT_MN1_AND_W1) {
            alignmentStartTimeFrame = PERIOD_MN1;
            alignmentText = "MN1+W1";
        } else if (d1AlignmentMode
                == ZIGZAG_ELLIOT_LIST_D1_ALIGNMENT_W1_WITH_MN1_OR_EMA200) {
            alignmentStartTimeFrame = PERIOD_MN1;
            alignmentRule =
                ELLIOT_DIRECTION_ALIGNMENT_RULE_D1_W1_WITH_MN1_OR_EMA200;
            alignmentText = "W1&(MN1|W1EMA)";
        }

        alignmentText += "&D1EMA";
    } else if (listMode == ZIGZAG_ELLIOT_LIST_MODE_H4) {
        listTimeFrame = PERIOD_H4;
        alignmentStartTimeFrame = PERIOD_W1;
        effectiveSortType = ELLIOT_LIST_SORT_ENTRY_PRIORITY;
        testerHistoryWarmUpEnabled = true;
        alignmentText = "W1-H4";

        if (d1AlignmentMode
                == ZIGZAG_ELLIOT_LIST_D1_ALIGNMENT_MN1_AND_W1) {
            alignmentStartTimeFrame = PERIOD_MN1;
            alignmentText = "MN1-H4";
        } else if (d1AlignmentMode
                == ZIGZAG_ELLIOT_LIST_D1_ALIGNMENT_W1_WITH_MN1_OR_EMA200) {
            alignmentStartTimeFrame = PERIOD_MN1;
            alignmentRule =
                ELLIOT_DIRECTION_ALIGNMENT_RULE_H4_W1_WITH_MN1_OR_EMA200;
            alignmentText = "W1-H4&(MN1|W1EMA)";
        }
    } else if (h1M5IndependentModeEnabled) {
        listTimeFrame = PERIOD_M5;
        effectiveSortType = ELLIOT_LIST_SORT_ENTRY_PRIORITY;
        testerHistoryWarmUpEnabled = true;
        alignmentText = h1AlignmentText + " / M5 D1=M15=M5&(H4|H1)&EMA5";
    } else if (listTimeFrame == PERIOD_H1) {
        effectiveSortType = ELLIOT_LIST_SORT_H1_D1_ENTRY;
        alignmentStartTimeFrame = h1AlignmentStartTimeFrame;
        alignmentRule = h1AlignmentRule;
        alignmentText = h1AlignmentText;
    } else if (listTimeFrame == PERIOD_M15) {
        alignmentStartTimeFrame = PERIOD_MN1;
        alignmentRule = ELLIOT_DIRECTION_ALIGNMENT_RULE_M15_MN1_WITH_EMA200;
        alignmentText = "isBuy MN1-M15 >=5/6 & EMA W1-M15 >=4/5 (1 opposite|NONE)";
    }

    if (listTimeFrame == PERIOD_M5) {
        alignmentRule =
            ELLIOT_DIRECTION_ALIGNMENT_RULE_M5_D1_M15_WITH_H4_OR_H1;

        if (!h1M5IndependentModeEnabled) {
            alignmentText = "D1=M15=M5&(H4|H1)&EMA5";
        }
    }

    if (mtf3In3AlertDatabaseEnabled
            && listTimeFrame == PERIOD_H1) {
        testerHistoryWarmUpEnabled = true;
    }

    ZigZagElliotConfig alertConfig;
    alertConfig.mailValidationFileEnabled = false;
    alertConfig.mtf3In3AlertCsvEnabled = false;
    alertConfig.mtf3In3AlertDatabaseEnabled =
        mtf3In3AlertDatabaseEnabled;
    alertConfig.mtf3In3AlertDatabaseFileName = DatabaseDestination::resolve(
        ZZE_DATABASE_ALERT, testerDatabaseTarget, Util::isStrategyTester());
    alertConfig.mtf3In3AlertDatabaseUseCommonFolder =
        mtf3In3AlertDatabaseUseCommonFolder;
    alertConfig.h1DisplayWaveEntryLimitEnabled =
        alertH1DisplayWaveEntryLimitEnabled;
    alertConfig.applyH1EntryPolicy();
    alertConfig.currencyStrengthEnabled = false;
    alertConfig.currencyStrengthEntryFilterEnabled = false;
    alertConfig.currencyStrengthRankVisible = false;

    if (mtf3In3AlertDatabaseEnabled) {
        DatabaseDestination::prepareWriter(testerDatabaseTarget, Util::isStrategyTester(),
            mtf3In3AlertDatabaseUseCommonFolder);
    }

    MarketContext context(_Symbol, listTimeFrame);
    gZigZagElliotListController = new ZigZagElliotListController();

    if (gZigZagElliotListController == NULL) {
        return INIT_FAILED;
    }

    int initializeResult = gZigZagElliotListController.initialize(
        context,
        effectiveSortType,
        alignmentStartTimeFrame,
        testerHistoryWarmUpEnabled,
        alignmentRule,
        h1M5IndependentModeEnabled,
        h1AlignmentStartTimeFrame,
        h1AlignmentRule,
        alertConfig,
        mtf3In3AlertTesterStartTime,
        mtf3In3AlertTesterEvaluationStartTime,
        mtf3In3AlertTesterSaveStartTime,
        mtf3In3AlertTesterExpectedLastH1BarTime,
        mtf3In3AlertTesterMinimumWarmUpH1Bars,
        mtf3In3AlertTesterOneMinuteOhlcConfirmed,
        d1Ema200Required,
        h1D1AlignmentStartTimeFrame,
        h1D1AlignmentRule
    );

    if (initializeResult != INIT_SUCCEEDED) {
        delete gZigZagElliotListController;
        gZigZagElliotListController = NULL;

        return initializeResult;
    }

    string shortName = "ZigZag Elliott List ALL " + context.timeFrameLabel;

    if (listMode == ZIGZAG_ELLIOT_LIST_MODE_D1
            || listMode == ZIGZAG_ELLIOT_LIST_MODE_H4
            || h1M5IndependentModeEnabled
            || listTimeFrame == PERIOD_H1
            || listTimeFrame == PERIOD_M15
            || listTimeFrame == PERIOD_M5) {
        shortName += " ALIGN " + alignmentText;
    }

    IndicatorSetString(INDICATOR_SHORTNAME, shortName);

    gVersionLabel.show("ZigZagElliotList", ZIGZAG_ELLIOT_LIST_VERSION);

    return INIT_SUCCEEDED;
}

/**
 * インジケーター終了時に保持リソースを解放する。
 *
 * @param fromReason 終了理由
 */
void OnDeinit(const int fromReason) {
    gVersionLabel.destroy();
    if (gZigZagElliotListController != NULL) {
        delete gZigZagElliotListController;
        gZigZagElliotListController = NULL;
    }
}

/**
 * 表示チャートの更新をコントローラーへ通知する。
 *
 * @param fromRatesTotal 全バー数
 * @param fromPrevCalculated 前回計算済みバー数
 * @param fromTime 時刻配列
 * @param fromOpen 始値配列
 * @param fromHigh 高値配列
 * @param fromLow 安値配列
 * @param fromClose 終値配列
 * @param fromTickVolume ティック出来高配列
 * @param fromVolume 出来高配列
 * @param fromSpread スプレッド配列
 * @return 次回計算用の処理済みバー数
 */
int OnCalculate(
    const int fromRatesTotal,
    const int fromPrevCalculated,
    const datetime &fromTime[],
    const double &fromOpen[],
    const double &fromHigh[],
    const double &fromLow[],
    const double &fromClose[],
    const long &fromTickVolume[],
    const long &fromVolume[],
    const int &fromSpread[]
) {
    if (gZigZagElliotListController == NULL) {
        return fromRatesTotal;
    }

    return gZigZagElliotListController.onCalculate(fromRatesTotal);
}

/**
 * 新規バー確認と分析未完了時の再試行をコントローラーへ通知する。
 */
void OnTimer() {
    if (gZigZagElliotListController != NULL) {
        gZigZagElliotListController.onTimer();
    }
}

/**
 * 版表示の削除通知を転送する。
 */
void OnChartEvent(const int fromId, const long &fromLong, const double &fromDouble, const string &fromName) {
    gVersionLabel.onChartEvent(fromId, fromName);
}
