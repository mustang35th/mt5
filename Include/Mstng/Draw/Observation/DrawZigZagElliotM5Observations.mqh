//+------------------------------------------------------------------+
//|                               DrawZigZagElliotM5Observations.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DRAW_ZIGZAG_ELLIOT_M5_OBSERVATIONS_MQH
#define MSTNG_DRAW_ZIGZAG_ELLIOT_M5_OBSERVATIONS_MQH

#include <Mstng\Common\DrawWorkload.mqh>
#include <Mstng\Database\Query\M5ObservationRecordSearch.mqh>
#include <Mstng\Database\Query\ZigZagElliotM5ObservationHistoryData.mqh>
#include <Mstng\Draw\Observation\H1ObservationRepresentativeCache.mqh>
#include <Mstng\Draw\Observation\M5ObservationBarSelection.mqh>
#include <Mstng\Draw\Observation\M5ObservationDrawTiming.mqh>
#include <Mstng\Draw\Observation\M5ObservationPanelPresenter.mqh>
#include <Mstng\Draw\Observation\M5ObservationStatusRenderer.mqh>
#include <Mstng\Draw\Panel\DrawElliotPanel.mqh>

/**
 * 保存観測の状態欄を更新し、選択した観測を波動パネルへ渡す。
 */
class DrawZigZagElliotM5Observations {
public:
    /**
     * 描画先とこのインスタンスが所有する接頭辞を保持する。
     */
    DrawZigZagElliotM5Observations(const long fromChartId, const string fromPrefix)
            : statusRenderer(fromChartId, fromPrefix) {
        this.chartId = fromChartId;
        this.prefix = fromPrefix;
        this.selectedTime = 0;
        this.drawnSelection = 0;
        this.drawnStatus = "";
        this.presenter.initialize(fromChartId, this.hourRepresentatives);
        this.drawingSucceeded = true;
    }

    /**
     * この表示だけが所有するオブジェクトを解放する。
     */
    ~DrawZigZagElliotM5Observations() {
        this.clear();
    }

    /**
     * 現在値と保存値を共有するパネルを接続する。所有権は受け取らない。
     */
    void setPanel(DrawElliotPanel *fromPanel) {
        this.presenter.setPanel(fromPanel);
    }

    /**
     * 選択時に使う詳細取得元を接続する。所有権は表示コントローラーに残す。
     */
    void setDetailSource(M5ObservationDetailSource *fromSource) {
        this.presenter.setDetailSource(fromSource);
    }

    /**
     * 観測配列を更新する前に呼び、表示足別の代表の添字を次の参照時に再構築する。
     * 通貨強弱だけの更新・描画・選択変更では無効化しない。
     */
    void invalidateHourRepresentatives() {
        this.hourRepresentatives.invalidate();
    }

    /**
     * 更新区間に選択時刻が含まれる場合、保存パネルの組み立て結果を無効にする。
     * 範囲省略時は常に無効化し、次の参照まで表示中の保存値は保持する。
     */
    void invalidateSavedPanel(const datetime fromStart = 0, const datetime fromEnd = 0) {
        this.presenter.invalidateSavedPanel(fromStart, fromEnd);
    }

    /**
     * 前後操作を、描画済み観測のキャッシュへ適用する。
     */
    bool navigatePanel(const M5ObservationHistoryRecord &fromRecords[], const int fromDirection,
            const int fromDigits) {
        int targetIndex = this.presenter.navigationTarget(fromRecords, fromDirection);
        if (targetIndex < 0) {
            return false;
        }

        this.showRecord(fromRecords, targetIndex, fromDigits);

        return true;
    }

    /**
     * 状態表示・詳細を消去し、選択を解除する。
     */
    void clear() {
        this.statusRenderer.clear();
        if (this.prefix != "") {
            ObjectsDeleteAll(this.chartId, this.prefix, 0, -1);
        }

        this.selectedTime = 0;
        this.drawnSelection = 0;
        this.drawnStatus = "";
        this.hourRepresentatives.clear();
        this.invalidateSavedPanel();
    }

    /**
     * 状態表示の削除通知を描画担当へ渡す。
     */
    bool noticeObservationDeletion(const string fromName) {
        return this.statusRenderer.noticeDeletion(fromName);
    }

    /**
     * 表示範囲の確認時も状態欄の存在確認を進め、欠落時だけ再描画を要求する。
     */
    bool isStatusMissing() {
        return this.statusRenderer.isMissing();
    }

    /**
     * 状態欄を維持し、保存パネルの内容・ナビゲーションと描画待ちだけを反映する。
     */
    bool syncSelectedPanel(const M5ObservationHistoryRecord &fromRecords[], const int fromDigits) {
        int selectedIndex = M5ObservationRecordSearch::findRecordIndex(fromRecords, this.drawnSelection);

        return this.presenter.syncSavedPanel(fromRecords, selectedIndex, fromDigits, false);
    }

