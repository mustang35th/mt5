//+------------------------------------------------------------------+
//|                               DrawZigZagElliotM5Observations.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DRAW_ZIGZAG_ELLIOT_M5_OBSERVATIONS_MQH
#define MSTNG_DRAW_ZIGZAG_ELLIOT_M5_OBSERVATIONS_MQH

#include <Mstng\Database\Query\M5ObservationRecordSearch.mqh>
#include <Mstng\Database\Query\ZigZagElliotM5ObservationHistoryData.mqh>
#include <Mstng\Draw\Cache\DrawCachedLabel.mqh>
#include <Mstng\Draw\Cache\DrawChartObjectRegistry.mqh>
#include <Mstng\Draw\Cache\DrawChartViewCache.mqh>
#include <Mstng\Draw\Cache\DrawObjectAuditSettings.mqh>
#include <Mstng\Draw\Observation\DrawM5ObservationHover.mqh>
#include <Mstng\Draw\Observation\H1ObservationRepresentativeCache.mqh>
#include <Mstng\Draw\Observation\M5ObservationDrawTiming.mqh>
#include <Mstng\Draw\Observation\M5ObservationMarkerLayout.mqh>
#include <Mstng\Draw\Observation\M5ObservationMarkerSymbol.mqh>
#include <Mstng\Draw\Observation\M5ObservationNavigation.mqh>
#include <Mstng\Draw\Observation\M5ObservationPanelCache.mqh>
#include <Mstng\Draw\Observation\M5ObservationWaveFormatter.mqh>
#include <Mstng\Draw\Observation\MarkerHitIndex.mqh>
#include <Mstng\Draw\Panel\Adapter\ElliotPanelSavedAdapter.mqh>
#include <Mstng\Draw\Panel\DrawElliotPanel.mqh>
#include <Mstng\Draw\Panel\Table\ElliotTableFormatter.mqh>

/**
 * 保存済みM5観測を時刻別の目印と7時間足の詳細へ描画する。
 * 波動を再分析せず、チャート価格は目印の画面上の配置にだけ使用する。
 */
class DrawZigZagElliotM5Observations {
public:
    /**
     * 描画先とこのインスタンスが所有する接頭辞を保持する。
     */
    DrawZigZagElliotM5Observations(const long fromChartId, const string fromPrefix)
            : markerObjects(true), hover(fromChartId, fromPrefix), layout(fromChartId) {
        this.chartId = fromChartId;
        this.auditChartId = fromChartId;
        if (this.auditChartId == 0) {
            this.auditChartId = ChartID();
        }

        this.prefix = fromPrefix;
        this.selectedTime = 0;
        this.panel = NULL;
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
        this.panel = fromPanel;
    }

    /**
     * 選択時に使う詳細取得元を接続する。所有権は表示コントローラーに残す。
     */
    void setDetailSource(M5ObservationDetailSource *fromSource) {
        this.savedPanelCache.setDetailSource(fromSource);
    }

