//+------------------------------------------------------------------+
//|                                 CurrencyStrengthElliotPanels.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_CURRENCY_STRENGTH_ELLIOT_PANELS_MQH
#define MSTNG_CURRENCY_STRENGTH_ELLIOT_PANELS_MQH

#include <Mstng\Indicator\CurrencyStrengthElliot\CurrencyStrengthElliotContext.mqh>

/**
 * 各パネルの配置、描画と選択の同期。
 */
class CurrencyStrengthElliotPanels {
public:
    /**
     * Controllerが所有するオブジェクトを参照する。
     */
    void bind(CurrencyStrengthElliotContext &fromState) {
        this.state = GetPointer(fromState);
    }

    /**
     * 通貨順位と同じ現在・履歴モードで地域順位を描く。
     */
    void drawSelectedRegionRanks() {
        if (state.drawRegionRankComparison != NULL
                && !state.drawRegionRankComparison.draw(state.drawRankComparison)) {
            state.logger.error(__FUNCTION__, "currency strength region rank comparison draw failed");
            state.drawRegionRankComparison.clear();
            clearRegionSelection();
        }

        DrawChartRedrawBatch::request(0);
    }

    /**
     * 稼働中の同系統インジケーターが一つの場合だけ、保存チャート由来の旧描画を除去する。
     * OnInitでは自己登録が完了していないため、通常Timerまたはクリックから一度だけ確認する。
     * 複数配置・一覧取得失敗・未登録時は他インスタンスの描画を削除しない。
     *
     * @return 単独配置を確認して旧描画を整理できた場合true。
     */
    bool cleanupOrphanedScorePanels() {
        if (!state.scoreOrphanCleanupPending || Util::isStrategyTester()
                || state.drawList == NULL || state.drawSnapshotHeader == NULL) {
            return false;
        }

        int total = ChartIndicatorsTotal(0, 0);
        if (total < 0) {
            return false;
        }

        int instanceCount = 0;
        for (int i = 0; i < total; i++) {
            string indicatorName = ChartIndicatorName(0, 0, i);
            if (indicatorName == "") {
                return false;
            }

            if (StringFind(indicatorName, "Elliot Currency Strength ") == 0) {
                instanceCount++;
            }
        }

        if (instanceCount == 0) {
            return false;
        }

        if (instanceCount > 1) {
            state.scoreOrphanCleanupPending = false;

            return false;
        }

        DrawChartRedrawBatch redrawBatch;
        bool scoreCleared = state.drawList.clearOtherInstances();
        bool headerCleared = state.drawSnapshotHeader.clearOtherInstances();
        bool dailyRangeCleared = true;
        if (state.drawDailyRangeList != NULL) {
            dailyRangeCleared = state.drawDailyRangeList.clearOtherInstances();
        }

        bool rankCleared = true;
        if (state.drawRankComparison != NULL) {
            rankCleared = state.drawRankComparison.clearOtherInstances();
        }

        bool regionCleared = true;
        if (state.drawRegionRankComparison != NULL) {
            regionCleared = state.drawRegionRankComparison.clearOtherInstances();
        }

        bool calendarCleared = true;
        if (state.drawEconomicCalendarSchedule != NULL) {
            calendarCleared = state.drawEconomicCalendarSchedule.clearOtherInstances();
        }

        bool entryCleared = true;
        if (state.drawEntryCandidateList != NULL) {
            entryCleared = state.drawEntryCandidateList.clearOtherInstances();
        }

        if (!scoreCleared || !headerCleared || !dailyRangeCleared || !rankCleared
                || !regionCleared || !calendarCleared || !entryCleared) {
            return false;
        }

        state.scoreOrphanCleanupPending = false;

        return true;
    }

    /**
     * JST・SRVの日時表示に必要な共通日時欄の固定幅を取得する。
     *
     * @return 共通日時欄の幅。
     */
    int getSnapshotHeaderWidth() {
        return snapshotHeaderWidth;
    }

    /**
     * 共通日時欄の固定幅を反映する。
     * 反映失敗は通常更新で再試行する。
     */
    void updateSnapshotHeaderWidth() {
        if (state.drawSnapshotHeader != NULL
                && !state.drawSnapshotHeader.setWidth(getSnapshotHeaderWidth())) {
            state.logger.error(__FUNCTION__, "currency strength snapshot header width update failed");
        }
    }

