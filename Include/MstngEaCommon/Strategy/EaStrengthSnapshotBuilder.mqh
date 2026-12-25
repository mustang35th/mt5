//+------------------------------------------------------------------+
//|                                    EaStrengthSnapshotBuilder.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_EA_STRENGTH_SNAPSHOT_BUILDER_MQH
#define MSTNG_EA_STRENGTH_SNAPSHOT_BUILDER_MQH

#include <Mstng\Elliot\ElliotAll.mqh>
#include <Mstng\Strength\CurrencyStrengthExecutionInfo.mqh>
#include <MstngEaCommon\Runtime\EaTextUtil.mqh>

/**
 * 判定時に参照した順位と通貨強弱DBの識別情報を記録する。
 */
class EaStrengthSnapshotBuilder {
public:
    /**
     * 今回の判定に使用した順位・増減・参照元を診断値として保存する。
     */
    static void appendCurrencyStrengthSnapshot(string &fromText, ElliotAll *fromElliotAll) {
        CurrencyStrengthExecutionInfo strength = fromElliotAll.currencyStrengthExecutionInfo;
        EaTextUtil::appendField(fromText, "STRENGTH_ENABLED",
            IntegerToString((int)fromElliotAll.isCurrencyStrengthEntryFilterEnabled));
        EaTextUtil::appendField(fromText, "STRENGTH_STATUS", IntegerToString((int)strength.status));
        EaTextUtil::appendField(fromText, "STRENGTH_TARGET", IntegerToString(strength.targetM5BarTime));
        EaTextUtil::appendField(fromText, "STRENGTH_SOURCE", strength.sourceMode);
        EaTextUtil::appendField(fromText, "STRENGTH_FILE", strength.sourceFileName);
        EaTextUtil::appendField(fromText, "STRENGTH_VERSION", strength.calculationVersion);
        EaTextUtil::appendField(fromText, "STRENGTH_RUN", IntegerToString(strength.pairRankInfo.runId));
        EaTextUtil::appendField(fromText, "STRENGTH_LONG_MEDIUM_BASE",
            IntegerToString(strength.pairRankInfo.baseLongMediumTermAverageRank));
        EaTextUtil::appendField(fromText, "STRENGTH_LONG_MEDIUM_QUOTE",
            IntegerToString(strength.pairRankInfo.quoteLongMediumTermAverageRank));
        EaTextUtil::appendField(fromText, "STRENGTH_MEDIUM_SHORT_BASE",
            IntegerToString(strength.pairRankInfo.baseMediumShortTermAverageRank));
        EaTextUtil::appendField(fromText, "STRENGTH_MEDIUM_SHORT_QUOTE",
            IntegerToString(strength.pairRankInfo.quoteMediumShortTermAverageRank));
        EaTextUtil::appendField(fromText, "STRENGTH_LONG_MEDIUM_GAP_ENABLED",
            IntegerToString((int)strength.longMediumGapDirectionFilterEnabled));
        EaTextUtil::appendField(fromText, "STRENGTH_LONG_MEDIUM_GAP_DIRECTION",
            IntegerToString(strength.longMediumGapDirection.direction));
        EaTextUtil::appendField(fromText, "STRENGTH_LONG_MEDIUM_GAP_CHANGE_TIME",
            IntegerToString(strength.longMediumGapDirection.directionChangedAt));
        EaTextUtil::appendField(fromText, "STRENGTH_LONG_MEDIUM_GAP_BEFORE",
            IntegerToString(strength.longMediumGapDirection.lastChangeBeforeGap));
        EaTextUtil::appendField(fromText, "STRENGTH_LONG_MEDIUM_GAP_AFTER",
            IntegerToString(strength.longMediumGapDirection.lastChangeAfterGap));
    }
};

#endif // MSTNG_EA_STRENGTH_SNAPSHOT_BUILDER_MQH
