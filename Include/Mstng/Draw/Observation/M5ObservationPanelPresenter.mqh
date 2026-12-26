//+------------------------------------------------------------------+
//|                                  M5ObservationPanelPresenter.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_M5_OBSERVATION_PANEL_PRESENTER_MQH
#define MSTNG_M5_OBSERVATION_PANEL_PRESENTER_MQH

#include <Mstng\Common\DrawWorkload.mqh>
#include <Mstng\Database\Query\ZigZagElliotM5ObservationHistoryData.mqh>
#include <Mstng\Draw\Observation\M5ObservationNavigation.mqh>
#include <Mstng\Draw\Observation\M5ObservationPanelCache.mqh>
#include <Mstng\Draw\Panel\DrawElliotPanel.mqh>

/**
 * 保存観測のパネル表示を組み立て、読込済みの観測から前後の移動先を決める。
 */
class M5ObservationPanelPresenter {
public:
    /**
     * 表示先のチャートを設定する。
     */
    void initialize(const long fromChartId) {
        this.chartId = fromChartId;
        this.panel = NULL;
        this.navigationPrepared = false;
    }

    /**
     * 現在値と保存値を共有するパネルを接続する。所有権は受け取らない。
     */
    void setPanel(DrawElliotPanel *fromPanel) {
        this.panel = fromPanel;
        this.navigationPrepared = false;
    }

    /**
     * 選択時に使う詳細取得元を接続する。所有権は表示コントローラーに残す。
     */
    void setDetailSource(M5ObservationDetailSource *fromSource) {
        this.savedPanelCache.setDetailSource(fromSource);
    }

    /**
     * 更新区間に選択時刻が含まれる場合、保存パネルの組み立て結果を無効にする。
     * 範囲省略時は常に無効化し、次の参照まで表示中の保存値は保持する。
     */
    void invalidateSavedPanel(const datetime fromStart = 0, const datetime fromEnd = 0) {
        this.navigationPrepared = false;
        this.savedPanelCache.invalidate(fromStart, fromEnd);
    }

    /**
     * 保存表示中または描画要求があれば同期する。削除通知だけならタイマーの照合に任せる。
     */
    bool requiresUpdate() {
        return this.panel != NULL && (this.panel.isSavedObservationMode() || this.panel.hasDrawRequest());
    }

    /**
     * 保存観測を選択しているときだけ選択時刻を返す。
     */
    datetime getSelectedObservationTime() {
        if (this.panel == NULL || !this.panel.isSavedObservationMode()) {
            return 0;
        }

        return this.panel.getSavedTime();
    }

    /**
     * 保存観測の表示中だけ指定方向の移動先を求める。
     */
    int navigationTarget(const M5ObservationSummary &fromRecords[], const int fromDirection) {
        if (this.panel == NULL || !this.panel.isSavedObservationMode()) {
            return -1;
        }

        return this.findAdjacentRecordIndex(fromRecords, this.panel.getSavedTime(), fromDirection);
    }

    /**
     * ローソク足の選択と前後ボタンに対応するパネルデータを準備する。
     */
    void prepareSelection(const M5ObservationSummary &fromRecords[], const int fromIndex,
            const int fromDigits, const M5ObservationHistoryStrength &fromStrength) {
        this.prepareSavedPanelData(fromRecords[fromIndex], fromDigits, fromStrength);
        this.navigationPrepared = false;
        this.updatePanelNavigation(fromRecords);
        this.navigationPrepared = true;
    }

    /**
     * 準備済みの保存観測を表示する。
     */
    void showSelection() {
        this.panel.showSaved(this.savedPanelCache.data);
    }

