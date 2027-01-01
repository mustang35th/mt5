//+------------------------------------------------------------------+
//|                                  Mtf3In3IndicatorEntryFilter.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_MTF3_IN3_INDICATOR_ENTRY_FILTER_MQH
#define MSTNG_MTF3_IN3_INDICATOR_ENTRY_FILTER_MQH

#include <Mstng\Common\MarketContext.mqh>
#include <Mstng\Elliot\Decision\H1RangeWarningAnalyzer.mqh>
#include <Mstng\ExpertAdvisor\Alert\Mtf3In3AlertResult.mqh>
#include <Mstng\ExpertAdvisor\Entry\ElliotEntryReason.mqh>
#include <Mstng\ExpertAdvisor\Entry\Mtf3In3HigherTimeFrameDecision.mqh>
#include <Mstng\Indicator\ZigZagElliot\Alert\Policy\ZigZagElliotEntryPolicy.mqh>
#include <Mstng\Log\Logger.mqh>

/**
 * M1・M5の日足方向とM15・H1の主波番号・分析方向を時間足ごとに共有する。
 * 通常版M1・M5・M15とMonitorでシグナル成立前のEMA200確認を共有する。
 * 初回成立後のH1親波の値幅制限は通常版H1でも共有する。
 * 回数管理や波動の再分析は行わない。
 */
class Mtf3In3IndicatorEntryFilter {
public:
    /**
     * 銘柄・方向を確認した実測EMA200が取得済みの正の価格かを判定する。
     */
    static bool isValidEma200Price(const double fromPrice) {
        return MathIsValidNumber(fromPrice) && fromPrice != EMPTY_VALUE && fromPrice > 0.0;
    }

    /**
     * M1・M5で採用した日足が同一銘柄で、最新波動の方向が売買方向と一致するか確認する。
     */
    static bool matchesDailyWave(ElliotAll *fromAdopted, const string fromSymbol, const bool fromIsBuy) {
        if (fromAdopted == NULL) {
            return false;
        }

        Elliot *d1 = fromAdopted.getElliot(PERIOD_D1);
        if (d1 == NULL || d1.marketContext.timeFrame != PERIOD_D1
                || d1.marketContext.symbolName != fromSymbol) {
            return false;
        }

        return matchesLatestWaveDirection(d1, fromIsBuy);
    }

    /**
     * 各時間足で採用した日足の最新波動と終点があり、売買方向と一致するか確認する。
     */
    static bool matchesLatestWaveDirection(Elliot *fromDaily, const bool fromIsBuy) {
        return fromDaily != NULL && fromDaily.getLatestWave() != NULL && fromDaily.getLatestPoint() != NULL
            && fromDaily.getLatestWave().isUptrend == fromIsBuy;
    }

    /**
     * M15・H1の対象時間足を確認した後、主波の番号だけを判定する。
     */
    static bool isEntryWavePoint(ZigZagPoint *fromPoint) {
        return fromPoint != NULL && (fromPoint.elliotLabel == "1" || fromPoint.elliotLabel == "3"
            || fromPoint.elliotLabel == "5");
    }

    /**
     * M15・H1の個別判定で採用分析を上位足から確認する。現在足自身の補正は許可しない。
     */
    static bool matchesAnalysisDirections(ElliotAll *fromAdopted, ElliotAll *fromSource,
            const ENUM_TIMEFRAMES &fromFrames[], const ENUM_TIMEFRAMES fromCorrected,
            const MarketContext &fromContext, const bool fromIsBuy) {
        if (fromAdopted == NULL || ArraySize(fromFrames) == 0) {
            return false;
        }

        Mtf3In3HigherTimeFrameDecision decision;
        for (int i = 0; i < ArraySize(fromFrames); i++) {
            ENUM_TIMEFRAMES frame = fromFrames[i];
            Elliot *analysis = fromAdopted.getElliot(frame);
            if (analysis == NULL || analysis.marketContext.symbolName != fromContext.symbolName) {
                return false;
            }

            if (frame == fromCorrected) {
                if (fromSource == NULL || frame == fromContext.timeFrame || !decision.isCorrectedDirectionStateValid(
                        analysis, fromSource.getElliot(frame), frame, fromIsBuy)) {
                    return false;
                }
            } else if (!decision.isDirectionStateValid(analysis, frame) || analysis.isBuy != fromIsBuy) {
                return false;
            }
        }

        return true;
    }