    /**
     * 保持中の集計結果でスコアを描画する。再計算や候補の状態更新は行わない。
     * 未集計・直近集計失敗時は、途中の値を使わず開閉できる集計待ちを表示する。
     */
    void drawScorePanel() {
        if (state.drawList == NULL) {
            return;
        }

        CurrencyStrengthCalculator *calculator = NULL;
        if (state.scoreSnapshotReady) {
            calculator = state.calculator;
        }

        if (!state.drawList.draw(calculator)) {
            state.logger.error(__FUNCTION__, "currency strength draw failed");
        }

        // 確定したスコアの高さで位置を更新し、集計待ちへの切替時も同じ描画内で移動する。
        drawDailyRangePanel(false);
    }

    /**
     * 日足値幅一覧の表示を更新する。閉状態では取得せず見出しだけ維持する。
     * 通貨強弱集計の成否とは独立し、並び順・ページ・移動だけなら保持結果を使用する。
     * テスターでは現在時点の日足・換算レートを取得しない。
     *
     * @param fromRefresh 日足と換算レートの再取得を許可する場合true。
     */
    void drawDailyRangePanel(const bool fromRefresh) {
        if (state.drawDailyRangeList == NULL) {
            return;
        }

        bool isTester = Util::isStrategyTester();
        if (isTester && !MQLInfoInteger(MQL_VISUAL_MODE)) {
            return;
        }

        if (state.drawList != NULL
                && !state.drawDailyRangeList.setPosition(
                    state.config.panelXDistance + state.scorePanelOffset,
                    state.config.panelYDistance + state.drawList.getPanelHeight() + stackedPanelGap)) {
            state.logger.error(__FUNCTION__, "currency strength daily range position update failed");
        }

        CurrencyStrengthDailyRangeList *rangeList = NULL;
        if (!isTester) {
            rangeList = state.dailyRangeList;
            if (fromRefresh && rangeList != NULL && !state.drawDailyRangeList.isCollapsed()) {
                rangeList.update(_Symbol);
            }
        }

        if (!state.drawDailyRangeList.draw(rangeList)) {
            state.logger.error(__FUNCTION__, "currency strength daily range draw failed");
        }

        drawEconomicCalendarPanel(fromRefresh);
    }

    /**
     * 日足値幅の右へ経済指標を配置し、開状態だけ取得・表示を更新する。
     * 取得間隔は取得クラスで制限し、クリック時は保持データで即座に描画する。
     *
     * @param fromRefresh 予定の再取得を許可する場合true。
     */
    void drawEconomicCalendarPanel(const bool fromRefresh) {
        if (state.drawEconomicCalendarSchedule == NULL || state.drawDailyRangeList == NULL
                || state.drawList == NULL) {
            return;
        }

        bool isTester = Util::isStrategyTester();
        if (isTester && !MQLInfoInteger(MQL_VISUAL_MODE)) {
            return;
        }

        if (!state.drawEconomicCalendarSchedule.setPosition(
                state.config.panelXDistance + state.scorePanelOffset
                    + state.drawDailyRangeList.getPanelWidth() + panelGap,
                state.config.panelYDistance + state.drawList.getPanelHeight() + stackedPanelGap)) {
            state.logger.error(__FUNCTION__, "economic calendar position update failed");
        }

        EconomicCalendarSchedule *schedule = NULL;
        if (!isTester) {
            schedule = state.economicCalendarSchedule;
            if (fromRefresh && schedule != NULL && !state.drawEconomicCalendarSchedule.isCollapsed()) {
                schedule.update();
            }
        }

        if (!state.drawEconomicCalendarSchedule.draw(schedule)) {
            state.logger.error(__FUNCTION__, "economic calendar draw failed");
        }
    }

    /**
     * 地域強調のみを解除し、手動・READYの選択状態は保持する。
     */
    void clearRegionSelection() {
        if (state.drawRegionRankComparison == NULL) {
            return;
        }

        state.drawRegionRankComparison.clearSelection();
        if (state.drawRankComparison != NULL) {
            string regionCurrencies[];
            state.drawRankComparison.setRegionHighlight("", regionCurrencies);
        }
    }

