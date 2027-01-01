//+------------------------------------------------------------------+
//|                            CurrencyStrengthElliotChartEvents.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_CURRENCY_STRENGTH_ELLIOT_CHART_EVENTS_MQH
#define MSTNG_CURRENCY_STRENGTH_ELLIOT_CHART_EVENTS_MQH

#include <Mstng\Indicator\CurrencyStrengthElliot\CurrencyStrengthElliotContext.mqh>
#include <Mstng\Indicator\CurrencyStrengthElliot\CurrencyStrengthElliotHistory.mqh>
#include <Mstng\Indicator\CurrencyStrengthElliot\CurrencyStrengthElliotPanels.mqh>
#include <Mstng\Indicator\CurrencyStrengthElliot\CurrencyStrengthElliotSettings.mqh>

/**
 * チャート操作とパネルの連携。
 */
class CurrencyStrengthElliotChartEvents {
public:
    /**
     * Controllerが所有するオブジェクトを参照する。
     */
    void bind(CurrencyStrengthElliotContext &fromState,
            CurrencyStrengthElliotHistory &fromHistory,
            CurrencyStrengthElliotPanels &fromPanels,
            CurrencyStrengthElliotSettings &fromSettings) {
        this.state = GetPointer(fromState);
        this.history = GetPointer(fromHistory);
        this.panels = GetPointer(fromPanels);
        this.settings = GetPointer(fromSettings);
    }

