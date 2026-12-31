//+------------------------------------------------------------------+
//|                                         ElliotPanelDrawState.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ELLIOT_PANEL_DRAW_STATE_MQH
#define MSTNG_ELLIOT_PANEL_DRAW_STATE_MQH

#include <Mstng\Common\DrawWorkload.mqh>
#include <Mstng\Draw\Cache\DrawChartViewCache.mqh>
#include <Mstng\Draw\Cache\DrawObjectAuditSchedule.mqh>
#include <Mstng\Draw\Panel\ElliotPanelBackgroundCheck.mqh>

/** パネルの背景確認を省略できる最短間隔（ミリ秒）。 */
const ulong elliotPanelAuditMs = 500;

/** 削除通知が有効で画面が安定した現在パネルの確認間隔（ミリ秒）。 */
const ulong elliotPanelStableAuditMs = 45000;

/**
 * 一括描画の予約、背景確認用の寸法と世代切替前のサイズを保持する。
 */
class ElliotPanelDrawState {
public:
    /**
     * パネル作成時に描画状態を初期化する。
     */
    void initialize() {
        this.backgroundCheck.initialize();
        this.switchRows = false;
        this.drawBatchDepth = 0;
        this.drawPending = false;
        this.previousPanelWidth = 0;
        this.previousPanelHeight = 0;
        this.reusable = false;
        this.quietRevision = -1;
        this.lastDraw = 0;
        this.auditWidth = 0;
        this.auditHeight = 0;
    }

    /**
     * 入力変更時は全体の描画省略を解除する。配置変更・復旧時は行の再利用も解除する。
     */
    void invalidateDraw(const bool fromResetRows = false) {
        this.reusable = false;
        this.switchRows = false;
        if (fromResetRows) {
            this.quietRevision = -1;
        }
    }

    /**
     * 比較値の更新では描画だけを無効にし、選択の切替時は配置も再確認する。
     */
    void invalidateComparison(const bool fromSelectionChanged) {
        if (fromSelectionChanged) {
            this.invalidateLayout();
        } else {
            this.invalidateDraw();
        }
    }

    /**
     * 補正切替だけの再描画では、直前の安定した表の同一行を再利用できる。
     */
    void beginClick(const bool fromComparison) {
        bool retain = fromComparison && this.reusable && this.isQuiet() && DrawObjectAuditSchedule::hasDeleteEvents();
        this.invalidateLayout();
        this.switchRows = retain;
    }

    /**
     * 入力・寸法変更が割り込んだ場合は全行を照合し直す。
     */
    bool canRetainRows(const int fromWidth, const int fromHeight) const {
        return this.switchRows && this.sameChartSize(fromWidth, fromHeight);
    }

    /**
     * 表示切替では次回の背景確認も一括で行う。
     */
    void invalidateLayout() {
        this.invalidateDraw(true);
        this.backgroundCheck.invalidate();
    }

    /**
     * 描画領域が実際に変化した場合だけ再計算する。
     */
    void updateOffset(int &fromOffset, const int fromNext) {
        if (fromOffset != fromNext) {
            this.invalidateDraw(true);
            fromOffset = fromNext;
        }
    }

    /**
     * 再試行を予約し、直前の成功状態を再利用しない。
     */
    void requestRetry() {
        this.invalidateDraw(true);
        this.setPending(true);
    }

    /**
     * 背景確認の分散設定を変更する。
     */
    void setDistributed(const bool fromEnabled) {
        this.invalidateDraw(true);
        this.backgroundCheck.setDistributed(fromEnabled);
    }

    /**
     * 背景の欠落や最前面への移動で世代交代が必要かを確認する。
     */
    bool needsReplacement(const long fromChartId, const string fromPrefix, const ElliotPanelData &fromData,
            const int fromRowCount, const bool fromShowTable, const bool fromFront, const bool fromStable,
            const bool fromExpanded, ElliotPanelStatistics &fromStatistics) {
        return this.backgroundCheck.needsReplacement(fromChartId, fromPrefix, fromData, fromRowCount,
            fromShowTable, fromFront, fromStable, fromExpanded, fromStatistics, this.isQuiet());
    }

    /**
     * 背景の最短確認間隔に達するまでは同じ表示を再利用する。
     */
    bool canSkip(const int fromWidth, const int fromHeight, const bool fromLiveRefresh) const {
        if (!this.reusable) {
            DrawWorkload::recordCheck(panelDirty);

            return false;
        }

        if (!this.sameChartSize(fromWidth, fromHeight)) {
            DrawWorkload::recordCheck(panelResized);

            return false;
        }

        ulong now = GetTickCount64();

        ulong interval = elliotPanelAuditMs;
        if (fromLiveRefresh && this.isQuiet() && DrawObjectAuditSchedule::hasDeleteEvents()) {
            interval = elliotPanelStableAuditMs;
        }

        if (now >= this.lastDraw && now - this.lastDraw < interval) {
            return true;
        }

        DrawWorkload::recordCheck(panelAuditDue);

        return false;
    }

