//+------------------------------------------------------------------+
//|                             ZigZagElliotMonitorResultBuilder.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZIGZAG_ELLIOT_MONITOR_RESULT_BUILDER_MQH
#define MSTNG_ZIGZAG_ELLIOT_MONITOR_RESULT_BUILDER_MQH

#include <Mstng\Common\ElliotCorrectionReason.mqh>
#include <Mstng\Elliot\ElliotAll.mqh>
#include <Mstng\ExpertAdvisor\Entry\ElliotEntryReason.mqh>
#include <Mstng\ExpertAdvisor\ExpertAdvisorMTF_3in3.mqh>
#include <Mstng\Indicator\ZigZagElliot\Alert\ZigZagElliotJudgmentResult.mqh>
#include <Mstng\Indicator\ZigZagElliotMonitor\ZigZagElliotMonitorFrame.mqh>
#include <Mstng\Indicator\ZigZagElliotMonitor\ZigZagElliotMonitorTypes.mqh>
#include <Mstng\Strength\CurrencyStrengthExecutionInfo.mqh>

/**
 * 安定性確認済みの分析・判定から、Monitorの表示用結果を組み立てる。
 * 分析や回数加算は行わず、借用した分析への参照を結果へ残さない。
 */
class ZigZagElliotMonitorResultBuilder {
public:
    /**
     * 補正待ちでない安定した判定から、方向・波動・条件詳細と未達時の表示を設定する。
     * 元分析と判定結果は呼出側が確認済みのものを渡し、コピー完了まで解放しない。
     * 取得済みの通貨順位・評価時刻・分析開始フラグは保持する。
     */
    static void captureJudgment(ElliotAll *fromOriginal, const ZigZagElliotJudgmentResult &fromJudgment,
            const Mtf3In3JudgeStep fromStep,
            const CurrencyStrengthExecutionInfo &fromExecutionInfo,
            const datetime fromSignalTime, const bool fromSignalIsBuy, ZigZagElliotMonitorResult &fromResult) {
        ElliotAll *adopted = fromJudgment.selected;
        fromResult.waves.capture(adopted, fromResult.barTime, fromJudgment.correctionTimeFrame);
        fromResult.directions.capture(fromOriginal, adopted, fromResult.barTime,
            fromResult.waves.correctionTimeFrame, fromResult.waves.secondCorrectionTimeFrame);

        bool strengthMatched = fromExecutionInfo.isMediumShortDirectionAligned(fromSignalIsBuy);
        if (_Period == PERIOD_M5) {
            strengthMatched = fromExecutionInfo.isDirectionAligned(fromSignalIsBuy);
        }

        fromResult.details.capture(adopted, fromStep, strengthMatched);
        fromResult.signalTime = fromSignalTime;
        fromResult.isBuy = fromSignalIsBuy;
        fromResult.status = ZIGZAG_MONITOR_NOT_MATCHED;
        fromResult.completed = true;
        fromResult.message = MonitorFrame::label() + "エントリー条件未達";
        fromResult.reasonCode = ZIGZAG_MONITOR_REASON_M1;
        fromResult.shortMessage = MonitorFrame::label() + "未達";

        if (adopted == NULL) {
            ZigZagElliotMonitorResultBuilder::applyCorrectionRejection(
                fromJudgment.rejectReason, fromResult);
            return;
        }

        if (fromStep == MTF3IN3_JUDGE_H4_EMA200_MISMATCH) {
            fromResult.details.reason = "H4 EMA200が逆方向";
            fromResult.shortMessage = "H4逆方向";
        } else if (fromStep == MTF3IN3_JUDGE_H4_EMA200_NONE) {
            fromResult.details.reason = "H4 EMA200方向なし";
            fromResult.shortMessage = "H4 NONE";
        } else if (fromStep == MTF3IN3_JUDGE_H4_EMA200_UNAVAILABLE) {
            fromResult.details.reason = "H4 EMA200取得不可";
            fromResult.shortMessage = "H4取得不可";
        } else {
            return;
        }

        fromResult.reasonCode = ZIGZAG_MONITOR_REASON_H4_EMA;
        fromResult.message = fromResult.details.reason + "のためシグナル未成立";
    }

