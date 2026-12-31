//+------------------------------------------------------------------+
//|                                        M5DirectionCorrection.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_M5_DIRECTION_CORRECTION_MQH
#define MSTNG_M5_DIRECTION_CORRECTION_MQH

#include <Mstng\Common\ElliotCorrectionReason.mqh>
#include <Mstng\Common\ElliotCorrectionState.mqh>
#include <Mstng\Elliot\ElliotAll.mqh>
#include <Mstng\ExpertAdvisor\Entry\ElliotCorrectionResources.mqh>
#include <Mstng\ExpertAdvisor\Entry\Mtf3In3HigherTimeFrameDecision.mqh>

/**
 * M5方向補正の結果。analysisは借用参照であり、呼出元が元分析・再分析領域を所有する。
 */
struct M5DirectionCorrectionResult {
    /** NONE、REQUIRED、APPLIED、NOT_APPLICABLE、INPUT_INVALID、ANALYSIS_FAILED。 */
    string state;

    /** 既存M5判定と互換の拒否理由コード。 */
    string reason;

    /** 補正対象足。なしはPERIOD_CURRENT。 */
    ENUM_TIMEFRAMES timeFrame;

    /** M5観測の2足検証でのみ使用する下位側の補正対象。 */
    ENUM_TIMEFRAMES secondTimeFrame;

    /** 対象足の補正前方向。未取得は-1。 */
    int originalDirection;

    /** 補正後方向。未取得は-1。 */
    int correctedDirection;

    /** 採用可能な分析への借用参照。対象外・失敗時はNULL。 */
    ElliotAll *analysis;

    /**
     * 判定前の状態へ戻す。
     */
    void clear() {
        this.state = ElliotCorrectionState::INPUT_INVALID;
        this.reason = ElliotCorrectionReason::M5_JUDGMENT_INPUT_INVALID;
        this.timeFrame = PERIOD_CURRENT;
        this.secondTimeFrame = PERIOD_CURRENT;
        this.originalDirection = -1;
        this.correctedDirection = -1;
        this.analysis = NULL;
    }
};

/**
 * 通常版M5・従来M5・観測収集で共有する方向補正。2足補正は観測の検証専用。
 * ENTRY判定、通知、回数加算、DB保存、分析領域の所有は行わない。
 */
class M5DirectionCorrection {
public:
    /**
     * 補正対象を決定する。通常版はD1/H4/H1/M15、従来版はH4/H1。
     * D1除外は既存の比較用戦略だけに使用し、D1自体の入力検証は維持する。
     */
    static void resolve(ElliotAll *fromOriginal, const MarketContext &fromMarket,
            const bool fromD1ToM5Policy, const bool fromRequireD1,
            M5DirectionCorrectionResult &fromResult, const bool fromObserveDouble = false) {
        fromResult.clear();
        if (fromMarket.timeFrame != PERIOD_M5 || fromOriginal == NULL
                || !fromOriginal.isAnalysisSucceeded || fromOriginal.marketContext.timeFrame != PERIOD_M5
                || fromOriginal.marketContext.symbolName != fromMarket.symbolName) {
            return;
        }

        Mtf3In3HigherTimeFrameDecision decision;
        Elliot *current = fromOriginal.getElliot(PERIOD_M5);
        if (!decision.isDirectionStateValid(current, PERIOD_M5)
                || (fromD1ToM5Policy && fromOriginal.elliotCurrent != current)) {
            return;
        }

        ENUM_TIMEFRAMES frames[] = {PERIOD_D1, PERIOD_H4, PERIOD_H1, PERIOD_M15};
        int first = 0;
        int last = 4;
        if (!fromD1ToM5Policy) {
            first = 1;
            last = 3;
        }
        int mismatches = 0;
        ENUM_TIMEFRAMES target = PERIOD_CURRENT;
        ENUM_TIMEFRAMES secondTarget = PERIOD_CURRENT;
        for (int i = first; i < last; i++) {
            Elliot *frame = fromOriginal.getElliot(frames[i]);
            if (!decision.isDirectionStateValid(frame, frames[i])) {
                return;
            }

            if (frame.isBuy != current.isBuy) {
                if (frames[i] == PERIOD_D1 && !fromRequireD1) {
                    continue;
                }

                mismatches++;
                if (mismatches == 1) {
                    target = frames[i];
                } else if (mismatches == 2) {
                    secondTarget = frames[i];
                }
            }
        }

        if (mismatches == 2 && fromObserveDouble && fromD1ToM5Policy && fromRequireD1) {
            fromResult.secondTimeFrame = secondTarget;
        } else if (mismatches > 1) {
            fromResult.state = ElliotCorrectionState::NOT_APPLICABLE;
            fromResult.reason = ElliotCorrectionReason::M5_CORRECTION_NOT_APPLICABLE;
            return;
        }

        fromResult.reason = "";
        if (mismatches == 0) {
            fromResult.state = ElliotCorrectionState::NONE;
            fromResult.analysis = fromOriginal;
            return;
        }

        fromResult.state = ElliotCorrectionState::REQUIRED;
        fromResult.timeFrame = target;
        fromResult.originalDirection = (int)fromOriginal.getElliot(target).isBuy;
        fromResult.correctedDirection = (int)current.isBuy;
    }

    /**
     * 呼出元所有の領域で補正再分析する。失敗時は結果への参照を残さない。
     */
    static bool analyze(ElliotAll *fromOriginal, ElliotAll *fromCorrected,
            M5DirectionCorrectionResult &fromResult) {
        if (fromResult.state != ElliotCorrectionState::REQUIRED) {
            return false;
        }

        fromResult.analysis = NULL;
        if (fromCorrected == NULL || !fromCorrected.analyzeWithDirectionCorrection(
                fromOriginal, fromResult.timeFrame, fromResult.correctedDirection == 1, fromResult.secondTimeFrame)) {
            fromResult.state = ElliotCorrectionState::ANALYSIS_FAILED;
            fromResult.reason = ElliotCorrectionReason::M5_CORRECTION_ANALYSIS_FAILED;
            return false;
        }

        fromResult.state = ElliotCorrectionState::APPLIED;
        fromResult.reason = "";
        fromResult.analysis = fromCorrected;

        return true;
    }

    /**
     * 補正が必要な場合に分析領域を初回だけ確保し、失敗した領域は破棄する。
     * 観測用の詳細理由は解放前に取得し、売買判定では従来の理由コードを保つ。
     */
    static bool analyzeRequired(ElliotAll *fromOriginal, MarketContext &fromMarket,
            ElliotAll *&fromCorrected, M5DirectionCorrectionResult &fromResult,
            const bool fromObservation) {
        if (fromResult.state != ElliotCorrectionState::REQUIRED) {
            return false;
        }

        if (fromCorrected == NULL) {
            fromCorrected = new ElliotAll(fromMarket);
        }

        if (analyze(fromOriginal, fromCorrected, fromResult)) {
            return true;
        }

        if (fromObservation) {
            fromResult.reason = "補正分析領域を確保できません。";
            if (fromCorrected != NULL) {
                fromResult.reason = fromCorrected.getCorrectionFailureReason();
            }
        }

        release(fromCorrected);

        return false;
    }

    /**
     * 呼び出し側が所有する補正分析領域を解放し、参照を解除する。
     */
    static void release(ElliotAll *&fromCorrected) {
        ElliotCorrectionResources::release(fromCorrected);
    }
};

#endif // MSTNG_M5_DIRECTION_CORRECTION_MQH
