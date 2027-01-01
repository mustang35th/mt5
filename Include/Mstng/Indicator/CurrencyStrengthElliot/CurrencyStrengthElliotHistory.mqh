//+------------------------------------------------------------------+
//|                                CurrencyStrengthElliotHistory.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_CURRENCY_STRENGTH_ELLIOT_HISTORY_MQH
#define MSTNG_CURRENCY_STRENGTH_ELLIOT_HISTORY_MQH

#include <Mstng\Indicator\CurrencyStrengthElliot\CurrencyStrengthElliotContext.mqh>
#include <Mstng\Indicator\CurrencyStrengthElliot\CurrencyStrengthElliotPanels.mqh>

/**
 * 履歴の選択と前後移動。
 */
class CurrencyStrengthElliotHistory {
public:
    /**
     * 初期状態を設定する。
     */
    CurrencyStrengthElliotHistory() {
        this.rankHistoryRequestId = 0;
        this.rankHistoryRequestTick = 0;
    }

    /**
     * Controllerが所有するオブジェクトを参照する。
     */
    void bind(CurrencyStrengthElliotContext &fromState,
            CurrencyStrengthElliotPanels &fromPanels) {
        this.state = GetPointer(fromState);
        this.panels = GetPointer(fromPanels);
    }

    /**
     * 同一チャート・同じ計算方式の履歴選択を表示へ反映する。
     * 集計・候補判定・DB保存に使用する現在の計算結果は変更しない。
     */
    void receiveRankHistorySelection(const long fromTime, const double fromMode,
            const string fromPayload) {
        if (state.drawRankComparison == NULL) {
            return;
        }

        CurrencyStrengthRankHistorySelection selection;
        if (!selection.decode(fromTime, fromMode, fromPayload, state.config.voteWeightMode)) {
            return;
        }

        DrawChartRedrawBatch redrawBatch;
        cancelRankHistoryNavigation();
        if (state.drawRankComparison.isSameHistorySelection(selection, state.config.voteWeightMode)) {
            return;
        }

        panels.cleanupOrphanedScorePanels();
        if (!state.drawRankComparison.drawHistory(selection, state.config.voteWeightMode)) {
            state.logger.error(__FUNCTION__, "saved rank comparison draw failed");
        }

        if (state.drawRegionRankComparison != NULL) {
            state.drawRegionRankComparison.clearSelection();
        }

        panels.drawSelectedRegionRanks();
        panels.synchronizePairSelection(state.entryCandidateSnapshotReady);
    }

    /**
     * 待機中の要求を無効にする。遅れて届いた応答は要求IDで除外される。
     */
    void cancelRankHistoryNavigation() {
        this.rankHistoryRequestId = 0;
        if (state.drawRankComparison != NULL) {
            state.drawRankComparison.setHistoryNavigationPending(false);
        }
    }

    /**
     * 応答が10秒以上ない場合は再操作可能にする。既存のTimer周期は変更しない。
     */
    void expireRankHistoryNavigation() {
        if (this.rankHistoryRequestId > 0 && GetTickCount64() - this.rankHistoryRequestTick >= 10000) {
            DrawChartRedrawBatch redrawBatch;
            cancelRankHistoryNavigation();
            state.logger.info(__FUNCTION__, "rank history navigation response timeout");
        }
    }

    /**
     * 最初に選んだ履歴インスタンスへ、現在の保存時刻からの前後移動を要求する。
     * 応答待ちの連打は追加要求にしない。
     */
    void requestRankHistoryNavigation(const int fromDirection) {
        if ((fromDirection != -1 && fromDirection != 1) || this.rankHistoryRequestId != 0
                || state.drawRankComparison == NULL
                || !state.drawRankComparison.isHistoryMode()
                || state.drawRankComparison.getHistorySourceId() <= 0) {
            return;
        }

        int requestId = CurrencyStrengthRankHistoryNavigation::nextId();
        if (requestId == 0) {
            state.logger.error(__FUNCTION__, "rank history request ID allocation failed");

            return;
        }

        string payload = "CSRN1|" + IntegerToString(state.drawRankComparison.getHistorySourceId())
            + "|" + IntegerToString(requestId);
        if (!EventChartCustom(ChartID(), CurrencyStrengthRankHistorySelection::navigationEventId(),
                (long)state.drawRankComparison.getHistoryTime(), (double)fromDirection, payload)) {
            state.logger.error(__FUNCTION__, "rank history navigation request failed");

            return;
        }

        this.rankHistoryRequestId = requestId;
        this.rankHistoryRequestTick = GetTickCount64();
        state.drawRankComparison.setHistoryNavigationPending(true);
    }

    /**
     * 自身が待っている要求IDと移動元が一致する応答だけを反映する。
     */
    void receiveRankHistoryNavigation(const long fromTime, const double fromRequestId,
            const string fromPayload) {
        if (this.rankHistoryRequestId <= 0 || fromRequestId != (double)this.rankHistoryRequestId
                || state.drawRankComparison == NULL
                || !state.drawRankComparison.isHistoryMode()) {
            return;
        }

        CurrencyStrengthRankHistorySelection selection;
        if (!selection.decode(fromTime, (double)state.config.voteWeightMode, fromPayload, state.config.voteWeightMode)
                || selection.sourceId != state.drawRankComparison.getHistorySourceId()) {
            return;
        }

        receiveRankHistorySelection(fromTime, (double)state.config.voteWeightMode, fromPayload);
    }

private:
    /** イベント間で共有する状態とリソース。 */
    CurrencyStrengthElliotContext *state;

    /** 各パネルの配置、描画と選択の同期。 */
    CurrencyStrengthElliotPanels *panels;

    /** 未完了の前後移動要求。0は応答待ちなし。 */
    int rankHistoryRequestId;

    /** 前後移動要求を送信した単調増加時刻。 */
    ulong rankHistoryRequestTick;
};

#endif // MSTNG_CURRENCY_STRENGTH_ELLIOT_HISTORY_MQH
