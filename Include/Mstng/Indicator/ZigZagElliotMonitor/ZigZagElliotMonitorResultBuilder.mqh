//+------------------------------------------------------------------+
//|                             ZigZagElliotMonitorResultBuilder.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZIGZAG_ELLIOT_MONITOR_RESULT_BUILDER_MQH
#define MSTNG_ZIGZAG_ELLIOT_MONITOR_RESULT_BUILDER_MQH

#include <Mstng\Elliot\ElliotAll.mqh>
#include <Mstng\ExpertAdvisor\ExpertAdvisorMTF_3in3.mqh>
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
     * 元分析と戦略は呼出側が確認済みのものを渡し、コピー完了まで解放しない。
     * 取得済みの通貨順位・評価時刻・分析開始フラグは保持する。
     */
    static void captureJudgment(ElliotAll *fromOriginal, ExpertAdvisorMTF_3in3 *fromStrategy,
            const CurrencyStrengthExecutionInfo &fromExecutionInfo,
            const datetime fromSignalTime, const bool fromSignalIsBuy, ZigZagElliotMonitorResult &fromResult) {
        fromResult.directions.capture(fromOriginal, fromStrategy.getJudgmentElliotAll(), fromResult.barTime,
            fromStrategy.getCorrectionTimeFrame());
        fromResult.waves.capture(fromStrategy.getJudgmentElliotAll(), fromResult.barTime,
            fromStrategy.getCorrectionTimeFrame());

        fromResult.details.capture(fromStrategy.getJudgmentElliotAll(), fromStrategy.getJudgeStep(),
            fromExecutionInfo.isMediumShortDirectionAligned(fromSignalIsBuy));
        fromResult.signalTime = fromSignalTime;
        fromResult.isBuy = fromSignalIsBuy;
        fromResult.status = ZIGZAG_MONITOR_NOT_MATCHED;
        fromResult.completed = true;
        fromResult.message = "M1エントリー条件未達";
        fromResult.shortMessage = "M1未達";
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
            fromResult.shortMessage = "ENTRY";
        } else if (fromSignalCount == 1 && fromAlertResult.entryResult == "H1_RANGE_REJECTED") {
            fromResult.details.reason = "同方向のH1親波が値幅閾値以上";
            fromResult.message = "H1親波の値幅が閾値以上のためENTRY見送り";
            fromResult.shortMessage = "H1値幅";
        } else if (fromSignalCount > 1) {
            fromResult.message = "同一シグナルは確認済み";
            fromResult.shortMessage = "確認済み";
        }
    }
};

#endif // MSTNG_ZIGZAG_ELLIOT_MONITOR_RESULT_BUILDER_MQH
