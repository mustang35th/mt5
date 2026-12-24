//+------------------------------------------------------------------+
//|                                     ElliotDeferredWaveRedraw.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ELLIOT_DEFERRED_WAVE_REDRAW_MQH
#define MSTNG_ELLIOT_DEFERRED_WAVE_REDRAW_MQH

#include <Mstng\Indicator\ZigZagElliot\Analysis\ElliotAnalysisController.mqh>
#include <Mstng\Indicator\ZigZagElliot\Chart\ElliotChartController.mqh>
#include <Mstng\Indicator\ZigZagElliot\Schedule\ElliotAnalysisSchedule.mqh>

/**
 * チャート変更時の波動描画を同じタイマーの分析にまとめる。
 * 旧結果の保留と、遅延時だけ使う復旧描画モードは分析区間を抜けるまでに解除する。
 */
class ElliotDeferredWaveRedraw {
public:
    /**
     * 通常更新と分析がともに予定され、失敗時に戻せる波動がある場合だけ保留を許可する。
     */
    static bool canDefer(const bool fromTimerUpdateDue, ElliotAnalysisController *fromAnalysis,
            ElliotAnalysisSchedule &fromSchedule, const ENUM_TIMEFRAMES fromTimeFrame) {
        if (!fromTimerUpdateDue || fromAnalysis == NULL) {
            return false;
        }

        fromSchedule.prepare(fromTimeFrame);

        return fromSchedule.isDue(GetTickCount64()) && fromAnalysis.canHoldChartResult();
    }

    /**
     * 表示範囲の変更で実際に描画を保留した場合だけ、分析直前に旧結果を退避する。
     */
    ElliotDeferredWaveRedraw(ElliotAnalysisController *fromAnalysis, const bool fromDeferred) {
        this.analysis = NULL;
        this.recoveryChart = NULL;
        if (fromDeferred && fromAnalysis != NULL) {
            this.analysis = fromAnalysis;
            this.analysis.holdChartResult();
        }
    }

    /**
     * 確定前に処理を抜けた場合も旧結果を分析側に戻す。
     */
    ~ElliotDeferredWaveRedraw() {
        this.finish(false);
    }

    /**
     * 描画保留と競合しない遅延復帰時だけ、分析中の描画負荷を抑える。
     */
    void beginRecovery(ElliotChartController *fromChart) {
        if (fromChart == NULL || this.recoveryChart != NULL || this.analysis != NULL) {
            return;
        }

        this.recoveryChart = fromChart;
        this.recoveryChart.setRecoveryDrawing(true);
    }

    /**
     * 分析の計測確定と旧結果の復帰より先に通常描画へ戻す。
     */
    void endRecovery() {
        if (this.recoveryChart != NULL) {
            this.recoveryChart.setRecoveryDrawing(false);
            this.recoveryChart = NULL;
        }
    }

    /**
     * 描画結果を確定し、未描画の場合は旧結果に戻す。
     *
     * @return 復帰した旧結果を現在の表示範囲で描き直す場合だけtrue。
     */
    bool finish(const bool fromDrawn) {
        this.endRecovery();
        if (this.analysis == NULL) {
            return false;
        }

        this.analysis.finishChartResult(fromDrawn);
        this.analysis = NULL;

        return !fromDrawn;
    }

private:
    /** 遅延復帰モードを開始したチャートへの非所有参照。 */
    ElliotChartController *recoveryChart;

    /** 保留した波動を管理する分析コントローラー。確定後はNULL。 */
    ElliotAnalysisController *analysis;
};

#endif // MSTNG_ELLIOT_DEFERRED_WAVE_REDRAW_MQH
