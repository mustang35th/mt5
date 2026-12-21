//+------------------------------------------------------------------+
//|                                    M5CorrectionRecordBuilder.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_M5_CORRECTION_RECORD_BUILDER_MQH
#define MSTNG_M5_CORRECTION_RECORD_BUILDER_MQH

#include <Mstng\Common\ElliotCorrectionState.mqh>
#include <Mstng\Database\ZigZagElliotCorrectionDatabase.mqh>
#include <Mstng\Draw\Panel\Adapter\ElliotPanelParentAdapter.mqh>
#include <Mstng\ExpertAdvisor\Alert\Mtf3In3AlertResult.mqh>
#include <Mstng\ExpertAdvisor\Entry\ElliotEntryReason.mqh>
#include <Mstng\ExpertAdvisor\Entry\M5DirectionCorrection.mqh>
#include <Mstng\Indicator\ZigZagElliot\Correction\M5CorrectionOutcome.mqh>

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

    /**
     * 2足検証の前後パネルを固定し、従来の補正本体には片足補正の対象外を記録する。
     * 変換失敗時も元観測と失敗理由を保存し、片側だけのパネルは残さない。
     */
    static void freezeDouble(ZigZagElliotCorrectionRecord &fromRecord,
            ZigZagElliotDoubleCorrectionRecord &fromDouble, const M5DirectionCorrectionResult &fromResult,
            const int fromLowerDirection) {
        fromDouble.upperTimeFrame = (int)fromResult.timeFrame;
        fromDouble.lowerTimeFrame = (int)fromResult.secondTimeFrame;
        fromDouble.upperDirection = fromResult.originalDirection;
        fromDouble.lowerDirection = fromLowerDirection;
        fromDouble.correctedDirection = fromResult.correctedDirection;
        fromDouble.state = fromRecord.state;
        fromDouble.reason = fromRecord.reason;
        // 再分析失敗時も、DBのNOT NULL制約に合わせて未初期化文字列を残さない。
        fromDouble.originalPanel = "";
        fromDouble.correctedPanel = "";

        if (fromRecord.state == ElliotCorrectionState::APPLIED && fromResult.analysis != NULL) {
            completeDoubleParents(fromResult.analysis, fromRecord.corrected);
        }

        if (fromRecord.state == ElliotCorrectionState::APPLIED
                && (fromRecord.original.symbolName != fromRecord.symbolName
                    || fromRecord.corrected.symbolName != fromRecord.symbolName
                    || !ZigZagElliotCorrectionPanelCodec::encode(fromRecord.original, fromDouble.originalPanel)
                    || !ZigZagElliotCorrectionPanelCodec::encode(fromRecord.corrected, fromDouble.correctedPanel))) {
            fromDouble.state = ElliotCorrectionState::SNAPSHOT_UNAVAILABLE;
            fromDouble.reason = "2足補正の前後パネルを保存形式へ変換できませんでした。";
            fromDouble.originalPanel = "";
            fromDouble.correctedPanel = "";
        }

        fromRecord.original.clear();
        fromRecord.corrected.clear();
        fromRecord.correctionTimeFrame = (int)PERIOD_CURRENT;
        fromRecord.originalDirection = -1;
        fromRecord.correctedDirection = -1;
        M5CorrectionOutcome::apply(fromRecord, ElliotCorrectionState::NOT_APPLICABLE, false, true, "", "");
    }

private:
    /**
     * 2足補正後の追加点で親波を取得できなかった副次波のみ、同じ分析結果で再確認する。
     */
    static void completeDoubleParents(ElliotAll *fromAnalysis, ElliotPanelData &fromPanel) {
        for (int i = 0; i < fromPanel.rowCount; i++) {
            if (fromPanel.frames[i].row.hasParentWave || fromPanel.frames[i].row.isAdded != 1
                    || StringLen(fromPanel.frames[i].row.subWave) == 0) {
                continue;
            }

            Elliot *elliot = fromAnalysis.getElliot((ENUM_TIMEFRAMES)fromPanel.frames[i].timeFrame);
            if (elliot == NULL) {
                continue;
            }

            Wave *wave = elliot.getLatestWave();
            if (wave != NULL) {
                ElliotPanelParentAdapter::fillAt(wave, wave.zigZagPointList.Total() - 1, fromPanel.frames[i].row, true);
            }
        }
    }
};

#endif // MSTNG_M5_CORRECTION_RECORD_BUILDER_MQH
