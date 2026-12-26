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
#include <Mstng\Draw\Cache\DrawChartViewCache.mqh>
#include <Mstng\Draw\Observation\DrawM5ObservationHover.mqh>
#include <Mstng\Draw\Observation\H1ObservationRepresentativeCache.mqh>
#include <Mstng\Draw\Observation\M5ObservationBarSelection.mqh>
#include <Mstng\Draw\Observation\M5ObservationDrawTiming.mqh>
#include <Mstng\Draw\Observation\M5ObservationMarkerLayout.mqh>
#include <Mstng\Draw\Observation\M5ObservationMarkerRenderer.mqh>
#include <Mstng\Draw\Observation\M5ObservationMarkerSymbol.mqh>
#include <Mstng\Draw\Observation\M5ObservationObjectName.mqh>
#include <Mstng\Draw\Observation\M5ObservationPanelPresenter.mqh>
#include <Mstng\Draw\Observation\M5ObservationWaveFormatter.mqh>
#include <Mstng\Draw\Observation\MarkerHitIndex.mqh>
#include <Mstng\Draw\Panel\DrawElliotPanel.mqh>
#include <Mstng\Draw\Panel\Table\ElliotTableFormatter.mqh>

/**
 * 保存済みM5観測の状態欄、波動パネル、任意の目印を描画する。
 * 波動を再分析せず、チャート価格は目印の画面上の配置にだけ使用する。
 */
