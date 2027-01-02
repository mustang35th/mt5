//+------------------------------------------------------------------+
//|                                       ElliotAnalysisBarState.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ELLIOT_ANALYSIS_BAR_STATE_MQH
#define MSTNG_ELLIOT_ANALYSIS_BAR_STATE_MQH

#include <Mstng\Indicator\ZigZagElliot\Analysis\ElliotAnalysisUpdate.mqh>
#include <Mstng\Indicator\ZigZagElliot\Analysis\ElliotBarDecision.mqh>
#include <Mstng\Indicator\ZigZagElliot\Analysis\ElliotBarProcessingState.mqh>
#include <Mstng\Indicator\ZigZagElliot\Analysis\ElliotUpdateResult.mqh>
#include <Mstng\Indicator\ZigZagElliot\Strength\CurrencyStrengthGapRequirements.mqh>
#include <Mstng\Indicator\ZigZagElliot\Strength\CurrencyStrengthWaitState.mqh>
#include <Mstng\Indicator\ZigZagElliot\Timing\ElliotBarDiagnostics.mqh>

/**
 * 通常タイマー・補完分析・テスターで共有する足ごとの判定状態。
 * 1回の分析で得た時刻と通貨強弱はElliotAnalysisUpdateから受け取り、
 * 再試行をまたぐ処理済み時刻、順位待ち、診断だけを保持する。
 */
class ElliotAnalysisBarState {
public:
    /** 判定の終了時に確定した処理済み足。 */
    ElliotBarProcessingState bars;

    /** 未処理足の追跡とM1の判定時刻の記録。 */
    ElliotBarDiagnostics diagnostics;

    /** 通貨強弱制御の初期化時に決めた順位待ちの対象期間。 */
    CurrencyStrengthGapRequirements gapRequirements;

    /**
     * 初期化・再初期化・終了で同じ足関連状態を破棄する。
     */
    void reset() {
        this.bars.reset();
        this.diagnostics.reset();
        this.gapRequirements.reset();
        this.strengthWait.reset();
    }

    /**
     * 分析中にM5の境界を越えても判定対象がずれないよう、分析開始時の順位対象を固定する。
     */
    void prepareStrength(const ElliotAnalysisUpdate &fromUpdate) {
        this.strengthWait.prepare(this.gapRequirements.needsWait(), fromUpdate.startBarTime,
            this.bars.getLastProcessedTime(), fromUpdate.executionInfo);
    }

    /**
     * 分析前後の足と順位を照合し、M1では実際に判定した時刻を記録する。
     * 処理済み時刻は新規足のアラート処理が完了してから確定する。
     */
    ElliotUpdateResult resolveBar(const ElliotAnalysisUpdate &fromUpdate, const bool fromRequireRanks) {
        datetime decisionTime = 0;
        ElliotUpdateResult result = ElliotBarDecision::resolve(this.bars.isProcessed(fromUpdate.endBarTime),
            fromUpdate.startBarTime, fromUpdate.endBarTime, fromUpdate.executionInfo,
            this.gapRequirements, this.strengthWait, fromUpdate.liveM1, fromRequireRanks, decisionTime,
            fromUpdate.liveM5);
        if (fromUpdate.liveM1 && decisionTime > 0) {
            this.diagnostics.recordM1Time(fromUpdate.endBarTime, decisionTime);
        }

        return result;
    }

private:
    /** 同じ足の再試行で引き継ぐ対象M5時刻と待機期限。 */
    CurrencyStrengthWaitState strengthWait;
};

#endif // MSTNG_ELLIOT_ANALYSIS_BAR_STATE_MQH