    /**
     * 戦略の時間足からH4必須設定を取得し、補正前の分析でシグナルを確認する。
     */
    static Mtf3In3JudgeStep evaluateFrameEma200(const ENUM_TIMEFRAMES fromTimeFrame,
            const bool fromH1Matched, ElliotAll *fromSource, const string fromSymbol, const bool fromIsBuy) {
        ZigZagElliotEntryPolicy policy;
        if (!policy.load(fromTimeFrame)) {
            return MTF3IN3_JUDGE_NOT_EVALUATED;
        }

        return evaluateEma200(fromH1Matched, policy.requireH4Ema200, fromSource, fromSymbol, fromIsBuy);
    }

    /**
     * 初回成立後に戦略の時間足の設定を適用し、採用分析のH1親波を確認する。
     */
    static bool isFrameRangeAllowed(const ENUM_TIMEFRAMES fromTimeFrame, ElliotAll *fromAdopted,
            const bool fromIsBuy, const MarketContext &fromContext, H1RangeWarning &fromRange,
            Logger &fromLogger, string &fromRejectReason) {
        ZigZagElliotEntryPolicy policy;
        if (!policy.load(fromTimeFrame)) {
            return false;
        }

        return isH1RangeAllowed(fromAdopted, fromIsBuy, policy.limitH1Range, policy.rangeMode,
            fromContext, fromRange, fromLogger, fromRejectReason);
    }

    /**
     * 各時間足で判定済みのH1方向に続き、補正前のH4実測値を確認する。
     * 方向なし・逆方向・取得不可は初回シグナルを消費しない。
     */
    static Mtf3In3JudgeStep evaluateEma200(const bool fromH1Matched, const bool fromRequireH4,
            ElliotAll *fromSource, const string fromSymbol, const bool fromIsBuy) {
        if (!fromH1Matched) {
            return MTF3IN3_JUDGE_EMA200;
        }

        if (!fromRequireH4) {
            return MTF3IN3_JUDGE_PASSED;
        }

        if (fromSource == NULL || !fromSource.isAnalysisSucceeded) {
            return MTF3IN3_JUDGE_H4_EMA200_UNAVAILABLE;
        }

        Elliot *h4 = fromSource.getElliot(PERIOD_H4);
        Mtf3In3HigherTimeFrameDecision decision;
        if (!decision.isEma200StateValid(h4, PERIOD_H4)
                || h4.marketContext.symbolName != fromSymbol
                || h4.oscillator.ema200.marketContext.symbolName != fromSymbol) {
            return MTF3IN3_JUDGE_H4_EMA200_UNAVAILABLE;
        }

        // 初期状態のラベルもNONEのため、実測値の有無を先に確認する。
        double emaPrice = h4.oscillator.ema200.ema200Shift1;
        if (!isValidEma200Price(emaPrice)) {
            return MTF3IN3_JUDGE_H4_EMA200_UNAVAILABLE;
        }

        if (!h4.oscillator.ema200.isBuy && !h4.oscillator.ema200.isSell) {
            return MTF3IN3_JUDGE_H4_EMA200_NONE;
        }

        if (h4.oscillator.ema200.isBuy != fromIsBuy) {
            return MTF3IN3_JUDGE_H4_EMA200_MISMATCH;
        }

        return MTF3IN3_JUDGE_PASSED;
    }

    /**
     * 初回シグナルの採用分析で、同方向のH1親波が統計閾値以上ならENTRYを見送る。
     * 注意表示の設定は使用しない。統計対象外・判定不能は許可し、判定不能時はログに残す。
     *
     * @param fromRange 同一の採用分析で通知にも利用できる値幅判定結果。
     * @param fromRejectReason 見送り時にアラートDBへ保存する結果コード。
     */
    static bool isH1RangeAllowed(ElliotAll *fromAdopted, const bool fromIsBuy,
            const bool fromEnabled, const H1RangeWarningMode fromMode, const MarketContext &fromContext,
            H1RangeWarning &fromRange, Logger &fromLogger, string &fromRejectReason) {
        fromRejectReason = "";
        if (!fromEnabled) {
            fromRange.clear();

            return true;
        }

        JpyPipConversion conversion;
        conversion.clear();
        H1RangeWarningAnalyzer::build(fromAdopted, true, 0.0, fromIsBuy, conversion,
            fromRange, fromMode);
        if (fromRange.status == "WARN") {
            fromRejectReason = ElliotEntryReason::H1_RANGE_REJECTED;

            return false;
        }
        if (fromRange.status == "UNKNOWN") {
            fromLogger.info(__FUNCTION__, StringFormat(
                "%s H1 range filter symbol=%s wave=%d mode=%s status=UNKNOWN action=ALLOW",
                fromContext.timeFrameLabel, fromContext.symbolName, fromRange.parentWaveIndex, fromRange.modeText()));
        }

        return true;
    }
};

#endif // MSTNG_MTF3_IN3_INDICATOR_ENTRY_FILTER_MQH
