//+------------------------------------------------------------------+
//|                                   Mtf3In3DirectionCorrection.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_MTF3_IN3_DIRECTION_CORRECTION_MQH
#define MSTNG_MTF3_IN3_DIRECTION_CORRECTION_MQH

#include <Mstng\Common\AlertCorrectionTimeFrame.mqh>
#include <Mstng\Common\ElliotCorrectionReason.mqh>
#include <Mstng\ExpertAdvisor\Entry\Mtf3In3HigherTimeFrameDecision.mqh>

/**
 * 通常版・M1 Monitor・統合EAの元分析から、補正対象の上位足を最大2足まで確定する。
 */
class Mtf3In3DirectionCorrection {
public:
    /** 通常版・M1 Monitor・統合EAの対象時間足で有効。 */
    bool enabled;

    /** 補正できない場合の理由。 */
    string reason;

    /** 再分析失敗による準備待ち。 */
    bool pending;

    /**
     * 明示的に有効化した場合のみ適用する。
     */
    Mtf3In3DirectionCorrection() {
        this.enabled = false;
        this.reset();
    }

    /**
     * 前回の失敗状態を破棄する。
     */
    void reset() {
        this.reason = "";
        this.pending = false;
    }

    /**
     * 逆方向の上位足を選び、両EMA200を確認して一度だけ再分析する。領域は戦略が所有する。
     */
    ElliotAll *select(ElliotAll *fromOriginal, MarketContext &fromMarket, const bool fromAllowed,
        ElliotAll *&fromCorrected, ENUM_TIMEFRAMES &fromFirst) {
        this.reset();
        fromFirst = PERIOD_CURRENT;
        ENUM_TIMEFRAMES current = fromMarket.timeFrame;
        if (fromOriginal == NULL || !fromOriginal.isAnalysisSucceeded || fromOriginal.elliotCurrent == NULL
            || fromOriginal.marketContext.timeFrame != current || fromOriginal.marketContext.symbolName != fromMarket.symbolName
            || fromOriginal.getElliot(current) != fromOriginal.elliotCurrent) {
            this.reason = ElliotCorrectionReason::CORRECTION_INPUT_INVALID;
            return NULL;
        }

        bool isBuy = fromOriginal.elliotCurrent.isBuy;
        ENUM_TIMEFRAMES first = PERIOD_CURRENT;
        ENUM_TIMEFRAMES second = PERIOD_CURRENT;
        ENUM_TIMEFRAMES frames[] = {PERIOD_D1, PERIOD_H4, PERIOD_H1, PERIOD_M15, PERIOD_M5, PERIOD_M1};
        Mtf3In3HigherTimeFrameDecision decision;
        for (int i = 0; i < ArraySize(frames); i++) {
            Elliot *frame = fromOriginal.getElliot(frames[i]);
            if (!decision.isDirectionStateValid(frame, frames[i]) || frame.marketContext.symbolName != fromMarket.symbolName) {
                this.reason = ElliotCorrectionReason::CORRECTION_DIRECTION_INVALID;
                return NULL;
            }

            if (frames[i] == current) {
                break;
            }

            if (frame.isBuy != isBuy && !this.appendTarget(current, frames[i], fromAllowed, first, second)) {
                return NULL;
            }
        }

        if (first == PERIOD_CURRENT) {
            return fromOriginal;
        }

        if (!this.matchesEma(fromOriginal, PERIOD_H4, isBuy) || !this.matchesEma(fromOriginal, PERIOD_H1, isBuy)) {
            return NULL;
        }

        if (fromCorrected == NULL) {
            fromCorrected = new ElliotAll(fromMarket);
        }

        if (fromCorrected == NULL || !fromCorrected.analyzeWithDirectionCorrection(fromOriginal, first, isBuy, second)) {
            this.pending = true;
            this.reason = ElliotCorrectionReason::CORRECTION_ANALYSIS_FAILED;
            if (current == PERIOD_M5) {
                this.reason = ElliotCorrectionReason::M5_CORRECTION_ANALYSIS_FAILED;
            }

            return NULL;
        }

        fromFirst = first;

        return fromCorrected;
    }

