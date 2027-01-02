//+------------------------------------------------------------------+
//|                                      ZigZagElliotDecisionLog.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZIG_ZAG_ELLIOT_DECISION_LOG_MQH
#define MSTNG_ZIG_ZAG_ELLIOT_DECISION_LOG_MQH

#include <Mstng\Indicator\ZigZagElliot\Alert\Policy\ZigZagElliotEntryPolicy.mqh>
#include <Mstng\Indicator\ZigZagElliot\Alert\Policy\ZigZagElliotEntryText.mqh>
#include <Mstng\Indicator\ZigZagElliot\Alert\ZigZagElliotJudgmentResult.mqh>
#include <Mstng\Indicator\ZigZagElliot\Analysis\ElliotBarDecision.mqh>
#include <Mstng\Indicator\ZigZagElliot\Strength\ZigZagElliotEntryRanks.mqh>
#include <Mstng\Log\Logger.mqh>
#include <Mstng\Strength\Rank\CurrencyStrengthRankDatabaseProfile.mqh>
#include <Mstng\Util\Util.mqh>

/**
 * 通常版とMonitorで同じ足の完了判定を照合する。DBや回数管理は変更しない。
 */
class ZigZagElliotDecisionLog {
public:
    /**
     * Monitorの仮判定と回数確定後のENTRYを区別して記録する。
     */
    static void write(const string fromSource, ElliotAll *fromOriginal,
            const ZigZagElliotJudgmentResult &fromJudgment, const int fromCount, const bool fromEntry,
            const CurrencyStrengthRankDatabaseProfile fromProfile) {
        ENUM_TIMEFRAMES frame = fromOriginal.marketContext.timeFrame;
        if (!ZigZagElliotEntryPolicy::supportsMonitor(frame) || fromJudgment.pending || Util::isStrategyTester()) {
            return;
        }

        string shortReason = "";
        string reason = ZigZagElliotEntryText::correctionReason(frame, fromJudgment.rejectReason, shortReason);
        if (fromJudgment.higherPointReason != "") {
            reason = fromJudgment.higherPointReason;
        } else if (reason == "") {
            reason = ZigZagElliotEntryText::reason(frame, fromJudgment.step);
        }

        Logger logger(LOG_INFO);
        logger.info(__FUNCTION__, StringFormat(
            "ZZE_DECISION source=%s symbol=%s frame=%s barSrv=%I64d nowSrv=%I64d signalSrv=%I64d buy=%d step=%s correction=%s second=%s "
            "profile=%d targetM5=%I64d rankM5=%I64d longMedium=%s mediumShort=%s spread=%.1f h1=%s h1Mode=%s h1Pips=%.1f "
            "reject=%s reason=[%s] judge=%d count=%d rawEntry=%d entry=%d result=%s",
            fromSource, fromOriginal.marketContext.symbolName, EnumToString(frame),
            (long)fromOriginal.elliotCurrent.currentOhlcBarTime, (long)ElliotBarDecision::serverNow(),
            (long)fromJudgment.signalTime, (int)fromJudgment.signalIsBuy,
            EnumToString(fromJudgment.step), EnumToString(fromJudgment.correctionTimeFrame), EnumToString(fromJudgment.secondCorrectionTimeFrame),
            (int)fromProfile, (long)fromOriginal.currencyStrengthExecutionInfo.targetM5BarTime,
            (long)fromOriginal.currencyStrengthExecutionInfo.pairRankInfo.m5BarTime,
            ZigZagElliotEntryRanks::differenceText(fromOriginal.currencyStrengthExecutionInfo, true),
            ZigZagElliotEntryRanks::differenceText(fromOriginal.currencyStrengthExecutionInfo, false),
            fromOriginal.todayRate.spread, fromJudgment.entryRange.status,
            fromJudgment.entryRange.modeText(), fromJudgment.entryRange.pips, fromJudgment.rejectReason,
            reason, (int)fromJudgment.result.isJudge,
            fromCount, (int)fromJudgment.result.isEntry, (int)fromEntry, fromJudgment.result.entryResult));
    }
};

#endif // MSTNG_ZIG_ZAG_ELLIOT_DECISION_LOG_MQH
