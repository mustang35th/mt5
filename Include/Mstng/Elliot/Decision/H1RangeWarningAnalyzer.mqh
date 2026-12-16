//+------------------------------------------------------------------+
//|                                       H1RangeWarningAnalyzer.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_H1_RANGE_WARNING_ANALYZER_MQH
#define MSTNG_H1_RANGE_WARNING_ANALYZER_MQH

#include <Mstng\Analysis\ElliotWaveStatistics.mqh>
#include <Mstng\Common\H1RangeWarning.mqh>
#include <Mstng\Elliot\ElliotAll.mqh>
#include <Mstng\Elliot\Parent\ElliotParentWaveCalculator.mqh>

/**
 * 指定した採用分析のH1波動から値幅注意を構成する。再分析・レート取得は行わない。
 */
class H1RangeWarningAnalyzer {
public:
    /**
     * 固定方式は最新ポイント間、統計方式は同じ主波番号の親区間全体を使用する。
     */
    static void build(ElliotAll *fromAnalysis, const bool fromEnabled, const double fromThreshold,
            const bool fromIsBuy, const JpyPipConversion &fromConversion, H1RangeWarning &fromResult,
            const int fromMode = H1_RANGE_WARNING_FIXED_JPY) {
        fromResult.clear();
        fromResult.enabled = fromEnabled;
        fromResult.threshold = fromThreshold;
        fromResult.mode = fromMode;
        if (fromMode != H1_RANGE_WARNING_FIXED_JPY) {
            fromResult.threshold = 0;
            fromResult.statisticsPeriod = ElliotWaveStatisticsData::getPeriodText();
        }

        fromResult.entryDirection = -1;
        if (fromIsBuy) {
            fromResult.entryDirection = 1;
        }

        fromResult.conversion = fromConversion;
        if (fromAnalysis != NULL && fromAnalysis.isAnalysisSucceeded && fromAnalysis.elliotCurrent != NULL) {
            Elliot *elliot = fromAnalysis.getElliot(PERIOD_H1);
            if (elliot != NULL && elliot.marketContext.timeFrame == PERIOD_H1
                    && elliot.marketContext.symbolName == fromAnalysis.marketContext.symbolName) {
                Wave *wave = elliot.getLatestWave();
                if (fromMode != H1_RANGE_WARNING_FIXED_JPY) {
                    fillStatistics(wave, fromAnalysis.marketContext.symbolName, fromResult);
                    fromResult.evaluate();

                    return;
                }

                if (wave != NULL && wave.zigZagPointList.Total() >= 2) {
                    ZigZagPoint *point = wave.getLatestPoint();
                    if (point != NULL && MathIsValidNumber(point.pipsDiff) && point.pipsDiff != EMPTY_VALUE) {
                        fromResult.waveDirection = -1;
                        if (wave.isUptrend) {
                            fromResult.waveDirection = 1;
                        }

                        fromResult.hasPips = true;
                        fromResult.pips = MathAbs(point.pipsDiff);
                    }
                }
            }
        }

        fromResult.evaluate();
    }

    /**
     * 同じ分析内で採用波・方向・統計方式を共有できる場合だけENTRYの値幅結果を再利用する。
     * 通知とDB保存には通知用に取得した換算レートを残す。固定JPYは最新区間から計算する。
     */
    static void buildForNotification(ElliotAll *fromAdopted, const bool fromIsBuy,
            const H1RangeWarning &fromEntry, const H1RangeWarning &fromSettings, H1RangeWarning &fromResult) {
        if (fromEntry.enabled && fromSettings.enabled && fromEntry.mode == fromSettings.mode
                && fromEntry.mode >= H1_RANGE_WARNING_P50 && fromEntry.mode <= H1_RANGE_WARNING_P90
                && ((fromIsBuy && fromEntry.entryDirection == 1) || (!fromIsBuy && fromEntry.entryDirection == -1))) {
            fromResult = fromEntry;
            fromResult.conversion = fromSettings.conversion;

            return;
        }

        build(fromAdopted, fromSettings.enabled, fromSettings.threshold, fromIsBuy,
            fromSettings.conversion, fromResult, fromSettings.mode);
    }

private:
    /**
     * 親1・3・5の起点から終点までの値幅と、同じ銘柄・親番号の参考統計を取得する。
     * 最新副次波の一区間を親の値幅として代用しない。
     */
    static void fillStatistics(Wave *fromWave, const string fromSymbol, H1RangeWarning &fromResult) {
        if (fromWave == NULL) {
            return;
        }

        ZigZagPoint *point = fromWave.getLatestPoint();
        if (point == NULL) {
            return;
        }

        fromResult.parentWaveIndex = point.elliotIndex;
        if (point.elliotIndex != 1 && point.elliotIndex != 3 && point.elliotIndex != 5) {
            return;
        }

        ElliotParentWaveData parent;
        ElliotParentWaveCalculator::fill(fromWave, parent);
        if (!parent.hasParentWave || parent.parentWaveIndex != point.elliotIndex) {
            return;
        }

        fromResult.hasPips = true;
        fromResult.pips = MathAbs(parent.parentPipsDiff);
        if (parent.parentIsUptrend == 1) {
            fromResult.waveDirection = 1;
        } else if (parent.parentIsUptrend == 0) {
            fromResult.waveDirection = -1;
        }

        ElliotWaveStatistics statistics;
        statistics.selectSymbol(fromSymbol);
        if (statistics.getStatus() != "") {
            return;
        }

        string wave = IntegerToString(point.elliotIndex);
        fromResult.sampleCount = (int)StringToInteger(statistics.getCell(true, -1, wave, 0));
        fromResult.p50 = StringToDouble(statistics.getCell(true, -1, wave, 1));
        fromResult.p75 = StringToDouble(statistics.getCell(true, -1, wave, 3));
        fromResult.p90 = StringToDouble(statistics.getCell(true, -1, wave, 4));
        fromResult.threshold = fromResult.p75;
        if (fromResult.mode == H1_RANGE_WARNING_P50) {
            fromResult.threshold = fromResult.p50;
        } else if (fromResult.mode == H1_RANGE_WARNING_P90) {
            fromResult.threshold = fromResult.p90;
        }
    }
};

#endif