class DrawZigZagElliotM5Observations {
public:
    /**
     * 描画先とこのインスタンスが所有する接頭辞を保持する。
     */
    DrawZigZagElliotM5Observations(const long fromChartId, const string fromPrefix)
            : markers(fromChartId, fromPrefix), hover(fromChartId, fromPrefix), layout(fromChartId) {
        this.chartId = fromChartId;
        this.prefix = fromPrefix;
        this.selectedTime = 0;
        this.drawnSelection = 0;
        this.drawnStatus = "";
        this.presenter.initialize(fromChartId, this.hourRepresentatives);
        this.hoverTime = 0;
        this.chartWidth = 0;
        this.chartHeight = 0;
        this.mouseX = -1;
        this.mouseY = -1;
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
        this.layout.cancelPartialLayout();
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
     * 目印・状態表示・詳細を消去し、選択を解除する。
     */
    void clear() {
        this.clearMarkerDisplay();
        if (this.prefix != "") {
            ObjectsDeleteAll(this.chartId, this.prefix, 0, -1);
        }

        this.selectedTime = 0;
        this.hoverTime = 0;
        this.markerHits.reset();
        this.mouseX = -1;
        this.mouseY = -1;
        this.markerHits.clear();
        this.layout.clearLayout();
        this.hourRepresentatives.clear();
        this.invalidateSavedPanel();
    }

    /**
     * 保存マーカーと状態表示の削除通知を描画担当へ渡す。
     */
    bool noticeMarkerDeletion(const string fromName) {
        return this.markers.noticeMarkerDeletion(fromName);
    }

    /**
     * 表示範囲の確認時も保存マーカーの存在確認を進め、欠落時だけ再描画を要求する。
     */
    bool checkMarkerObjects() {
        return this.markers.checkMarkerObjects();
    }

    /**
     * 変換途中の目印は表示を切り替えず、次のタイマーで再度処理する。
     */
    bool hasPendingProjection() { return this.layout.hasPendingProjection(); }

    /**
     * 表示条件の再取得待ちを除き、未処理の座標があるか返す。
     */
    bool hasMarkerSlice() { return this.layout.hasMarkerSlice(); }

    /**
     * 選択中の目印を維持し、保存パネルの内容・ナビゲーションと描画待ちだけを反映する。
     */
    bool syncSelectedPanel(const M5ObservationHistoryRecord &fromRecords[], const int fromDigits) {
        int selectedIndex = M5ObservationRecordSearch::findRecordIndex(fromRecords, this.drawnSelection);

        return this.presenter.syncSavedPanel(fromRecords, selectedIndex, fromDigits, false);
    }

    /**
     * ホバー・復旧・座標更新が不要で、選択状態が描画済みの場合だけ目印を維持する。
     */
    bool canKeepMarkers(const bool fromAnalysis = false, const bool fromSelected = false,
            const string fromStatus = "") {
        if (!this.drawingSucceeded) {
            if (fromAnalysis) {
                DrawWorkload::recordCheck(markerRetryFailure);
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

        if (this.hoverTime > 0 || panelChanged) {
            if (fromAnalysis) {
                DrawWorkload::recordCheck(markerRetryPanel);
            }

            return false;
        }

        // 目印がなければ、状態欄の配置に影響する画面寸法だけを照合する。
        bool keepLayout;
        if (showM5ObservationMarkers) {
            keepLayout = this.layout.canKeepLayout();
        } else {
            keepLayout = this.chartWidth > 0 && this.chartHeight > 0
                && this.chartWidth == (int)DrawChartViewCache::getInteger(this.chartId, CHART_WIDTH_IN_PIXELS, 0)
                && this.chartHeight == (int)DrawChartViewCache::getInteger(this.chartId, CHART_HEIGHT_IN_PIXELS, 0);
        }
        if (!keepLayout) {
            if (fromAnalysis) {
                DrawWorkload::recordCheck(markerRetryLayout);
            }

            return false;
        }

        if (this.checkMarkerObjects()) {
            if (fromAnalysis) {
                DrawWorkload::recordCheck(markerRetryMissing);
            }

            return false;
        }

        return true;
    }

    /**
     * 表示範囲のキャッシュだけを描画し、同じ時刻の目印は変更した設定だけを更新する。
     * 選択は同じM5時刻が残る場合に維持し、不要になった目印だけを削除する。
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

        ENUM_TIMEFRAMES period = PERIOD_CURRENT;
        if (!this.prepareMarkerDraw(fromRecords, period, fromTiming)) {
            return false;
        }

        if (showM5ObservationMarkers && !this.layout.prepareMarkerPositions(fromRecords, period, fromTiming,
                this.chartWidth, this.chartHeight, this.hourRepresentatives)) {
            this.clearMarkerDisplay();

            return false;
        }

        if (showM5ObservationMarkers && this.hasPendingProjection()) {
            this.overlayChanged = this.hoverTime > 0;
            if (this.overlayChanged) {
                this.clearHover();
            }

            return true;
        }

        this.markers.begin();
        int selectedIndex = M5ObservationRecordSearch::findRecordIndex(fromRecords, this.selectedTime);
        if (showM5ObservationMarkers) {
            DrawWorkload::recordMarkerPass();
            this.markers.drawPreparedMarkers(fromRecords, period, this.selectedTime,
                this.layout.markerPositions, this.markerHits, fromTiming);
            this.prepareMarkerSearch();
        }

        ulong phaseStarted = GetMicrosecondCount();
        this.markers.drawStatus(fromStatus, this.chartWidth, this.chartHeight);
        phaseStarted = M5ObservationDrawTiming::record(fromTiming, markerLabels, phaseStarted);
        this.drawingSucceeded = this.markers.finish();
        if (showM5ObservationMarkers) {
            DrawWorkload::finishMarkerApply(this.drawingSucceeded);
        }
        if (this.drawingSucceeded) {
            this.drawnSelection = this.selectedTime;
            this.drawnStatus = fromStatus;
        }

        phaseStarted = M5ObservationDrawTiming::record(fromTiming, markerCleanup, phaseStarted);

        this.overlayChanged = this.presenter.syncSavedPanel(fromRecords, selectedIndex, fromDigits,
            this.markers.hasCreatedObjects());
        phaseStarted = M5ObservationDrawTiming::record(fromTiming, markerPanel, phaseStarted);
        if (showM5ObservationMarkers) {
            if (this.onMouseMove(this.mouseX, this.mouseY, fromRecords, true)) {
                this.overlayChanged = true;
            }

            M5ObservationDrawTiming::record(fromTiming, markerHover, phaseStarted);
        }

        return this.drawingSucceeded;
    }

    /**
     * 正常に描画を終えた回のうち、画面に反映する変更があった場合true。
     */
    bool needsRedraw() {
        return this.overlayChanged || (!this.hasPendingProjection() && this.markers.hasChanges());
    }

    /**
     * ローソク足から特定した観測を目印クリックと同じパネルへ渡す。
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

    /**
     * 保存マーカーの選択を共通パネルへ渡し、必要な場合だけ詳細を取得する。
     */
    bool onObjectClick(const string fromObjectName, const M5ObservationHistoryRecord &fromRecords[],
            const string fromStatus, const int fromDigits) {
        if (this.hasPendingProjection() || !this.presenter.hasPanel()) {
            return false;
        }

        datetime recordTime = M5ObservationObjectName::parseMarkerTime(this.prefix, fromObjectName);
        if (recordTime <= 0) {
            return false;
        }

        int recordIndex = M5ObservationRecordSearch::findRecordIndex(fromRecords, recordTime);
        if (recordIndex < 0) {
            return false;
        }

        this.showRecord(fromRecords, recordIndex, fromDigits);

        return true;
    }

    /**
     * キャッシュ済み目印座標だけでホバー対象を探し、保存波動の色付き説明を更新する。
     * 固定詳細を表示している間は、背後の目印によるホバー表示を抑止する。
     *
     * @param fromRefresh 同じ対象でも内容と位置を更新する場合true。
     * @return ホバーパネルを更新または非表示にした場合true。
     */
    bool onMouseMove(const int fromX, const int fromY,
            const M5ObservationHistoryRecord &fromRecords[], const bool fromRefresh = false) {
        this.mouseX = fromX;
        this.mouseY = fromY;
        int markerIndex = -1;
        bool overHover = !fromRefresh && this.hoverTime > 0
            && this.hover.containsPoint(fromX, fromY);
        bool blocked = this.presenter.blocksHover(fromX, fromY);
        if (!overHover && !blocked && fromX >= 0 && fromX < this.chartWidth
                && fromY >= 0 && fromY < this.chartHeight) {
            markerIndex = this.findNearestMarker(fromX, fromY);
        }

        datetime nextTime = 0;
        int recordIndex = -1;
        if (markerIndex >= 0) {
            recordIndex = this.markerHits.getRecordIndex(markerIndex);
            if (recordIndex >= 0 && recordIndex < ArraySize(fromRecords)) {
                nextTime = fromRecords[recordIndex].barTime;
            }
        }
        if (nextTime == this.hoverTime && (!fromRefresh || nextTime <= 0)) {
            return false;
        }

        bool changed = this.hoverTime > 0;
        if (nextTime > 0 && this.drawHover(fromRecords[recordIndex],
                this.markerHits.getX(markerIndex), this.markerHits.getY(markerIndex))) {
            this.hoverTime = nextTime;
            changed = true;
        } else {
            this.clearHover();
        }

        return changed;
    }

    /**
     * 全7時間足と観測時刻を優先し、長い波動ラベルだけを縮めた説明を返す。
     * 波方向の矢印は保存済みWave方向を用い、売買分析方向から推測しない。
     *
     * @return 最大159文字の目印用ツールチップ。
     */
    static string formatTooltip(const M5ObservationHistoryRecord &fromRecord) {
        string stamp = "SRV " + ElliotPanelSavedAdapter::timeText(fromRecord.barTime);
        if (fromRecord.jstTime > 0) {
            stamp = "JST " + ElliotPanelSavedAdapter::timeText(fromRecord.jstTime);
        }

        if (fromRecord.id <= 0) {
            return "M5保存情報: 記録なし\n" + stamp + "\nクリックで詳細";
        }

        string header = "M5保存 " + stamp;
        string tail = "\n取得 SRV " + ElliotPanelSavedAdapter::timeText(fromRecord.captureTime);
        string result = "";
        for (int i = 10; i >= 1; i--) {
            result = header;
            for (int j = 0; j < 7; j++) {
                result += "\n" + ElliotPanelSavedAdapter::frameName(j) + " " + M5ObservationWaveFormatter::waveText(fromRecord.frames[j], i);
            }

            result += tail;
            if (StringLen(result) <= 159) {
                return result;
            }
        }

        return ElliotTableFormatter::shorten(result, 159);
    }

private:
    /** 描画先チャート。 */
    long chartId;

    /** このインスタンスだけが使用するオブジェクト接頭辞。 */
    string prefix;

    /** 保存観測の目印と状態表示の差分描画。 */
    M5ObservationMarkerRenderer markers;

    /** 保存観測のホバー配置・差分描画・非表示。 */
    DrawM5ObservationHover hover;

    /** 詳細表示中のM5バー開始時刻。0は未選択。 */
    datetime selectedTime;

    /** 最後に目印を描画した選択時刻。選択操作直後の未反映状態を区別する。 */
    datetime drawnSelection;

    /** 最後に描画した件数・Runなどの状態表示。 */
    string drawnStatus;

    /** ホバー表示中のM5バー開始時刻。0は未表示。 */
    datetime hoverTime;

    /** 描画済みマーカーの座標・観測添字・検索状態。 */
    MarkerHitIndex markerHits;

    /** 価格取得と画面座標への変換を行う描画候補一覧。 */
    M5ObservationMarkerLayout layout;

    /** 描画と前後移動で共用する表示足別の代表観測一覧。 */
    H1ObservationRepresentativeCache hourRepresentatives;

    /** 保存観測のパネル表示と前後移動。 */
    M5ObservationPanelPresenter presenter;

    /** 最後に描画したメインチャートの幅。 */
    int chartWidth;

    /** 最後に描画したメインチャートの高さ。 */
    int chartHeight;

    /** 再描画時にもホバー位置を維持するための最終マウス横座標。 */
    int mouseX;

    /** 再描画時にもホバー位置を維持するための最終マウス縦座標。 */
    int mouseY;

    /** 今回の描画中にオブジェクト設定が成功している場合true。 */
    bool drawingSucceeded;

    /** 今回のマーカー描画に伴ってパネルまたはホバーの反映が必要な場合true。 */
    bool overlayChanged;

    /**
     * 描画後に一度だけX座標順を確認し、マウス移動時の探索方法を決める。
     */
    void prepareMarkerSearch() {
        this.markerHits.prepareMarkerSearch();
    }

    /**
     * 昇順のX座標から左右8px以内だけを距離判定する。順序が崩れた場合は全件確認する。
     * 同距離なら描画順の先頭を優先し、従来の正方形の判定範囲を維持する。
     *
     * @return 最も近い描画済み目印の添字。該当しなければ-1。
     */
    int findNearestMarker(const int fromX, const int fromY) {
        return this.markerHits.findNearestMarker(fromX, fromY);
    }

    /**
     * 描画領域と作業配列を確認し、表示足と選択状態を確定する。
     * @param fromPeriod 以降の座標変換と表示に使う時間足。
     */
    bool prepareMarkerDraw(const M5ObservationHistoryRecord &fromRecords[],
            ENUM_TIMEFRAMES &fromPeriod, M5ObservationDrawTiming *fromTiming) {
        this.markerHits.reset();
        this.drawingSucceeded = true;
        ulong phaseStarted = this.readMarkerDimensions(fromTiming);
        if (this.chartWidth <= 0 || this.chartHeight <= 0) {
            this.clearMarkerDisplay(true);

            return false;
        }

        if (showM5ObservationMarkers && !this.prepareMarkerData(fromRecords, fromPeriod)) {
            M5ObservationDrawTiming::record(fromTiming, markerPrepare, phaseStarted);
            this.clearMarkerDisplay();

            return false;
        }

        this.selectedTime = this.presenter.getSelectedObservationTime();
        M5ObservationDrawTiming::record(fromTiming, markerPrepare, phaseStarted);

        return true;
    }

    /**
     * 描画領域の幅と高さを別々に計測し、後続の準備区間の開始時刻を返す。
     */
    ulong readMarkerDimensions(M5ObservationDrawTiming *fromTiming) {
        ulong phaseStarted = GetMicrosecondCount();
        int width = (int)DrawChartViewCache::getInteger(this.chartId, CHART_WIDTH_IN_PIXELS, 0);
        phaseStarted = M5ObservationDrawTiming::record(fromTiming, markerLayout, phaseStarted);
        int height = (int)DrawChartViewCache::getInteger(this.chartId, CHART_HEIGHT_IN_PIXELS, 0);
        phaseStarted = M5ObservationDrawTiming::record(fromTiming, markerHeight, phaseStarted);

        this.chartWidth = width;
        this.chartHeight = height;

        return phaseStarted;
    }

    /**
     * 位置と操作判定の作業領域を確保し、上位足表示に限り代表観測を準備する。
     */
    bool prepareMarkerData(const M5ObservationHistoryRecord &fromRecords[], ENUM_TIMEFRAMES &fromPeriod) {
        int recordCount = ArraySize(fromRecords);
        if (!this.markerHits.reserve(recordCount)) {
            return false;
        }

        fromPeriod = this.layout.markerPeriod();

        return fromPeriod <= PERIOD_M5 || this.hourRepresentatives.prepare(fromRecords, PeriodSeconds(fromPeriod));
    }

    /**
     * 選択情報は保持したまま、目印とホバーの表示を消去する。
     */
    void clearMarkerDisplay(const bool fromResetView = false) {
        this.drawnSelection = 0;
        this.drawnStatus = "";
        this.layout.invalidateLayout(fromResetView);
        this.markers.clear();
        this.clearHover();
    }

    /**
     * ホバー専用の描画要素と表示時刻を解除する。
     */
    void clearHover() {
        this.hover.clear();
        this.hoverTime = 0;
    }

    /**
     * ホバーの描画要素を再利用し、内容・位置の差分と不要になった項目だけを更新する。
     */
    bool drawHover(const M5ObservationHistoryRecord &fromRecord, const int fromX, const int fromY) {
        bool shown = this.hover.draw(fromRecord, fromX, fromY, this.chartWidth, this.chartHeight);
        this.drawingSucceeded = this.drawingSucceeded && this.hover.isDrawingSucceeded();

        return shown;
    }

    /**
     * 選択した保存値の表示データを受け取り、前後移動とホバー状態を更新して表示する。
     */
    void showRecord(const M5ObservationHistoryRecord &fromRecords[], const int fromIndex,
            const int fromDigits) {
        this.presenter.prepareSelection(fromRecords, fromIndex, fromDigits);
        this.selectedTime = fromRecords[fromIndex].barTime;
        this.clearHover();
        this.presenter.showSelection();
    }
};

#endif // MSTNG_DRAW_ZIGZAG_ELLIOT_M5_OBSERVATIONS_MQH