    /**
     * 画面寸法と選択状態が同じで状態欄を維持できるか調べる。
     */
    bool canKeepStatus(const bool fromAnalysis = false, const bool fromSelected = false,
            const string fromStatus = "") {
        if (!this.drawingSucceeded) {
            if (fromAnalysis) {
                DrawWorkload::recordCheck(statusRetryFailure);
            }

            return false;
        }

        bool panelChanged;
        if (fromSelected) {
            panelChanged = this.drawnSelection <= 0 || this.selectedTime != this.drawnSelection
                || this.presenter.getSelectedObservationTime() != this.drawnSelection || this.drawnStatus != fromStatus;
        } else {
            panelChanged = this.selectedTime > 0 || this.presenter.requiresUpdate();
        }

        if (panelChanged) {
            if (fromAnalysis) {
                DrawWorkload::recordCheck(statusRetryPanel);
            }

            return false;
        }

        if (!this.statusRenderer.matchesSize()) {
            if (fromAnalysis) {
                DrawWorkload::recordCheck(statusRetryLayout);
            }

            return false;
        }

        if (this.isStatusMissing()) {
            if (fromAnalysis) {
                DrawWorkload::recordCheck(statusRetryMissing);
            }

            return false;
        }

        return true;
    }

    /**
     * 状態欄を差分更新し、選択時刻に対応するパネルを同期する。
     *
     * @param fromRecords 表示する時刻順の観測。idが0の行は未収録。
     * @param fromStatus DB読取状態と対象Runの説明。
     * @param fromDigits チャート銘柄の価格桁数。
     * @param fromTiming 任意の描画計測。同じ保存観測更新のdrawMs内訳へ集計する。
     * @return 表示範囲内のオブジェクト作成に成功した場合true。
     */
    bool draw(const M5ObservationHistoryRecord &fromRecords[], const string fromStatus,
            const int fromDigits, M5ObservationDrawTiming *fromTiming = NULL) {
        if (this.prefix == "") {
            return false;
        }

        if (!this.statusRenderer.prepare(fromTiming)) {
            this.drawnSelection = 0;
            this.drawnStatus = "";
            this.drawingSucceeded = false;

            return false;
        }

        ulong phaseStarted = GetMicrosecondCount();
        this.selectedTime = this.presenter.getSelectedObservationTime();
        int selectedIndex = M5ObservationRecordSearch::findRecordIndex(fromRecords, this.selectedTime);
        M5ObservationDrawTiming::record(fromTiming, observationDrawPrepare, phaseStarted);

        this.drawingSucceeded = this.statusRenderer.draw(fromStatus, fromTiming);
        if (this.drawingSucceeded) {
            this.drawnSelection = this.selectedTime;
            this.drawnStatus = fromStatus;
        }

        phaseStarted = GetMicrosecondCount();
        this.overlayChanged = this.presenter.syncSavedPanel(fromRecords, selectedIndex, fromDigits,
            this.statusRenderer.hasCreatedObjects());
        M5ObservationDrawTiming::record(fromTiming, observationDrawPanel, phaseStarted);

        return this.drawingSucceeded;
    }

    /**
     * 正常に描画を終えた回のうち、画面に反映する変更があった場合true。
     */
    bool needsRedraw() {
        return this.overlayChanged || this.statusRenderer.hasChanges();
    }

    /**
     * ローソク足から特定した観測を共通パネルへ渡す。
     */
    bool selectBar(const M5ObservationHistoryRecord &fromRecords[], const ENUM_TIMEFRAMES fromPeriod,
            const datetime fromBar, const int fromDigits) {
        if (!this.presenter.hasPanel()) {
            return false;
        }

        int index = M5ObservationBarSelection::findBar(fromRecords, fromPeriod, fromBar, this.hourRepresentatives);
        if (index < 0) {
            return false;
        }

        this.showRecord(fromRecords, index, fromDigits);

        return true;
    }

private:
    /** 描画先チャート。 */
    long chartId;

    /** このインスタンスだけが使用するオブジェクト接頭辞。 */
    string prefix;

    /** 保存観測の状態表示の差分描画。 */
    M5ObservationStatusRenderer statusRenderer;

    /** 詳細表示中のM5バー開始時刻。0は未選択。 */
    datetime selectedTime;

    /** 最後に反映した選択時刻。選択操作直後の未反映状態を区別する。 */
    datetime drawnSelection;

    /** 最後に描画した件数・Runなどの状態表示。 */
    string drawnStatus;

    /** 描画と前後移動で共用する表示足別の代表観測一覧。 */
    H1ObservationRepresentativeCache hourRepresentatives;

    /** 保存観測のパネル表示と前後移動。 */
    M5ObservationPanelPresenter presenter;

    /** 今回の描画中にオブジェクト設定が成功している場合true。 */
    bool drawingSucceeded;

    /** 今回の状態欄の描画に伴ってパネルの反映が必要な場合true。 */
    bool overlayChanged;

    /**
     * 選択した保存値の表示データを受け取り、前後移動を更新して表示する。
     */
    void showRecord(const M5ObservationHistoryRecord &fromRecords[], const int fromIndex,
            const int fromDigits) {
        this.presenter.prepareSelection(fromRecords, fromIndex, fromDigits);
        this.selectedTime = fromRecords[fromIndex].barTime;
        this.presenter.showSelection();
    }
};

#endif // MSTNG_DRAW_ZIGZAG_ELLIOT_M5_OBSERVATIONS_MQH
