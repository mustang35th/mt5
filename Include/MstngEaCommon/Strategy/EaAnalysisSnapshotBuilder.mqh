//+------------------------------------------------------------------+
//|                                    EaAnalysisSnapshotBuilder.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_EA_ANALYSIS_SNAPSHOT_BUILDER_MQH
#define MSTNG_EA_ANALYSIS_SNAPSHOT_BUILDER_MQH

#include <Mstng\Elliot\ElliotAll.mqh>
#include <MstngEaCommon\Runtime\EaTextUtil.mqh>
#include <MstngEaCommon\Strategy\EaStrategySource.mqh>

/**
 * 元分析と採用分析の波動と価格を時間足ごとに同じ項目順で記録する。
 */
class EaAnalysisSnapshotBuilder {
public:
    /**
     * 呼出元で最新点を確認した時間足を1つ追記する。
     */
    static void appendFrame(string &fromText, const string fromPrefix, const ENUM_TIMEFRAMES fromFrame, Elliot *fromElliot) {
        ZigZagPoint *latest = fromElliot.getLatestPoint();
        string prefix = fromPrefix + "_" + EnumToString(fromFrame);
        EaTextUtil::appendField(fromText, prefix + "_DIRECTION", EaStrategySource::direction(fromElliot.isBuy));
        EaTextUtil::appendField(fromText, prefix + "_WAVE_DIRECTION", EaStrategySource::direction(fromElliot.isUptrend()));
        EaTextUtil::appendField(fromText, prefix + "_EMA200", fromElliot.oscillator.ema200.getBuySellLabel());
        EaTextUtil::appendField(fromText, prefix + "_GMMA_TREND", IntegerToString(fromElliot.oscillator.gmmaTrendCount));
        EaTextUtil::appendField(fromText, prefix + "_GMMA_CROSS", IntegerToString(fromElliot.oscillator.gmmaCrossCount));
        EaTextUtil::appendField(fromText, prefix + "_ELLIOT_LABEL", fromElliot.getLatestPointElliotLabel());
        EaTextUtil::appendField(fromText, prefix + "_ORIGINAL_ELLIOT_INDEX", IntegerToString(latest.orgElliotIndex));
        EaTextUtil::appendField(fromText, prefix + "_ORIGINAL_ELLIOT_LABEL", latest.orgElliotLabel);
        EaTextUtil::appendField(fromText, prefix + "_FE_PERCENT", EaTextUtil::snapshotNumber(latest.fibonacciExpansionPercent));
        EaTextUtil::appendField(fromText, prefix + "_LATEST_TIME", IntegerToString(latest.barTime));
        EaTextUtil::appendField(fromText, prefix + "_LATEST_ADDED", IntegerToString((int)latest.isAddedPoint));

        ZigZagPoint *pivot = fromElliot.getLatestPoint2();
        if (pivot != NULL) {
            EaTextUtil::appendField(fromText, prefix + "_PIVOT_TIME", IntegerToString(pivot.barTime));
            EaTextUtil::appendField(fromText, prefix + "_PIVOT_PRICE", EaTextUtil::snapshotNumber(pivot.rate));
            EaTextUtil::appendField(fromText, prefix + "_PIVOT_HIGH", IntegerToString((int)pivot.isPeak));
        }
    }
};

#endif // MSTNG_EA_ANALYSIS_SNAPSHOT_BUILDER_MQH