    /**
     * 日足値幅一覧・スコア開閉とソート・地域・通貨名・候補ペア・各表示条件のクリックを処理する。
     *
     * @param fromEventId チャートイベントID。
     * @param fromLongValue 整数イベント引数。
     * @param fromDoubleValue 実数イベント引数。
     * @param fromStringValue クリックしたチャートオブジェクト名。
     */
    void onChartEvent(
        const int fromEventId,
        const long &fromLongValue,
        const double &fromDoubleValue,
        const string &fromStringValue
    ) {
        history.expireRankHistoryNavigation();
        if (fromEventId == CHARTEVENT_CUSTOM + CurrencyStrengthRankHistorySelection::navigationReplyEventId()) {
            history.receiveRankHistoryNavigation(fromLongValue, fromDoubleValue, fromStringValue);

            return;
        }

        if (fromEventId == CHARTEVENT_CUSTOM + CurrencyStrengthRankHistorySelection::sourceClosedEventId()) {
            if (fromStringValue == "CSRH_CLOSE" && fromDoubleValue == (double)state.config.voteWeightMode
                    && state.drawRankComparison != NULL
                    && state.drawRankComparison.isHistoryMode()
                    && fromLongValue == state.drawRankComparison.getHistorySourceId()) {
                DrawChartRedrawBatch redrawBatch;
                history.cancelRankHistoryNavigation();
                state.drawRankComparison.disableHistoryNavigation();
            }

            return;
        }

        if (fromEventId == CHARTEVENT_CUSTOM + CurrencyStrengthRankHistorySelection::eventId()) {
            history.receiveRankHistorySelection(fromLongValue, fromDoubleValue, fromStringValue);

            return;
        }

        if (fromEventId != CHARTEVENT_OBJECT_CLICK) {
            return;
        }

        DrawChartRedrawBatch redrawBatch;
        bool clearedOtherScoreInstances = panels.cleanupOrphanedScorePanels();
        int historyDirection = 0;
        if (state.drawRankComparison != NULL
                && state.drawRankComparison.handleHistoryNavigationClick(fromStringValue, historyDirection)) {
            history.requestRankHistoryNavigation(historyDirection);

            return;
        }

        if (state.drawRankComparison != NULL
                && state.drawRankComparison.isReturnToCurrentClick(fromStringValue)) {
            history.cancelRankHistoryNavigation();
            if (!state.drawRankComparison.returnToCurrent(state.calculator)) {
                state.logger.error(__FUNCTION__, "current rank comparison draw failed");
            }

            panels.drawSelectedRegionRanks();
            panels.synchronizePairSelection(state.entryCandidateList != NULL
                && state.entryCandidateList.isRankingReady());

            return;
        }

        if (state.drawList != NULL
                && state.drawList.handleToggleClick(fromStringValue, clearedOtherScoreInstances)) {
            panels.updateSnapshotHeaderWidth();
            panels.drawScorePanel();
            redrawBatch.finish();
            settings.saveScoreDisplaySettings();

            return;
        }

        if (state.drawList != NULL
                && state.drawList.handleSortClick(fromStringValue)) {
            panels.drawScorePanel();
            redrawBatch.finish();
            settings.saveScoreSortSettings();

            return;
        }

        if (state.drawDailyRangeList != NULL) {
            bool wasCollapsed = state.drawDailyRangeList.isCollapsed();
            if (state.drawDailyRangeList.handleObjectClick(
                    fromStringValue, clearedOtherScoreInstances)) {
                panels.updateSnapshotHeaderWidth();
                panels.drawDailyRangePanel(wasCollapsed && !state.drawDailyRangeList.isCollapsed());
                redrawBatch.finish();
                settings.saveDailyRangeDisplaySettings();

                return;
            }
        }

        if (state.drawEconomicCalendarSchedule != NULL) {
            bool wasCollapsed = state.drawEconomicCalendarSchedule.isCollapsed();
            if (state.drawEconomicCalendarSchedule.handleObjectClick(
                    fromStringValue, clearedOtherScoreInstances)) {
                panels.drawEconomicCalendarPanel(false);
                redrawBatch.finish();
                settings.saveEconomicCalendarDisplaySettings();
                if (wasCollapsed && !state.drawEconomicCalendarSchedule.isCollapsed()) {
                    panels.drawEconomicCalendarPanel(true);
                }

                return;
            }
        }

        if (state.drawEntryCandidateList != NULL
                && state.drawEntryCandidateList.handleFilterClick(fromStringValue)) {
            settings.saveEntryDisplaySettings();
            panels.refreshEntryContinuation();
            bool isDrawn = state.scoreSnapshotReady && state.drawEntryCandidateList.draw(
                state.entryCandidateList, false
            );
            panels.synchronizePairSelection(state.entryCandidateSnapshotReady && isDrawn);

            return;
        }

        if (state.drawRankComparison == NULL) {
            if (state.drawEntryCandidateList != NULL) {
                state.drawEntryCandidateList.isReadyHighlightClick(fromStringValue);
            }

            return;
        }

        if (state.drawRegionRankComparison != NULL
                && state.drawRegionRankComparison.handleObjectClick(fromStringValue)) {
            string regionCurrencies[];
            state.drawRegionRankComparison.getSelectedCurrencies(regionCurrencies);
            state.drawRankComparison.setRegionHighlight(
                state.drawRegionRankComparison.getSelectedRegionName(), regionCurrencies
            );

            return;
        }

        if (state.drawRankComparison.isHistoryMode()) {
            // 現在の候補から保存順位への強調を止め、押下状態だけを解除する。
            if (state.drawEntryCandidateList != NULL) {
                state.drawEntryCandidateList.isReadyHighlightClick(fromStringValue);
            }

            if (state.drawRankComparison.handleObjectClick(fromStringValue)
                    && state.drawRegionRankComparison != NULL) {
                state.drawRegionRankComparison.clearSelection();
            }

            return;
        }

        if (state.drawRankComparison.handleObjectClick(fromStringValue)) {
            state.readyHighlightRequested = false;
            settings.saveEntryDisplaySettings();
            if (state.drawRegionRankComparison != NULL) {
                state.drawRegionRankComparison.clearSelection();
                DrawChartRedrawBatch::request(0);
            }

            if (state.drawEntryCandidateList != NULL) {
                state.drawEntryCandidateList.setReadyHighlightEnabled(
                    state.readyHighlightRequested
                );
                state.drawEntryCandidateList.setSelectedSymbol("");
            }

            return;
        }

        if (state.drawEntryCandidateList == NULL) {
            return;
        }

        if (state.drawEntryCandidateList.isReadyHighlightClick(fromStringValue)) {
            state.readyHighlightRequested = !state.readyHighlightRequested;
            settings.saveEntryDisplaySettings();
            panels.clearRegionSelection();
            panels.synchronizePairSelection(state.entryCandidateSnapshotReady);

            return;
        }

        string symbolName = "";
        if (state.drawEntryCandidateList.getClickedSymbol(
                fromStringValue, symbolName)
                && state.drawRankComparison.togglePairSelection(symbolName)) {
            state.readyHighlightRequested = false;
            settings.saveEntryDisplaySettings();
            if (state.drawRegionRankComparison != NULL) {
                state.drawRegionRankComparison.clearSelection();
                DrawChartRedrawBatch::request(0);
            }

            state.drawEntryCandidateList.setReadyHighlightEnabled(
                state.readyHighlightRequested
            );
            state.drawEntryCandidateList.setSelectedSymbol(
                state.drawRankComparison.getSelectedPair()
            );
        }
    }

private:
    /** イベント間で共有する状態とリソース。 */
    CurrencyStrengthElliotContext *state;

    /** 履歴の選択と前後移動。 */
    CurrencyStrengthElliotHistory *history;

    /** 各パネルの配置、描画と選択の同期。 */
    CurrencyStrengthElliotPanels *panels;

    /** 表示設定の保存と復元。 */
    CurrencyStrengthElliotSettings *settings;
};

#endif // MSTNG_CURRENCY_STRENGTH_ELLIOT_CHART_EVENTS_MQH