    /**
     * 同じ画面で作成・復旧のない描画が成功した後だけ、文字とボタンの確認間隔を延ばせる。
     */
    bool isQuiet() const {
        return this.quietRevision == DrawChartViewCache::getViewRevision() && this.canReuseLiveRows();
    }

    /**
     * 価格範囲や表示足が変わっても、配置・内容・存在を照合できる固定座標の行は再利用する。
     */
    bool canReuseLiveRows() const {
        return this.quietRevision >= 0 && GetTickCount64() >= this.lastDraw;
    }

    /**
     * 初回レイアウト直後は全背景を確認してから省略を許可する。
     */
    void markDrawn(const bool fromCreated) {
        this.reusable = this.previousPanelWidth > 0 && this.previousPanelHeight > 0;
        this.lastDraw = GetTickCount64();

        this.quietRevision = -1;
        if (this.reusable && !fromCreated) {
            this.quietRevision = DrawChartViewCache::getViewRevision();
        }
    }

    /**
     * 入れ子の描画区間を開始する。
     */
    void beginBatch() {
        this.drawBatchDepth++;
    }

    /**
     * 最外の区間を抜け、保留した描画がある場合だけtrueを返す。
     */
    bool endBatch() {
        if (this.drawBatchDepth <= 0) {
            return false;
        }

        this.drawBatchDepth--;

        return this.drawBatchDepth == 0 && this.drawPending;
    }

    /**
     * 区間内なら次の描画を保留し、区間外なら保留を消費する。
     */
    bool deferDraw() {
        this.drawPending = this.drawBatchDepth > 0;

        return this.drawPending;
    }

    /**
     * 描画要求を記録する。表示を消す場合は解除する。
     */
    void setPending(const bool fromPending) {
        this.drawPending = fromPending;
    }

    /**
     * 保留中の描画または再試行があるか返す。
     */
    bool isPending() const { return this.drawPending; }

    /**
     * 旧表示の寸法を保存し、チャート寸法の変化を返す。
     */
    bool beginLayout(const int fromWidth, const int fromHeight, const int fromChartWidth, const int fromChartHeight) {
        this.previousPanelWidth = fromWidth;
        this.previousPanelHeight = fromHeight;
        bool changed = !this.sameChartSize(fromChartWidth, fromChartHeight);
        this.auditWidth = fromChartWidth;
        this.auditHeight = fromChartHeight;

        if (changed) {
            this.quietRevision = -1;
            this.backgroundCheck.invalidate();
        }

        return changed;
    }

    /**
     * 直前の表示と同じ寸法か確認する。
     */
    bool sameSize(const int fromWidth, const int fromHeight) const {
        return fromWidth == this.previousPanelWidth && fromHeight == this.previousPanelHeight;
    }

    /**
     * 世代切替に失敗した場合に旧表示の寸法を復元する。
     */
    void restoreSize(int &fromWidth, int &fromHeight) {
        fromWidth = this.previousPanelWidth;
        fromHeight = this.previousPanelHeight;
    }

private:
    /**
     * パネル本体の寸法と区別し、前回のチャート描画領域と比較する。
     */
    bool sameChartSize(const int fromWidth, const int fromHeight) const {
        return this.auditWidth == fromWidth && this.auditHeight == fromHeight;
    }

    /** 背景の存在確認と時間足行の巡回状態。 */
    ElliotPanelBackgroundCheck backgroundCheck;

    /** 表示データと操作状態が直前の描画から変化していない場合true。 */
    bool reusable;

    /** 単独の補正切替操作による描画予約。 */
    bool switchRows;

    /** 確認間隔を延ばせる画面の更新番号。配置変更・復旧時は-1。 */
    long quietRevision;

    /** 前回描画成功時の時刻（ミリ秒）。 */
    ulong lastDraw;

    /** 描画を保留する更新区間の深さ。 */
    int drawBatchDepth;

    /** 更新区間の終了時に描画する場合true。 */
    bool drawPending;

    /** 新世代の作成に失敗した場合に戻す表示幅。 */
    int previousPanelWidth;

    /** 新世代の作成に失敗した場合に戻す表示高さ。 */
    int previousPanelHeight;

    /** 前回の背景確認時のチャート幅。 */
    int auditWidth;

    /** 前回の背景確認時のチャート高さ。 */
    int auditHeight;
};

#endif // MSTNG_ELLIOT_PANEL_DRAW_STATE_MQH
