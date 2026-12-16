//+------------------------------------------------------------------+
//|                                 ZigZagElliotMonitorSelection.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZIGZAG_ELLIOT_MONITOR_SELECTION_MQH
#define MSTNG_ZIGZAG_ELLIOT_MONITOR_SELECTION_MQH

#include <Arrays\ArrayObj.mqh>
#include <Mstng\Indicator\ZigZagElliotMonitor\Evaluation\ZigZagElliotMonitorEvaluator.mqh>
#include <Mstng\Indicator\ZigZagElliotMonitor\Scan\ZigZagElliotMonitorProgress.mqh>

/**
 * 共通M1枠の全対象が完了してから表示候補を1件選ぶ。
 * 未完了の枠は次のM1へ持ち越さず、表示の優先度とENTRY判定を分離する。
 */
class ZigZagElliotMonitorSelection {
public:
    /** 対象の共通M1枠。 */
    datetime barTime;

    /** 選定済み・見送り済みならtrue。同一枠では繰り返さない。 */
    bool finished;

    /** 画面に表示する選定状態・理由。 */
    string message;

    /** 最後に手動または自動で表示に成功した正規通貨名。同点時に維持する。 */
    string displayedSymbol;

    /**
     * 選定前の状態で作成する。
     */
    ZigZagElliotMonitorSelection() {
        this.displayedSymbol = "";
        this.reset();
    }

    /**
     * 対象切替・監視再開時に選定枠を初期化する。直前表示通貨は保持する。
     */
    void reset() {
        this.barTime = 0;
        this.finished = false;
        this.message = "全通貨確認後に選定";
    }

    /**
     * 分が変わったら旧候補を失効させる。旧枠が未完了なら見送りを明示する。
     */
    void begin(const datetime fromBarTime, CArrayObj &fromStates) {
        if (fromBarTime <= 0 || this.barTime == fromBarTime) {
            return;
        }

        this.message = "全通貨確認中";
        if (this.barTime > 0 && !this.finished) {
            this.message = "前回M1は未完了のため見送り ・ 全通貨確認中";
        }

        for (int i = 0; i < fromStates.Total(); i++) {
            ZigZagElliotMonitorSymbolState *state = fromStates.At(i);
            if (state != NULL && state.chartStatus.isWaiting()) {
                state.chartStatus.set(ZIGZAG_MONITOR_CHART_EXPIRED);
                state.displayDirty = true;
            }
        }

        this.barTime = fromBarTime;
        this.finished = false;
    }

    /**
     * 同一枠の全件完了後だけ、現在の気配で比較できるENTRYから1件を返す。
     * 戻り値は対象一覧の添字。未完了・候補なし・OFFは-1。
     */
    int select(CArrayObj &fromStates, ZigZagElliotMonitorEvaluator &fromEvaluator, const bool fromAutoOpen) {
        if (this.finished || this.barTime <= 0 || fromStates.Total() <= 0
                || this.barTime != ZigZagElliotMonitorProgress::getCurrentBarTime()) {
            return -1;
        }

        for (int i = 0; i < fromStates.Total(); i++) {
            ZigZagElliotMonitorSymbolState *state = fromStates.At(i);
            if (state == NULL || !state.evaluationState.isProcessed(this.barTime)
                    || !state.result.completed || state.result.barTime != this.barTime) {
                return -1;
            }
        }

        this.finished = true;
        int bestIndex = -1;
        int entryCount = 0;
        for (int i = 0; i < fromStates.Total(); i++) {
            ZigZagElliotMonitorSymbolState *state = fromStates.At(i);
            if (state.result.status != ZIGZAG_MONITOR_ENTRY) {
                continue;
            }

            entryCount++;
            state.displayDirty = true;
            if (!fromEvaluator.prepareAutoDisplay(*state, this.barTime)) {
                state.chartStatus.set(ZIGZAG_MONITOR_CHART_EXCLUDED);
                continue;
            }

            state.chartStatus.set(ZIGZAG_MONITOR_CHART_CANDIDATE);
            if (bestIndex < 0) {
                bestIndex = i;
                continue;
            }

            ZigZagElliotMonitorSymbolState *currentBest = fromStates.At(bestIndex);
            if (state.result.priority.comesBefore(currentBest.result.priority, state.canonicalSymbolName,
                    currentBest.canonicalSymbolName, this.displayedSymbol)) {
                bestIndex = i;
            }
        }

        if (entryCount == 0) {
            this.message = "全通貨確認済み ・ ENTRY候補なし";
            return -1;
        }

        if (bestIndex < 0 || this.barTime != ZigZagElliotMonitorProgress::getCurrentBarTime()) {
            this.message = "全通貨確認済み ・ 気配・足・spread再確認で見送り";
            return -1;
        }

        ZigZagElliotMonitorSymbolState *best = fromStates.At(bestIndex);
        this.message = "優先 " + best.canonicalSymbolName + " ・ " + best.result.priority.getReason();
        if (!fromAutoOpen) {
            best.chartStatus.set(ZIGZAG_MONITOR_CHART_BEST_OFF);
            this.message = "自動表示OFF ・ " + this.message;
            return -1;
        }

        return bestIndex;
    }

    /**
     * 実際にチャートを確保できた場合だけ、次回同点時の維持対象にする。
     */
    void recordDisplay(const string fromSymbol, const ENUM_ZIGZAG_MONITOR_CHART_STATUS fromStatus) {
        if (ZigZagElliotMonitorChartStatus::hasChart(fromStatus)) {
            this.displayedSymbol = fromSymbol;
        }
    }
};

#endif // MSTNG_ZIGZAG_ELLIOT_MONITOR_SELECTION_MQH
