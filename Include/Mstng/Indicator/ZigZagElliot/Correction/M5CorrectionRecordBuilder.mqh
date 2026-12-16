//+------------------------------------------------------------------+
//|                                    M5CorrectionRecordBuilder.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_M5_CORRECTION_RECORD_BUILDER_MQH
#define MSTNG_M5_CORRECTION_RECORD_BUILDER_MQH

#include <Mstng\Common\ElliotCorrectionState.mqh>
#include <Mstng\Database\ZigZagElliotCorrectionDatabase.mqh>
#include <Mstng\ExpertAdvisor\Alert\Mtf3In3AlertResult.mqh>
#include <Mstng\ExpertAdvisor\Entry\ElliotEntryReason.mqh>
#include <Mstng\ExpertAdvisor\Entry\M5DirectionCorrection.mqh>

/**
 * 分析済みの値からM5補正の保存レコードを組み立てる。
 * 通常判定の売買結果と観測専用の記録を区別し、分析参照は保存しない。
 */
class M5CorrectionRecordBuilder {
public:
    /**
     * 確認済みの元分析から銘柄・対象足・分析時刻を固定する。未取得の方向は不明とする。
     */
    static void initialize(ElliotAll *fromOriginal, ZigZagElliotCorrectionRecord &fromRecord) {
        ZeroMemory(fromRecord);
        fromRecord.symbolName = fromOriginal.marketContext.symbolName;
        fromRecord.barTime = fromOriginal.elliotCurrent.currentOhlcBarTime;
        fromRecord.analysisTime = fromOriginal.tradeTimeInfo.serverTime;
        fromRecord.originalDirection = -1;
        fromRecord.correctedDirection = -1;
    }

    /**
     * 通常版は実際の売買判定を記録し、補正採用時だけ比較パネルと対象足の方向を保存する。
     */
    static void applyJudgment(ZigZagElliotCorrectionRecord &fromRecord, const Mtf3In3AlertResult &fromResult,
            const ElliotPanelComparisonData &fromComparison, ElliotAll *fromOriginal, ElliotAll *fromSelected) {
        fromRecord.isJudge = fromResult.isJudge;
        fromRecord.isAlert = fromResult.isAlert;
        fromRecord.isEntryEvaluated = fromResult.isEntryEvaluated;
        fromRecord.isEntry = fromResult.isEntry;
        fromRecord.entryResult = fromResult.entryResult;
        if (fromRecord.state != ElliotCorrectionState::APPLIED || fromSelected == NULL) {
            return;
        }

        fromRecord.original = fromComparison.original;
        fromRecord.corrected = fromComparison.corrected;

        ENUM_TIMEFRAMES timeFrame = (ENUM_TIMEFRAMES)fromRecord.correctionTimeFrame;
        Elliot *originalFrame = fromOriginal.getElliot(timeFrame);
        Elliot *correctedFrame = fromSelected.getElliot(timeFrame);
        if (originalFrame != NULL && correctedFrame != NULL) {
            fromRecord.originalDirection = (int)originalFrame.isBuy;
            fromRecord.correctedDirection = (int)correctedFrame.isBuy;
        }
    }

    /**
     * 全通貨観測は売買判定を行わず、再分析失敗時も判明した補正対象と予定方向を記録する。
     */
    static void applyObservation(ZigZagElliotCorrectionRecord &fromRecord, const M5DirectionCorrectionResult &fromResult) {
        fromRecord.entryResult = ElliotEntryReason::OBSERVATION_ONLY;
        fromRecord.correctionTimeFrame = (int)fromResult.timeFrame;
        fromRecord.originalDirection = fromResult.originalDirection;
        fromRecord.correctedDirection = fromResult.correctedDirection;
    }
};

#endif // MSTNG_M5_CORRECTION_RECORD_BUILDER_MQH