    /**
     * 判定済みの監視足の条件未達に準備方向を表示する。ENTRY・再試行・回数には影響させない。
     */
    static void applyPreparation(const int fromDirection, ZigZagElliotMonitorResult &fromResult) {
        if (fromDirection == 0) {
            return;
        }

        fromResult.preparationDirection = fromDirection;
        fromResult.shortMessage = "売り準備";
        if (fromDirection > 0) {
            fromResult.shortMessage = "買い準備";
        }

        fromResult.message = fromResult.shortMessage + "（" + fromResult.details.reason + "）後続条件は未評価";
    }

    /**
     * isJudge成立時に呼出側で加算した回数を反映し、初回ENTRYまたは確認済みを表示する。
     * captureJudgment後に呼び、初回のH1値幅見送りは未達のまま理由を表示する。
     */
    static void applySignalCount(ExpertAdvisorMTF_3in3 *fromStrategy, const Mtf3In3AlertResult &fromAlertResult,
            const int fromSignalCount, ZigZagElliotMonitorResult &fromResult) {
        fromResult.details.signalCount = fromSignalCount;
        if (fromSignalCount == 1 && fromAlertResult.isEntry) {
            fromResult.status = ZIGZAG_MONITOR_ENTRY;
            fromResult.message = fromStrategy.getJudgmentAlertText();
            fromResult.reasonCode = ZIGZAG_MONITOR_REASON_NONE;
            fromResult.shortMessage = "ENTRY";
        } else if (fromSignalCount == 1 && fromAlertResult.entryResult == ElliotEntryReason::H1_RANGE_REJECTED) {
            fromResult.details.reason = "同方向のH1親波が値幅閾値以上";
            fromResult.message = "H1親波の値幅が閾値以上のためENTRY見送り";
            fromResult.reasonCode = ZIGZAG_MONITOR_REASON_H1_RANGE;
            fromResult.shortMessage = "H1値幅";
        } else if (fromSignalCount > 1) {
            fromResult.message = "同一シグナルは確認済み";
            fromResult.reasonCode = ZIGZAG_MONITOR_REASON_CONFIRMED;
            fromResult.shortMessage = "確認済み";
        }
    }

private:
    /**
     * 戦略が分析を採用しなかった理由を表示する。補正待ちは呼出元で再試行する。
     */
    static void applyCorrectionRejection(const string fromReason, ZigZagElliotMonitorResult &fromResult) {
        string frame = ElliotCorrectionReason::emaLabel(fromReason);
        if (fromReason == ElliotCorrectionReason::M1_M5_DIRECTION_MISMATCH) {
            fromResult.shortMessage = "M5逆方向";
            fromResult.details.reason = "M5がM1と逆方向のため補正対象外";
        } else if (fromReason == ElliotCorrectionReason::CORRECTION_LIMIT_EXCEEDED) {
            fromResult.shortMessage = "補正上限超";
            fromResult.details.reason = "D1・H4・H1・M15のうち逆方向が3足以上";
        } else if (frame != "") {
            fromResult.shortMessage = frame + "補正不可";
            fromResult.details.reason = "補正前の" + frame + " EMA200が" + MonitorFrame::label() + "方向と不一致または取得不可";
        } else if (fromReason == ElliotCorrectionReason::CORRECTION_DIRECTION_INVALID) {
            fromResult.shortMessage = "方向不正";
            fromResult.details.reason = "補正前の売買方向を確認できません";
        } else if (fromReason == ElliotCorrectionReason::CORRECTION_INPUT_INVALID) {
            fromResult.shortMessage = "元分析不正";
            fromResult.details.reason = "補正前の" + MonitorFrame::label() + "分析が無効です";
        } else if (fromReason == ElliotCorrectionReason::CORRECTION_DISABLED) {
            fromResult.shortMessage = "補正無効";
            fromResult.details.reason = "方向補正が無効です";
        } else {
            return;
        }

        fromResult.message = fromResult.details.reason;
    }
};

#endif // MSTNG_ZIGZAG_ELLIOT_MONITOR_RESULT_BUILDER_MQH