    /**
     * 最新候補に合わせてペア選択・候補強調とクリック可否を同期する。
     * 表示上限より下も検索する。強調には絞り込み後の表示行だけを使用する。
     * ON/OFF設定を保持し、取得・描画待ちでは強調だけを止め、正常表示時に再開する。
     *
     * @param fromCandidatesReady 最新候補一覧の構築と描画に成功した場合true。
     */
    void synchronizePairSelection(const bool fromCandidatesReady) {
        if (state.drawRankComparison != NULL
                && state.drawRankComparison.isHistoryMode()) {
            state.entryCandidateSnapshotReady = fromCandidatesReady;
            if (state.drawEntryCandidateList != NULL) {
                state.drawEntryCandidateList.setPairSelectionEnabled(false);
                state.drawEntryCandidateList.setReadyHighlightEnabled(false);
                state.drawEntryCandidateList.setSelectedSymbol("");
            }

            return;
        }

        bool canSelectPair = fromCandidatesReady
            && state.drawRankComparison != NULL
            && state.drawRankComparison.isRankingReady();
        state.entryCandidateSnapshotReady = canSelectPair;
        if (state.drawEntryCandidateList != NULL) {
            state.drawEntryCandidateList.setPairSelectionEnabled(
                canSelectPair
            );
        }

        if (state.drawRankComparison == NULL) {
            if (state.drawEntryCandidateList != NULL) {
                state.drawEntryCandidateList.setReadyHighlightEnabled(false);
                state.drawEntryCandidateList.setSelectedSymbol("");
            }

            return;
        }

        string readySymbols[];
        bool canHighlightReady = state.readyHighlightRequested && canSelectPair
            && state.drawEntryCandidateList != NULL;
        if (canHighlightReady) {
            state.drawEntryCandidateList.getDisplayedReadySymbols(readySymbols);
        }

        state.drawRankComparison.setReadyHighlight(canHighlightReady, readySymbols);

        string selectedPair = state.drawRankComparison.getSelectedPair();
        if (selectedPair != "") {
            bool isCandidate = false;
            if (fromCandidatesReady
                    && state.entryCandidateList != NULL
                    && state.entryCandidateList.isRankingReady()) {
                for (int i = 0; i < state.entryCandidateList.size(); i++) {
                    CurrencyStrengthEntryCandidate candidate;
                    if (state.entryCandidateList.get(i, candidate)
                            && candidate.symbolName == selectedPair && state.drawEntryCandidateList != NULL
                            && state.drawEntryCandidateList.matchesFilter(candidate)) {
                        isCandidate = true;
                        break;
                    }
                }
            }

            if (!isCandidate) {
                state.drawRankComparison.clearPairSelection();
            }
        }

        if (state.drawEntryCandidateList != NULL) {
            state.drawEntryCandidateList.setReadyHighlightEnabled(
                state.readyHighlightRequested
            );
            state.drawEntryCandidateList.setSelectedSymbol(
                state.drawRankComparison.getSelectedPair()
            );
        }
    }

    /**
     * 継続モードでだけ履歴を参照し、現在候補へ3時間の継続判定を付与する。
     * 通常モード・テスター・集計待ちでは履歴検索を行わない。
     */
    void refreshEntryContinuation() {
        if (state.drawEntryCandidateList == NULL || state.entryCandidateList == NULL
                || !state.drawEntryCandidateList.isContinuationMode()) {
            return;
        }

        state.drawEntryCandidateList.setContinuationStatus("");
        if (Util::isStrategyTester()) {
            state.entryCandidateList.clearContinuation();
            state.drawEntryCandidateList.setContinuationStatus("通常チャート専用");

            return;
        }

        if (!state.scoreSnapshotReady || state.entryCandidateM5BarTime <= 0
                || !state.entryCandidateList.isRankingReady()) {
            state.entryCandidateList.clearContinuation();
            state.drawEntryCandidateList.setContinuationStatus("集計待ち");

            return;
        }

        if (state.trendContinuationProvider == NULL) {
            state.trendContinuationProvider = new CurrencyStrengthTrendContinuationProvider(
                state.config.databaseFileName, state.config.databaseSplitByYear, state.config.databaseUseCommonFolder, state.config.voteWeightMode,
                AccountInfoString(ACCOUNT_SERVER), AccountInfoInteger(ACCOUNT_LOGIN));
        }

        if (state.trendContinuationProvider == NULL
                || !state.trendContinuationProvider.update(
                    state.entryCandidateList, state.entryCandidateM5BarTime)) {
            state.entryCandidateList.clearContinuation();
            state.drawEntryCandidateList.setContinuationStatus("履歴取得失敗");
        }
    }

private:
    /** イベント間で共有する状態とリソース。 */
    CurrencyStrengthElliotContext *state;
};

#endif // MSTNG_CURRENCY_STRENGTH_ELLIOT_PANELS_MQH