    /**
     * 観測配列を更新する前に呼び、H1代表の添字を次の参照時に再構築する。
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
        this.savedPanelCache.invalidate(fromStart, fromEnd);
    }

    /**
     * 前後操作を、描画済み観測のキャッシュへ適用する。
     */
    bool navigatePanel(const M5ObservationHistoryRecord &fromRecords[], const int fromDirection,
            const int fromDigits) {
        if (this.panel == NULL || !this.panel.isSavedObservationMode()) {
            return false;
        }

        int targetIndex = this.findAdjacentRecordIndex(fromRecords, this.panel.getSavedTime(), fromDirection);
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
     * 表示範囲の確認時も保存マーカーの存在確認を進め、欠落時だけ再描画を要求する。
     */
    bool checkMarkerObjects() {
        return this.markerObjects.refreshPrioritizedObjects(this.auditChartId);
    }

    /**
     * 保存内容が同じ定期更新で、選択・ホバー・復旧と座標の再計算がすべて不要な場合だけ表示を保つ。
     */
    bool canKeepMarkers() {
        if (!this.drawingSucceeded || this.selectedTime > 0 || this.hoverTime > 0
                || (this.panel != NULL && (this.panel.isSavedObservationMode() || this.panel.isDrawPending()))) {
            return false;
        }

        return this.layout.canKeepLayout() && !this.checkMarkerObjects();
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

        this.layout.prepareMarkerPositions(fromRecords, period, fromTiming,
            this.chartWidth, this.chartHeight, this.hourRepresentatives);
        int selectedIndex = M5ObservationRecordSearch::findRecordIndex(fromRecords, this.selectedTime);
        this.drawPreparedMarkers(fromRecords, period, fromTiming);

        int statusY = MathMax(20, this.chartHeight - 142);
        ulong phaseStarted = GetMicrosecondCount();
        this.drawLabel("Status", ElliotTableFormatter::shorten(fromStatus, MathMax(8, (this.chartWidth - 24) / 11)),
            12, statusY, 8, clrSilver, ElliotTableFormatter::shorten(fromStatus, 159), 8);
        this.markerObjects.setAuditPriority(true);
        phaseStarted = M5ObservationDrawTiming::record(fromTiming, markerLabels, phaseStarted);
        bool markersFinished = this.markerObjects.finish();
        phaseStarted = M5ObservationDrawTiming::record(fromTiming, markerCleanup, phaseStarted);
        this.drawingSucceeded = markersFinished && this.drawingSucceeded;

        this.overlayChanged = false;
        this.syncSavedPanel(fromRecords, selectedIndex, fromDigits);
        phaseStarted = M5ObservationDrawTiming::record(fromTiming, markerPanel, phaseStarted);
        if (this.onMouseMove(this.mouseX, this.mouseY, fromRecords, true)) {
            this.overlayChanged = true;
        }

        M5ObservationDrawTiming::record(fromTiming, markerHover, phaseStarted);

        return this.drawingSucceeded;
    }

    /**
     * 正常に描画を終えた回のうち、画面に反映する変更があった場合true。
     */
    bool needsRedraw() {
        return this.overlayChanged || this.markerObjects.hasChanges();
    }

    /**
     * 保存マーカーの選択を共通パネルへ渡し、必要な場合だけ詳細を取得する。
     */
    bool onObjectClick(const string fromObjectName, const M5ObservationHistoryRecord &fromRecords[],
            const string fromStatus, const int fromDigits) {
        if (this.panel == NULL || this.prefix == ""
                || StringFind(fromObjectName, this.prefix + "Marker-") != 0) {
            return false;
        }

        datetime recordTime = (datetime)StringToInteger(StringSubstr(fromObjectName,
            StringLen(this.prefix + "Marker-")));
        if (recordTime <= 0 || fromObjectName != this.markerName(recordTime)) {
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
        bool overPanel = false;
        bool savedPanelVisible = false;
        if (this.panel != NULL) {
            overPanel = this.panel.containsPoint(fromX, fromY);
            savedPanelVisible = this.panel.isVisible() && this.panel.isSavedMode();
        }

        if (!overHover && !overPanel && !savedPanelVisible && fromX >= 0 && fromX < this.chartWidth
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

    /** 表示先が現在チャート指定のときも、巡回時刻の分散には実IDを用いる。 */
    long auditChartId;

    /** このインスタンスだけが使用するオブジェクト接頭辞。 */
    string prefix;

    /** 目印と状態表示の名前・送信済み設定。 */
    DrawChartObjectRegistry markerObjects;

    /** 保存観測のホバー配置・差分描画・非表示。 */
    DrawM5ObservationHover hover;

    /** 詳細表示中のM5バー開始時刻。0は未選択。 */
    datetime selectedTime;

    /** 共通パネル。所有権は通常版のコントローラーが持つ。 */
    DrawElliotPanel *panel;

    /** 保存パネルの表示データと再構築条件。範囲外でも選択値を保持する。 */
    M5ObservationPanelCache savedPanelCache;

    /** ホバー表示中のM5バー開始時刻。0は未表示。 */
    datetime hoverTime;

    /** 描画済みマーカーの座標・観測添字・検索状態。 */
    MarkerHitIndex markerHits;

    /** 価格取得と画面座標への変換を行う描画候補一覧。 */
    M5ObservationMarkerLayout layout;

    /** 描画と前後移動で共用するH1代表観測一覧。 */
    H1ObservationRepresentativeCache hourRepresentatives;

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
     * 目印の名前を保存時刻から生成する。
     */
    string markerName(const datetime fromTime) {
        return this.prefix + "Marker-" + IntegerToString((long)fromTime);
    }

    /**
     * 前後を共通検索し、指定方向の移動先を返す。
     *
     * @param fromDirection 古い観測は-1、新しい観測は1。
     * @return 対象のキャッシュ添字。移動先がなければ-1。
     */
    int findAdjacentRecordIndex(const M5ObservationHistoryRecord &fromRecords[],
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
     * 前後の移動先を1回の走査で求める。移動先がなければ各出力を-1にする。
     * M1/M5は描画済み目印、H1は代表一覧を使い、未記録と同じH1足を除外する。
     * @param fromPreviousIndex 古い側で最も近い観測の添字を返す。
     * @param fromNextIndex 新しい側で最も近い観測の添字を返す。
     */
    void findAdjacentRecordIndexes(const M5ObservationHistoryRecord &fromRecords[],
            const datetime fromTime, int &fromPreviousIndex, int &fromNextIndex) {
        M5ObservationNavigation::findAdjacent(fromRecords, fromTime, ChartPeriod(this.chartId),
            this.markerHits, this.hourRepresentatives, fromPreviousIndex, fromNextIndex,
            this.panel.getSavedCorrectionFilter());
    }

    /**
     * 描画領域と作業配列を確認し、表示足と選択状態を確定する。
     * @param fromPeriod 以降の座標変換と表示に使う時間足。
     */
    bool prepareMarkerDraw(const M5ObservationHistoryRecord &fromRecords[],
            ENUM_TIMEFRAMES &fromPeriod, M5ObservationDrawTiming *fromTiming) {
        this.markerHits.reset();
        this.layout.markerPositions.reset();
        this.drawingSucceeded = true;
        ulong phaseStarted = this.readMarkerDimensions(fromTiming);
        if (this.chartWidth <= 0 || this.chartHeight <= 0) {
            this.clearMarkerDisplay(true);

            return false;
        }

        if (!this.prepareMarkerData(fromRecords, fromPeriod)) {
            M5ObservationDrawTiming::record(fromTiming, markerPrepare, phaseStarted);
            this.clearMarkerDisplay();

            return false;
        }

        this.markerObjects.begin(this.chartId);
        this.selectedTime = this.getSelectedObservationTime();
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
     * 位置と操作判定の作業領域を確保し、H1表示に限り代表観測を準備する。
     */
    bool prepareMarkerData(const M5ObservationHistoryRecord &fromRecords[], ENUM_TIMEFRAMES &fromPeriod) {
        int recordCount = ArraySize(fromRecords);
        if (!this.markerHits.reserve(recordCount) || !this.layout.markerPositions.reserve(recordCount)) {
            return false;
        }

        fromPeriod = ChartPeriod(this.chartId);

        return fromPeriod != PERIOD_H1 || this.hourRepresentatives.prepare(fromRecords);
    }

    /**
     * 保存観測を選択しているときだけマーカーの強調対象時刻を返す。
     */
    datetime getSelectedObservationTime() {
        if (this.panel == NULL || !this.panel.isSavedObservationMode()) {
            return 0;
        }

        return this.panel.getSavedTime();
    }

    /**
     * 選択情報は保持したまま、目印とホバーの表示を消去する。
     */
    void clearMarkerDisplay(const bool fromResetView = false) {
        this.layout.invalidateLayout(fromResetView);
        this.markerObjects.clear();
        this.clearHover();
    }

    /**
     * 準備済みの目印を描画し、成功した目印から検索用の索引を作る。
     */
    void drawPreparedMarkers(const M5ObservationHistoryRecord &fromRecords[],
            const ENUM_TIMEFRAMES fromPeriod, M5ObservationDrawTiming *fromTiming) {
        // 座標変換と既存要素の確認を終えてから描画要求をまとめて送る。
        ulong phaseStarted = GetMicrosecondCount();
        int count = this.layout.markerPositions.getCount();
        // 空の範囲では時刻のない状態表示だけを確認する。
        long first = 1;
        long last = 0;
        if (count > 0) {
            first = (long)fromRecords[this.layout.markerPositions.getRecordIndex(0)].barTime;
            last = (long)fromRecords[this.layout.markerPositions.getRecordIndex(count - 1)].barTime;
        }

        this.markerObjects.refreshPrioritizedObjects(this.auditChartId, first, last);
        M5ObservationDrawTiming::record(fromTiming, markerCheck, phaseStarted);

        // 作成順ではなく、画面に並ぶ時刻順で直近12件を優先する。H1は代表記録単位。
        for (int i = 0; i < count; i++) {
            int markerIndex = this.layout.markerPositions.getRecordIndex(i);
            bool visible = this.drawMarker(fromRecords[markerIndex], markerIndex,
                this.layout.markerPositions.getX(i), this.layout.markerPositions.getY(i), fromPeriod, fromTiming);
            bool priority = i >= count - drawAuditRecentCount || this.isSelectedMarker(fromRecords[markerIndex], fromPeriod);
            this.markerObjects.setAuditPriority(priority, (long)fromRecords[markerIndex].barTime);
            if (fromTiming != NULL) {
                fromTiming.countMarker(visible);
            }
        }

        this.prepareMarkerSearch();
    }

    /**
     * 差分描画の完了後にパネルの重なり順と保存観測の選択状態を反映する。
     */
    void syncSavedPanel(const M5ObservationHistoryRecord &fromRecords[],
            const int fromSelectedIndex, const int fromDigits) {
        if (this.panel == NULL) {
            return;
        }

        this.panel.beginDrawBatch();
        // 新規・復元した要素がある時だけ、パネルを再作成して手前へ戻す。
        if (this.markerObjects.hasCreatedObjects()) {
            this.panel.requestBringToFront();
        }

        if (this.panel.isSavedObservationMode()
                && this.savedPanelCache.data.savedTime == this.panel.getSavedTime()) {
            bool rebuilt = fromSelectedIndex >= 0
                && this.prepareSavedPanelData(fromRecords[fromSelectedIndex], fromDigits);
            bool navigationChanged = this.updatePanelNavigation(fromRecords, fromSelectedIndex < 0);
            if (rebuilt || navigationChanged) {
                this.panel.updateSaved(this.savedPanelCache.data);
            }
        }

        // 現在値・DBアラートの更新は各表示元に任せ、前面化と失敗時の再試行は反映する。
        this.overlayChanged = this.panel.isDrawPending();
        this.panel.endDrawBatch();
    }

    /**
     * 強調色と存在確認で同じ選択範囲を使う。
     */
    bool isSelectedMarker(const M5ObservationHistoryRecord &fromRecord, const ENUM_TIMEFRAMES fromPeriod) {
        return fromRecord.barTime == this.selectedTime
            || (fromPeriod == PERIOD_H1 && this.selectedTime > 0
                && this.selectedTime / 3600 == fromRecord.barTime / 3600);
    }

    /**
     * H1は同じ時間内の選択も強調し、通常色には表示足の波動を使う。
     */
    color getMarkerColor(const M5ObservationHistoryRecord &fromRecord, const ENUM_TIMEFRAMES fromPeriod) {
        if (this.isSelectedMarker(fromRecord, fromPeriod)) {
            return clrGold;
        }

        if (fromRecord.id <= 0) {
            return clrDimGray;
        }

        int frameIndex = 6;
        if (fromPeriod == PERIOD_H1) {
            frameIndex = 4;
        }

        return M5ObservationWaveFormatter::waveColor(fromRecord.frames[frameIndex]);
    }

    /**
     * 取得済み座標へ差分設定を送り、成功した目印だけを当たり判定に登録する。
     * 座標変換を挟まないことで、直前の描画要求の完了待ちを繰り返さない。
     */
    bool drawMarker(const M5ObservationHistoryRecord &fromRecord, const int fromIndex,
            const int fromX, const int fromY, const ENUM_TIMEFRAMES fromPeriod,
            M5ObservationDrawTiming *fromTiming = NULL) {
        string text = M5ObservationMarkerSymbol::resolve(fromRecord.id,
            fromRecord.correctionState, fromRecord.isPreviousRun);
        color markerColor = this.getMarkerColor(fromRecord, fromPeriod);

        ulong phaseStarted = GetMicrosecondCount();
        bool labeled = this.drawLabel("Marker-" + IntegerToString((long)fromRecord.barTime), text,
            fromX, fromY, 9, markerColor, "\n", 10, ANCHOR_CENTER);
        M5ObservationDrawTiming::record(fromTiming, markerLabels, phaseStarted);
        if (!labeled) {
            return false;
        }

        return this.markerHits.add(fromIndex, fromX, fromY);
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
     * 選択・更新通知・表示条件が変わった場合だけ保存パネルのデータを組み立てる。
     */
    bool prepareSavedPanelData(const M5ObservationHistoryRecord &fromRecord, const int fromDigits) {
        return this.savedPanelCache.prepare(fromRecord, ChartSymbol(this.chartId), ChartPeriod(this.chartId), fromDigits);
    }

    /**
     * 選択した保存値の表示データを受け取り、前後移動とホバー状態を更新して表示する。
     */
    void showRecord(const M5ObservationHistoryRecord &fromRecords[], const int fromIndex,
            const int fromDigits) {
        this.prepareSavedPanelData(fromRecords[fromIndex], fromDigits);
        this.updatePanelNavigation(fromRecords);
        this.selectedTime = fromRecords[fromIndex].barTime;
        this.clearHover();
        this.panel.showSaved(this.savedPanelCache.data);
    }

    /**
     * 保存値を保持したまま、表示範囲で前後移動できるか更新する。
     */
    bool updatePanelNavigation(const M5ObservationHistoryRecord &fromRecords[], const bool fromOutside = false) {
        M5ObservationNavigationResult navigation;
        M5ObservationNavigation::preparePanel(fromRecords, this.savedPanelCache.data.savedTime,
            ChartPeriod(this.chartId), this.markerHits, this.hourRepresentatives,
            this.panel.getSavedCorrectionFilter(), navigation);

        return this.savedPanelCache.updateNavigation(navigation.canPrevious, navigation.canNext,
            navigation.hint, fromOutside);
    }

    /**
     * 状態表示とマーカーは変更した設定だけを送信し、失敗時は次回再試行する。
     */
    bool drawLabel(const string fromKey, const string fromText, const int fromX, const int fromY,
            const int fromSize, const color fromColor, const string fromTooltip, const long fromZOrder,
            const ENUM_ANCHOR_POINT fromAnchor = ANCHOR_LEFT_UPPER) {
        string name = this.prefix + fromKey;
        bool success = DrawCachedLabel::draw(this.markerObjects, name, fromText, fromX, fromY,
            fromSize, fromColor, fromTooltip, fromZOrder, fromAnchor);
        this.drawingSucceeded = this.drawingSucceeded && success;

        return success;
    }
};

#endif // MSTNG_DRAW_ZIGZAG_ELLIOT_M5_OBSERVATIONS_MQH