    /**
     * 補正対象は元のオシレーターを維持し、全足の採用方向が元の現在足と一致することを確認する。
     */
    bool matches(ElliotAll *fromOriginal, ElliotAll *fromSelected, const ENUM_TIMEFRAMES fromFirst, const bool fromIsBuy) {
        if (fromOriginal == NULL || fromSelected == NULL || fromOriginal.elliotCurrent == NULL
            || fromOriginal.elliotCurrent.isBuy != fromIsBuy) {
            return false;
        }

        Mtf3In3HigherTimeFrameDecision decision;
        ENUM_TIMEFRAMES frames[] = {PERIOD_D1, PERIOD_H4, PERIOD_H1, PERIOD_M15, PERIOD_M5, PERIOD_M1};
        for (int i = 0; i < ArraySize(frames); i++) {
            Elliot *frame = fromSelected.getElliot(frames[i]);
            if (frame == NULL || frame.marketContext.symbolName != fromOriginal.marketContext.symbolName) {
                return false;
            }

            if (frames[i] == fromFirst || frames[i] == fromSelected.secondCorrectionTimeFrame) {
                if (!decision.isCorrectedDirectionStateValid(frame, fromOriginal.getElliot(frames[i]), frames[i], fromIsBuy)) {
                    return false;
                }
            } else if (!decision.isDirectionStateValid(frame, frames[i]) || frame.isBuy != fromIsBuy) {
                return false;
            }

            if (frames[i] == fromOriginal.marketContext.timeFrame) {
                return frame == fromSelected.elliotCurrent;
            }
        }

        return false;
    }

private:
    /**
     * M1のM5逆行や3足以上の逆行を部分補正しない。
     */
    bool appendTarget(const ENUM_TIMEFRAMES fromCurrent, const ENUM_TIMEFRAMES fromFrame, const bool fromAllowed,
        ENUM_TIMEFRAMES &fromFirst, ENUM_TIMEFRAMES &fromSecond) {
        if (!fromAllowed) {
            this.reason = ElliotCorrectionReason::CORRECTION_DISABLED;
        } else if (!AlertCorrectionTimeFrame::isAllowed(fromCurrent, fromFrame)) {
            this.reason = ElliotCorrectionReason::M1_M5_DIRECTION_MISMATCH;
        } else if (fromFirst == PERIOD_CURRENT) {
            fromFirst = fromFrame;
        } else if (fromSecond == PERIOD_CURRENT && AlertCorrectionTimeFrame::isPair(fromCurrent, fromFirst, fromFrame)) {
            fromSecond = fromFrame;
        } else {
            this.reason = ElliotCorrectionReason::CORRECTION_LIMIT_EXCEEDED;
        }

        return this.reason == "";
    }

    /**
     * 元の確定足EMA200が有効で現在足と同方向の場合だけ補正を許可する。
     */
    bool matchesEma(ElliotAll *fromOriginal, const ENUM_TIMEFRAMES fromFrame, const bool fromIsBuy) {
        Mtf3In3HigherTimeFrameDecision decision;
        Elliot *frame = fromOriginal.getElliot(fromFrame);
        if (!decision.isEma200DirectionMatched(frame, fromFrame, fromIsBuy)
            || frame.oscillator.ema200.marketContext.symbolName != fromOriginal.marketContext.symbolName
            || !MathIsValidNumber(frame.oscillator.ema200.ema200Shift1)
            || frame.oscillator.ema200.ema200Shift1 <= 0 || frame.oscillator.ema200.ema200Shift1 == EMPTY_VALUE) {
            this.reason = ElliotCorrectionReason::H4_EMA200_UNMATCHED_OR_UNAVAILABLE;
            if (fromFrame == PERIOD_H1) {
                this.reason = ElliotCorrectionReason::H1_EMA200_UNMATCHED_OR_UNAVAILABLE;
            }

            return false;
        }

        return true;
    }
};

#endif // MSTNG_MTF3_IN3_DIRECTION_CORRECTION_MQH