    /**
     * 差分描画の完了後にパネルの重なり順と保存観測の選択状態を反映する。
     */
    bool syncSavedPanel(const M5ObservationSummary &fromRecords[],
            const int fromSelectedIndex, const int fromDigits, const bool fromCreated) {
        if (this.panel == NULL) {
            return false;
        }

        this.panel.beginDrawBatch();
        // 新規・復元した要素がある時だけ、パネルを再作成して手前へ戻す。
        if (fromCreated) {
            DrawWorkload::recordFront(frontObservationStatus);
            this.panel.requestBringToFront();
        }

        if (this.panel.isSavedObservationMode()
                && this.savedPanelCache.data.savedTime == this.panel.getSavedTime()) {
            // 詳細は明示選択時だけ読み込み、ここでは移動先の変化だけを反映する。
            if (this.updatePanelNavigation(fromRecords, fromSelectedIndex < 0)) {
                this.panel.updateSaved(this.savedPanelCache.data);
            }
        }

        // 現在値・DBアラートの更新は各表示元に任せ、前面化と失敗時の再試行は反映する。
        bool changed = this.panel.hasDrawRequest();
        this.panel.endDrawBatch();

        return changed;
    }

private:
    /** 表示先チャート。 */
    long chartId;

    /** 共通パネル。所有権は通常版のコントローラーが持つ。 */
    DrawElliotPanel *panel;

    /** 保存パネルの表示データと再構築条件。範囲外でも選択値を保持する。 */
    M5ObservationPanelCache savedPanelCache;

    /** 選択直後の描画同期で一度だけ前後検索を省略できる場合true。 */
    bool navigationPrepared;

    /** 前後検索に使用した補正フィルター。 */
    int navigationFilter;

    /**
     * 選択・更新通知・表示条件が変わった場合だけ保存パネルのデータを組み立てる。
     */
    bool prepareSavedPanelData(const M5ObservationSummary &fromRecord, const int fromDigits,
            const M5ObservationHistoryStrength &fromStrength) {
        return this.savedPanelCache.prepare(fromRecord, ChartSymbol(this.chartId), ChartPeriod(this.chartId),
            fromDigits, fromStrength);
    }

    /**
     * 保存値を保持したまま、読込範囲で前後移動できるか更新する。
     */
    bool updatePanelNavigation(const M5ObservationSummary &fromRecords[], const bool fromOutside = false) {
        int filter = this.panel.getSavedCorrectionFilter();
        if (this.navigationPrepared) {
            this.navigationPrepared = false;
            if (!fromOutside && this.navigationFilter == filter) {
                return false;
            }
        }

        this.navigationFilter = filter;
        M5ObservationNavigationResult navigation;
        M5ObservationNavigation::preparePanel(fromRecords, this.savedPanelCache.data.savedTime,
            ChartPeriod(this.chartId), filter, navigation);

        return this.savedPanelCache.updateNavigation(navigation.canPrevious, navigation.canNext,
            navigation.hint, fromOutside);
    }

    /**
     * 前後を共通検索し、指定方向の移動先を返す。
     *
     * @param fromDirection 古い観測は-1、新しい観測は1。
     * @return 対象のキャッシュ添字。移動先がなければ-1。
     */
    int findAdjacentRecordIndex(const M5ObservationSummary &fromRecords[],
            const datetime fromTime, const int fromDirection) {
        if (fromTime <= 0 || (fromDirection != -1 && fromDirection != 1)) {
            return -1;
        }

        int previousIndex = -1;
        int nextIndex = -1;
        this.findAdjacentRecordIndexes(fromRecords, fromTime, previousIndex, nextIndex);
        if (fromDirection < 0) {
            return previousIndex;
        }

        return nextIndex;
    }

    /**
     * 時刻昇順の一覧を二分探索し、両側で最初に一致する移動先を求める。移動先がなければ各出力を-1にする。
     * 未記録と同じ表示足を除外する。
     * @param fromPreviousIndex 古い側で最も近い観測の添字を返す。
     * @param fromNextIndex 新しい側で最も近い観測の添字を返す。
     */
    void findAdjacentRecordIndexes(const M5ObservationSummary &fromRecords[],
            const datetime fromTime, int &fromPreviousIndex, int &fromNextIndex) {
        M5ObservationNavigation::findAdjacent(fromRecords, fromTime, ChartPeriod(this.chartId),
            fromPreviousIndex, fromNextIndex,
            this.panel.getSavedCorrectionFilter());
    }
};

#endif // MSTNG_M5_OBSERVATION_PANEL_PRESENTER_MQH
