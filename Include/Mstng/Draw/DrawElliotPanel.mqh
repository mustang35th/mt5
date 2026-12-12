#ifndef MSTNG_DRAW_ELLIOT_PANEL_MQH
#define MSTNG_DRAW_ELLIOT_PANEL_MQH

#include <Mstng\Analysis\ElliotWaveStatistics.mqh>
#include <Mstng\Draw\DrawElliotTable.mqh>
#include <Mstng\Draw\ElliotPanelData.mqh>
#include <Mstng\Draw\ElliotPanelH4RangeReference.mqh>
#include <Mstng\Draw\ElliotPanelLayout.mqh>
#include <Mstng\Util\TimeUtil.mqh>

/**
 * パネル内で完結する操作と、保存履歴側へ渡す移動操作を区別する。
 */
enum ENUM_ELLIOT_PANEL_ACTION {
    ELLIOT_PANEL_ACTION_NONE,
    ELLIOT_PANEL_ACTION_HANDLED,
    ELLIOT_PANEL_ACTION_PREVIOUS,
    ELLIOT_PANEL_ACTION_NEXT,
    ELLIOT_PANEL_ACTION_CLOSED,
    ELLIOT_PANEL_ACTION_ALTERNATE
};

/**
 * 現在値と保存波動を一枚で切り替える「波動パネル」。
 * 波動詳細パネル・通貨強弱パネル・履歴操作パネルを同じ枠内に配置する。
 * データ取得・分析は行わず、表示内容と選択・開閉状態を独立して保持する。
 */
class DrawElliotPanel {
public:
    /**
     * 現在モード・一覧表示で初期化する。
     */
    DrawElliotPanel(const long fromChartId, const string fromPrefix) {
        this.chartId = fromChartId;
        this.prefix = fromPrefix;
        this.objectPrefix = fromPrefix;
        this.objects = new DrawChartObjectRegistry(true);
        this.previousObjects = NULL;
        this.previousObjectPrefix = "";
        this.drawBatchDepth = 0;
        this.drawPending = false;
        this.frontPending = false;
        this.previousPanelWidth = 0;
        this.previousPanelHeight = 0;
        this.visible = true;
        this.expanded = false;
        this.statisticsExpanded = true;
        this.statisticsParent = -1;
        this.statisticsTimeFrame = PERIOD_H1;
        this.savedMode = false;
        this.liveComparisonEnabled = false;
        this.savedComparisonEnabled = false;
        this.savedCorrected = false;
        this.savedFilterIndex = 0;
        this.savedFilterOpen = false;
        this.liveAnalysisMode = 0;
        this.savedAutoReturnSeconds = 0;
        this.selectedTimeFrame = PERIOD_M5;
        this.panelLeft = 0;
        this.panelTop = 0;
        this.topOffset = 12;
        this.bottomReservedHeight = 0;
        this.detailFallbackLeft = 0;
        this.panelWidth = 0;
        this.panelHeight = 0;
        this.drawingSucceeded = true;
    }

    /**
     * 自分が所有するパネルだけを解放する。
     */
    ~DrawElliotPanel() {
        this.clear();
        if (this.objects != NULL) {
            delete this.objects;
        }
    }

    /**
     * 最新表示値を更新する。保存表示中は保存内容と選択状態を変えない。
     */
    bool updateLive(const ElliotPanelData &fromData) {
        this.liveData = fromData;
        if (this.savedMode || !this.visible) {
            return true;
        }

        return this.draw();
    }

    /**
     * 最新の判定比較を値コピーする。updateLiveと同じ更新区間で呼び、描画は最後にまとめる。
     */
    void updateLiveComparison(const ElliotPanelComparisonData &fromData) {
        this.liveComparisonEnabled = true;
        this.liveComparison = fromData;
        if (!fromData.available) {
            this.liveAnalysisMode = 0;
        }
    }

    /**
     * 表示中の保存観測と一致する比較だけを使用する。
     */
    bool hasSavedComparison() {
        return this.savedMode && this.savedComparisonEnabled && this.savedData.allowLive
            && this.savedData.savedAlertId == 0 && this.savedData.savedTime == this.savedComparison.barTime
            && this.savedData.symbolName == this.savedComparison.symbolName;
    }

    /**
     * 選択した保存観測の比較値を保持する。同時刻でもRunや保存内容が変われば元波動に戻す。
     */
    void updateSavedComparison(const ElliotPanelComparisonData &fromData, const bool fromSelectionChanged = false) {
        if (fromSelectionChanged || !this.savedComparisonEnabled || this.savedComparison.barTime != fromData.barTime
                || this.savedComparison.symbolName != fromData.symbolName || !fromData.available) {
            this.savedCorrected = false;
        }

        this.savedComparison = fromData;
        this.savedComparisonEnabled = true;
    }

    /**
     * 保存キャッシュだけを更新し、開閉・展開・表示モードを維持する。
     */
    bool updateSaved(const ElliotPanelData &fromData) {
        this.savedData = fromData;
        if (!this.savedMode || !this.visible) {
            return true;
        }

        return this.draw();
    }

    /**
     * 保存値へ切り替える。初回だけ詳細を展開し、前後移動では展開状態を保つ。
     */
    bool showSaved(const ElliotPanelData &fromData) {
        if (!this.savedMode) {
            this.expanded = true;
        }
        if (!fromData.allowLive || fromData.savedAlertId > 0) {
            this.savedFilterIndex = 0;
        }

        this.savedFilterOpen = false;
        this.savedComparisonEnabled = false;
        this.savedCorrected = false;
        this.savedData = fromData;
        this.savedMode = true;
        this.visible = true;

        return this.draw();
    }

    /**
     * 最新のキャッシュへ戻り、選択時間足と展開状態を維持する。
     */
    bool showLive() {
        this.savedMode = false;
        this.savedFilterIndex = 0;
        this.savedFilterOpen = false;
        this.liveAnalysisMode = 0;
        this.visible = true;

        return this.draw();
    }

    /**
     * パネルの表示・非表示を切り替える。
     */
    void setVisible(const bool fromVisible) {
        this.visible = fromVisible;
        this.draw();
    }

    /**
     * 詳細欄の展開状態を設定する。
     */
    void setExpanded(const bool fromExpanded) {
        this.expanded = fromExpanded;
        this.draw();
    }

    /**
     * パネルの表示状態を返す。
     */
    bool isVisible() { return this.visible; }

    /**
     * 詳細欄の展開状態を返す。
     */
    bool isExpanded() { return this.expanded; }

    /**
     * 保存表示中の場合trueを返す。
     */
    bool isSavedMode() { return this.savedMode; }

    /**
     * 保存観測の前後移動条件を返す。0は全件、-1は補正成功、正数は補正対象足。
     */
    int getSavedCorrectionFilter() {
        int filters[] = {0, -1, PERIOD_D1, PERIOD_H4, PERIOD_H1, PERIOD_M15};

        return filters[this.savedFilterIndex];
    }

    /**
     * 現在用の分析行があり、保存表示から現在へ戻せる場合true。
     */
    bool canReturnToLive() {
        return this.liveData.rowCount > 0 && (!this.savedMode || this.savedData.allowLive);
    }

    /**
     * 保存表示の説明へ無操作秒数を付ける。時間管理は通常版の呼出側が行う。
     */
    void setSavedAutoReturnSeconds(const int fromSeconds) {
        this.savedAutoReturnSeconds = MathMax(0, fromSeconds);
    }

    /**
     * 呼び出し元の操作欄と重ならない上端を指定する。描画は次回更新時に行う。
     */
    void setTopOffset(const int fromTop) { this.topOffset = MathMax(12, fromTop); }

    /**
     * 下部の別パネルと重ならないよう、利用する高さを制限する。0は制限なし。
     */
    void setBottomReservedHeight(const int fromHeight) { this.bottomReservedHeight = MathMax(0, fromHeight); }

    /**
     * 詳細が縦に収まらない場合の右側配置の左端。0は代替配置を使用しない。
     * 右側で詳細全体が収まる場合だけ下部の予約領域を避けて全高を使う。
     */
    void setDetailFallbackLeft(const int fromLeft) { this.detailFallbackLeft = MathMax(0, fromLeft); }

    /**
     * 選択された保存時刻を返す。現在表示中は0。
     */
    datetime getSavedTime() {
        if (!this.savedMode) {
            return 0;
        }

        return this.savedData.savedTime;
    }

    /**
     * 保存アラートの選択IDを返す。現在値・観測データの表示中は0。
     */
    long getSavedAlertId() {
        if (!this.savedMode) {
            return 0;
        }

        return this.savedData.savedAlertId;
    }

    /**
     * 選択時間足を返す。
     */
    int getSelectedTimeFrame() { return this.selectedTimeFrame; }

    /**
     * 現在表示中の世代に使うオブジェクト接頭辞を返す。
     */
    string getObjectPrefix() { return this.objectPrefix; }

    /**
     * 全描画世代に共通する、自分の所有接頭辞を返す。
     */
    string getOwnerPrefix() { return this.prefix; }

    /**
     * 複数の更新要求を一回の描画へまとめる。
     */
    void beginDrawBatch() {
        this.drawBatchDepth++;
    }

    /**
     * 最外の更新区間を抜けた時だけ保留した描画を反映する。
     */
    bool endDrawBatch() {
        if (this.drawBatchDepth <= 0) {
            return true;
        }

        this.drawBatchDepth--;
        if (this.drawBatchDepth == 0 && this.drawPending) {
            return this.draw();
        }

        return true;
    }

    /**
     * 後から作成されたチャート要素より手前へ、完成した次世代を配置する。
     */
    bool requestBringToFront() {
        this.frontPending = true;

        return this.draw();
    }

    /**
     * パネルの背後にある目印のホバーを抑止する。
     */
    bool containsPoint(const int fromX, const int fromY) {
        return this.visible && this.panelWidth > 0 && this.panelHeight > 0
            && fromX >= this.panelLeft && fromX < this.panelLeft + this.panelWidth
            && fromY >= this.panelTop && fromY < this.panelTop + this.panelHeight;
    }

    /**
     * 描画オブジェクトだけを消す。キャッシュと操作状態は維持する。
     */
    void clear() {
        if (this.objects != NULL) {
            this.objects.clear();
        }
        if (this.previousObjects != NULL) {
            this.previousObjects.clear();
            delete this.previousObjects;
            this.previousObjects = NULL;
        }

        // 個別削除の失敗や管理外になった旧世代も、自分の接頭辞に限って回収する。
        if (StringLen(this.prefix) > 0) {
            ObjectsDeleteAll(this.chartId, this.prefix, 0, -1);
        }

        this.objectPrefix = this.prefix;
        this.previousObjectPrefix = "";
        this.drawPending = false;
        this.frontPending = false;
        this.panelWidth = 0;
        this.panelHeight = 0;
    }

    /**
     * 枠・操作・一覧・項目別詳細・通貨強弱を同じレイアウトで描画する。
     */
    bool draw() {
        if (this.drawBatchDepth > 0) {
            this.drawPending = true;

            return true;
        }

        this.drawPending = false;
        if (!this.visible || StringLen(this.prefix) == 0) {
            this.clear();

            return true;
        }

        ElliotPanelData data = this.getDisplayData();

        this.previousPanelWidth = this.panelWidth;
        this.previousPanelHeight = this.panelHeight;
        int chartWidth = (int)ChartGetInteger(this.chartId, CHART_WIDTH_IN_PIXELS, 0);
        int chartHeight = (int)ChartGetInteger(this.chartId, CHART_HEIGHT_IN_PIXELS, 0);
        ElliotPanelLayout layout;
        bool sizeAvailable = layout.setChartSize(chartWidth,
            chartHeight - this.bottomReservedHeight, this.topOffset);
        this.panelLeft = layout.panelLeft;
        this.panelTop = layout.panelTop;
        this.panelWidth = layout.panelWidth;
        if (!sizeAvailable) {
            this.clear();

            return false;
        }

        int selectedIndex = this.resolveSelectedIndex(data);
        int extraCount = 0;
        if (selectedIndex >= 0) {
            extraCount = data.frames[selectedIndex].extraCount;
        }

        bool showParentComparison = data.showParentWave && selectedIndex >= 0
            && StringLen(data.frames[selectedIndex].row.subWave) > 0;
        layout.calculate(data.rowCount, selectedIndex >= 0, extraCount, this.expanded, true, showParentComparison,
            true, this.statisticsExpanded);
        if (this.expanded && !layout.showDetails && selectedIndex >= 0 && this.detailFallbackLeft > 0) {
            ElliotPanelLayout sideLayout;
            if (sideLayout.setChartSize(chartWidth, chartHeight, this.topOffset, this.detailFallbackLeft)) {
                sideLayout.calculate(data.rowCount, true, extraCount, true, true, showParentComparison,
                    true, this.statisticsExpanded);
                if (sideLayout.showDetails && (!layout.showStatistics || sideLayout.showStatistics)) {
                    layout = sideLayout;
                }
            }
        }

        this.panelLeft = layout.panelLeft;
        this.panelTop = layout.panelTop;
        this.panelWidth = layout.panelWidth;
        this.panelHeight = layout.panelHeight;
        if (!this.prepareObjects(data, layout.rowCount, layout.showTable)) {
            this.panelWidth = this.previousPanelWidth;
            this.panelHeight = this.previousPanelHeight;
            this.drawPending = true;

            return false;
        }

        this.drawingSucceeded = true;
        this.drawBackground("Background", this.panelLeft, this.panelTop,
            this.panelWidth, this.panelHeight, C'25,31,41', 30);
        this.drawHeader(data, layout);
        if (layout.rowCount == 0) {
            string message = data.status;
            if (StringLen(message) == 0) {
                message = "分析結果を待っています。";
            }

            this.drawText("Empty", message, layout.contentLeft, layout.getMessageTop(),
                layout.contentWidth, 11, clrSilver);

            return this.completeDraw();
        }

        if (!layout.showTable) {
            this.drawText("Small", "一覧を見るにはチャートを広げてください。",
                layout.contentLeft, layout.getMessageTop(), layout.contentWidth, 11, clrSilver);

            return this.completeDraw();
        }

        this.drawTable(data, layout);
        this.drawStatistics(data, layout);
        if (layout.showDetails) {
            this.drawDetails(data.frames[selectedIndex], data.digits, layout);
            this.drawStrength(data.strength, layout);
            if (layout.extraCount > 0) {
                this.drawExtras(data.frames[selectedIndex], layout);
            }
        }

        string hint = data.hint;
        if (this.statisticsExpanded && !layout.showStatistics) {
            hint = "値幅統計を見るにはチャートを広げるか、サブウィンドウを縮めてください。";
        } else if (this.expanded && !layout.showDetails) {
            hint = "詳細を見るにはチャートを広げるか、サブウィンドウを縮めてください。";
        } else if (StringLen(hint) == 0) {
            hint = "行をクリックして時間足を選択 / 詳細ボタンで展開・折り畳み";
        }

        if (this.savedMode && this.savedAutoReturnSeconds > 0) {
            hint += " / " + IntegerToString(this.savedAutoReturnSeconds) + "秒無操作で現在へ戻ります";
        }

        this.drawText("Hint", hint, layout.contentLeft,
            layout.hintTop, layout.contentWidth, 9, clrSilver);

        return this.completeDraw();
    }

    /**
     * 自分の操作を処理し、保存の前後移動だけを呼び出し側へ返す。
     */
    ENUM_ELLIOT_PANEL_ACTION onObjectClick(const string fromName) {
        if (!this.visible || StringLen(this.objectPrefix) == 0 || StringFind(fromName, this.objectPrefix) != 0) {
            return ELLIOT_PANEL_ACTION_NONE;
        }

        if (this.hasSavedComparison() && fromName == this.objectPrefix + "SavedFilter") {
            if (this.panelWidth < 320) {
                this.savedFilterIndex = (this.savedFilterIndex + 1) % 6;
            } else {
                this.savedFilterOpen = !this.savedFilterOpen;
            }
            this.draw();

            return ELLIOT_PANEL_ACTION_HANDLED;
        }

        if (this.savedFilterOpen) {
            this.savedFilterOpen = false;
            if (this.hasSavedComparison()) {
                for (int i = 0; i < 6; i++) {
                    if (fromName == this.objectPrefix + "SavedFilterOption" + IntegerToString(i)) {
                        this.savedFilterIndex = i;
                        this.draw();

                        return ELLIOT_PANEL_ACTION_HANDLED;
                    }
                }
            }
        }

        if (fromName == this.objectPrefix + "Close") {
            this.visible = false;
            this.clear();

            return ELLIOT_PANEL_ACTION_CLOSED;
        }

        if (fromName == this.objectPrefix + "SavedOriginal" || fromName == this.objectPrefix + "SavedComparison") {
            if (this.hasSavedComparison() && this.savedComparison.available) {
                this.savedCorrected = fromName == this.objectPrefix + "SavedComparison";
                this.draw();
            }

            return ELLIOT_PANEL_ACTION_HANDLED;
        }

        if (fromName == this.objectPrefix + "Live") {
            if (this.savedMode && !this.savedData.allowLive) {
                if (this.savedData.alternateLabel != "") {
                    return ELLIOT_PANEL_ACTION_ALTERNATE;
                }

                return ELLIOT_PANEL_ACTION_HANDLED;
            }

            this.showLive();

            return ELLIOT_PANEL_ACTION_HANDLED;
        }

        if (fromName == this.objectPrefix + "Expand") {
            this.expanded = !this.expanded;
            this.draw();

            return ELLIOT_PANEL_ACTION_HANDLED;
        }

        if (fromName == this.objectPrefix + "ComparisonOriginal"
                || fromName == this.objectPrefix + "ComparisonCorrected"
                || fromName == this.objectPrefix + "ComparisonLatest") {
            if (!this.savedMode && this.liveComparisonEnabled) {
                if (fromName == this.objectPrefix + "ComparisonLatest") {
                    this.liveAnalysisMode = 0;
                } else if (this.liveComparison.available) {
                    this.liveAnalysisMode = 1;
                    if (fromName == this.objectPrefix + "ComparisonCorrected") {
                        this.liveAnalysisMode = 2;
                    }
                }

                this.draw();
            }

            return ELLIOT_PANEL_ACTION_HANDLED;
        }

        if (fromName == this.objectPrefix + "StatisticsToggle") {
            this.statisticsExpanded = !this.statisticsExpanded;
            this.draw();

            return ELLIOT_PANEL_ACTION_HANDLED;
        }

        if (fromName == this.objectPrefix + "StatisticsFrameH1"
                || fromName == this.objectPrefix + "StatisticsFrameH4") {
            this.statisticsTimeFrame = PERIOD_H1;
            if (fromName == this.objectPrefix + "StatisticsFrameH4") {
                this.statisticsTimeFrame = PERIOD_H4;
            }

            this.draw();

            return ELLIOT_PANEL_ACTION_HANDLED;
        }

        int statisticsParents[] = {-1, 1, 3, 5};
        for (int i = 0; i < 4; i++) {
            if (fromName == this.objectPrefix + "StatisticsParent" + IntegerToString(i)) {
                this.statisticsParent = statisticsParents[i];
                this.draw();

                return ELLIOT_PANEL_ACTION_HANDLED;
            }
        }

        if (fromName == this.objectPrefix + "Previous" || fromName == this.objectPrefix + "Next") {
            ObjectSetInteger(this.chartId, fromName, OBJPROP_STATE, false);
            if (this.savedMode && fromName == this.objectPrefix + "Previous" && this.savedData.canPrevious) {
                return ELLIOT_PANEL_ACTION_PREVIOUS;
            }
            if (this.savedMode && fromName == this.objectPrefix + "Next" && this.savedData.canNext) {
                return ELLIOT_PANEL_ACTION_NEXT;
            }

            return ELLIOT_PANEL_ACTION_HANDLED;
        }

        ElliotPanelData data = this.getDisplayData();

        int rowCount = MathMax(0, MathMin(8, data.rowCount));
        for (int i = 0; i < rowCount; i++) {
            string rowPrefix = this.objectPrefix + "Row" + IntegerToString(data.frames[i].timeFrame) + "-";
            if (StringFind(fromName, rowPrefix) == 0) {
                this.selectedTimeFrame = data.frames[i].timeFrame;
                this.expanded = true;
                this.draw();

                return ELLIOT_PANEL_ACTION_HANDLED;
            }
        }

        return ELLIOT_PANEL_ACTION_HANDLED;
    }

private:
    /** 初期は開き、現在・保存の切替時にも維持する統計の開閉状態。 */
    bool statisticsExpanded;

    /** 副次波の親番号。-1は全体、1・3・5は親番号別。 */
    int statisticsParent;

    /** 統計欄のH1・H4選択。一覧の時間足選択とは独立する。 */
    ENUM_TIMEFRAMES statisticsTimeFrame;

    /** 表示銘柄の組み込み参考統計。 */
    ElliotWaveStatistics statistics;

    /** 通常版だけが指定する自動復帰説明の秒数。0は説明なし。 */
    int savedAutoReturnSeconds;

    /** 詳細欄を表示できない場合に試す右側配置の左端。0は無効。 */
    int detailFallbackLeft;

    /** チャート下部で他の操作欄に確保する高さ。 */
    int bottomReservedHeight;

    /** 他の操作欄を避ける上端位置。標準は12px。 */
    int topOffset;

    /** 描画先チャート。 */
    long chartId;

    /** このパネルだけが所有する接頭辞。 */
    string prefix;

    /** 現在描画する世代の接頭辞。 */
    string objectPrefix;

    /** 現在の世代が所有する描画要素。 */
    DrawChartObjectRegistry *objects;

    /** 新世代が完成するまで保持する旧世代。 */
    DrawChartObjectRegistry *previousObjects;

    /** 新世代の作成に失敗した場合に戻す接頭辞。 */
    string previousObjectPrefix;

    /** 描画を保留する更新区間の深さ。 */
    int drawBatchDepth;

    /** 更新区間の終了時に描画する場合true。 */
    bool drawPending;

    /** 新しい世代で前面へ配置する場合true。 */
    bool frontPending;

    /** 新世代の作成に失敗した場合に戻す表示幅。 */
    int previousPanelWidth;

    /** 新世代の作成に失敗した場合に戻す表示高さ。 */
    int previousPanelHeight;

    /** 最新の分析結果の表示用キャッシュ。 */
    ElliotPanelData liveData;

    /** 同じ判定時点の元・補正後。描画専用で分析参照を持たない。 */
    ElliotPanelComparisonData liveComparison;

    /** 選択した保存観測の補正前後。現在判定の比較とは混在させない。 */
    ElliotPanelComparisonData savedComparison;

    /** 保存観測の補正状態を取得済みの場合true。記録なしも含む。 */
    bool savedComparisonEnabled;

    /** 保存観測の補正後を選択している場合true。 */
    bool savedCorrected;

    /** 保存観測の移動条件。前後移動とマーカーの再選択では維持する。 */
    int savedFilterIndex;

    /** 保存観測の見出しに移動条件の選択肢を表示中の場合true。 */
    bool savedFilterOpen;

    /** 通常版の現在パネルで比較操作を表示する場合true。 */
    bool liveComparisonEnabled;

    /** 最新0、判定時の元1、判定時の補正後2。保存表示の状態とは独立する。 */
    int liveAnalysisMode;

    /** 選択した保存時刻の表示用キャッシュ。 */
    ElliotPanelData savedData;

    /** 表示中の場合true。 */
    bool visible;

    /** 詳細を展開する場合true。 */
    bool expanded;

    /** 保存データを表示する場合true。 */
    bool savedMode;

    /** 行番号ではなく時間足で保持する選択状態。 */
    int selectedTimeFrame;

    /** 描画したパネルの左端。 */
    int panelLeft;

    /** 描画したパネルの上端。 */
    int panelTop;

    /** 描画したパネルの幅。 */
    int panelWidth;

    /** 描画したパネルの高さ。 */
    int panelHeight;

    /** 今回の描画で全オブジェクトを作成できた場合true。 */
    bool drawingSucceeded;

    /**
     * 背景を追加する時と前面化する時だけ、旧表示を残して次世代を準備する。
     */
    bool prepareObjects(const ElliotPanelData &fromData, const int fromRowCount, const bool fromShowTable) {
        if (this.objects == NULL) {
            this.objects = new DrawChartObjectRegistry(true);
            if (this.objects == NULL) {
                return false;
            }
        }

        bool replace = false;
        if (!this.objects.isEmpty()) {
            replace = this.frontPending || ObjectFind(this.chartId, this.objectPrefix + "Background") < 0;
            if (!replace && fromShowTable) {
                replace = ObjectFind(this.chartId, this.objectPrefix + "HeaderBackground") < 0;
                for (int i = 0; i < fromRowCount && !replace; i++) {
                    string name = this.objectPrefix + "Row" + IntegerToString(fromData.frames[i].timeFrame)
                        + "-Background";
                    replace = ObjectFind(this.chartId, name) < 0;
                }

                if (!replace && this.statisticsExpanded) {
                    replace = this.statisticsBackgroundsMissing();
                }
            }
        }

        if (replace) {
            DrawChartObjectRegistry *replacement = new DrawChartObjectRegistry(true);
            if (replacement == NULL) {
                return false;
            }

            this.previousObjects = this.objects;
            this.previousObjectPrefix = this.objectPrefix;
            this.objects = replacement;
            this.objectPrefix = this.prefix + "L1-";
            if (this.previousObjectPrefix == this.objectPrefix) {
                this.objectPrefix = this.prefix + "L0-";
            }
        }

        this.objects.begin(this.chartId, replace);

        return true;
    }

    /**
     * 不要な要素だけを回収し、完成した新世代がある場合だけ旧世代を解放する。
     */
    bool completeDraw() {
        bool success = this.drawingSucceeded;
        if (success) {
            success = this.objects.finish();
        }

        if (this.previousObjects != NULL) {
            if (success) {
                success = this.objects.show();
            }
            if (success) {
                this.previousObjects.clear();
                delete this.previousObjects;
                this.previousObjects = NULL;
                this.previousObjectPrefix = "";
            } else {
                this.objects.clear();
                delete this.objects;
                this.objects = this.previousObjects;
                this.previousObjects = NULL;
                this.objectPrefix = this.previousObjectPrefix;
                this.previousObjectPrefix = "";
                this.panelWidth = this.previousPanelWidth;
                this.panelHeight = this.previousPanelHeight;
                this.frontPending = true;
            }
        }

        if (success) {
            this.frontPending = false;
        } else {
            this.drawPending = true;
        }

        return success;
    }

    /**
     * 切替先に同じ時間足がなければM5、さらに無ければ最後の行を選択する。
     */
    int resolveSelectedIndex(const ElliotPanelData &fromData) {
        int rowCount = MathMax(0, MathMin(8, fromData.rowCount));
        int fallbackIndex = rowCount - 1;
        for (int i = 0; i < rowCount; i++) {
            if (fromData.frames[i].timeFrame == this.selectedTimeFrame) {
                return i;
            }
            if (fromData.frames[i].timeFrame == PERIOD_M5) {
                fallbackIndex = i;
            }
        }

        if (fallbackIndex >= 0) {
            this.selectedTimeFrame = fromData.frames[fallbackIndex].timeFrame;
        }

        return fallbackIndex;
    }

    /**
     * 波動パネルの現在・保存見出しと、履歴操作パネルを描画する。
     */
    void drawHeader(const ElliotPanelData &fromData, const ElliotPanelLayout &fromLayout) {
        string mode = "現在";
        color modeColor = clrAqua;
        if (this.savedMode) {
            mode = "保存";
            modeColor = clrGold;
        }

        string title = "波動パネル｜" + mode + "｜" + fromData.symbolName;
        if (fromData.title != "") {
            title += " / " + fromData.title;
        }

        // 履歴操作の名前はボタンと同じ段に置き、狭い幅ではツールチップに残す。
        int navigationLabelWidth = 0;
        int navigationOffset = 0;
        int titleWidth = fromLayout.titleWidth;
        if (this.savedMode && fromLayout.panelWidth >= 480) {
            navigationLabelWidth = 112;
            if (fromLayout.headerHeight > 80) {
                navigationOffset = navigationLabelWidth;
            } else {
                titleWidth -= navigationLabelWidth;
            }
        } else if (!this.savedMode && this.liveComparisonEnabled) {
            string originalLabel = "元";
            string correctedLabel = "補正後";
            if (this.liveAnalysisMode == 1) {
                originalLabel = "[元]";
            } else if (this.liveAnalysisMode == 2) {
                correctedLabel = "[補正後]";
            }

            string originalTooltip = "補正前の波動を表示します。\n「補正後」と同じ判定時点の情報です。";
            string correctedTooltip = "売買方向を補正した波動を表示します。\n" + this.liveComparison.reason
                + "\n補正されても、エントリー条件が成立したとは限りません。";
            if (!this.liveComparison.available) {
                originalTooltip = "「元」は現在使えません。\n" + this.liveComparison.reason
                    + "\n補正前後の情報が揃った判定で使えます。";
                correctedTooltip = "「補正後」は現在使えません。\n" + this.liveComparison.reason
                    + "\n補正前後の情報が揃った判定で使えます。";
            }

            string latestTooltip = "比較表示を終了し、最新の通常分析へ戻ります。";
            if (this.liveAnalysisMode == 0) {
                latestTooltip = "すでに最新の通常分析を表示しています。\n「元」「補正後」の表示中に戻るためのボタンです。";
            }
            this.drawButton("ComparisonOriginal", originalLabel, originalTooltip,
                fromLayout.getNavigationLeft(0), fromLayout.navigationTop,
                fromLayout.navigationWidth, this.liveComparison.available);
            this.drawButton("ComparisonCorrected", correctedLabel, correctedTooltip,
                fromLayout.getNavigationLeft(1), fromLayout.navigationTop,
                fromLayout.navigationWidth, this.liveComparison.available);
            this.drawButton("ComparisonLatest", "最新へ", latestTooltip,
                fromLayout.getNavigationLeft(2), fromLayout.navigationTop, 78, this.liveAnalysisMode != 0);
        }

        this.drawText("Title", title,
            fromLayout.contentLeft, fromLayout.getTitleTop(), titleWidth, 12, modeColor);
        this.drawButton("Close", "×", "波動パネルを閉じる",
            fromLayout.closeLeft, fromLayout.getButtonTop(), 24, true);
        string expandText = "詳細 ▼";
        if (this.expanded) {
            expandText = "一覧 ▲";
        }

        this.drawButton("Expand", expandText, "波動詳細パネル・通貨強弱パネル・追加指標の表示を切り替えます。",
            fromLayout.getExpandLeft(), fromLayout.getButtonTop(), 80, true);

        if (this.savedMode) {
            if (navigationLabelWidth > 0 && !this.hasSavedComparison()) {
                this.drawText("NavigationTitle", "履歴操作パネル",
                    fromLayout.navigationLeft + navigationOffset - navigationLabelWidth,
                    fromLayout.navigationTop + 3, navigationLabelWidth - 6, 9, clrSilver,
                    "履歴操作パネル：前・次で保存記録を選択し、現在表示や補正前後の表示を切り替えます。");
            }

            this.drawButton("Previous", "◀ 前", "履歴操作パネル：表示範囲内の古い保存データへ移動します。",
                fromLayout.getNavigationLeft(0) + navigationOffset, fromLayout.navigationTop,
                fromLayout.navigationWidth, fromData.canPrevious);
            this.drawButton("Next", "次 ▶", "履歴操作パネル：表示範囲内の新しい保存データへ移動します。",
                fromLayout.getNavigationLeft(1) + navigationOffset, fromLayout.navigationTop,
                fromLayout.navigationWidth, fromData.canNext);
            if (fromData.allowLive) {
                this.drawButton("Live", "現在へ", "履歴操作パネル：最新の分析結果へ戻ります。",
                    fromLayout.getNavigationLeft(2) + navigationOffset, fromLayout.navigationTop, 78, true);
            } else if (fromData.alternateLabel != "") {
                this.drawButton("Live", fromData.alternateLabel, "保存時の補正前・補正後を切り替えます。判定結果は変わりません。",
                    fromLayout.getNavigationLeft(2) + navigationOffset, fromLayout.navigationTop, 78, true);
            }
        }

        int timeLeft = fromLayout.contentLeft;
        int timeWidth = fromLayout.contentWidth;
        int metadataWidth = fromLayout.contentWidth;
        if (this.hasSavedComparison()) {
            string tooltip = "保存時の補正後の波動を表示します。現在の判定・チャート線は変更しません。\n"
                + this.savedComparison.reason;
            if (!this.savedComparison.available) {
                tooltip = "切り替えできません。\n" + this.savedComparison.reason;
            }
            int buttonLeft = fromLayout.navigationLeft + navigationOffset - navigationLabelWidth;
            int buttonTop = fromLayout.navigationTop;
            if (navigationLabelWidth == 0) {
                buttonLeft = timeLeft;
                buttonTop = fromLayout.timeTop;
                timeLeft += 112;
                timeWidth = MathMax(1, timeWidth - 112);
            }
            this.drawButton("SavedOriginal", "元波動", "保存時の元の波動を表示します。\n" + this.savedComparison.reason,
                buttonLeft, buttonTop, 52, this.savedCorrected && this.savedComparison.available);
            this.drawButton("SavedComparison", "補正後", tooltip, buttonLeft + 56, buttonTop, 52,
                !this.savedCorrected && this.savedComparison.available);

            // 幅の狭いパネルでも前・次と比較ボタンの操作領域を維持する。
            int filterWidth = 118;
            int filterTop = fromLayout.timeTop;
            if (fromLayout.panelWidth >= 480) {
                timeWidth -= filterWidth + 4;
            } else if (fromLayout.panelWidth >= 320) {
                filterTop = fromLayout.navigationTop;
                filterWidth = 82;
            } else {
                this.savedFilterOpen = false;
                filterTop = fromLayout.metadataTop;
                filterWidth = 82;
                metadataWidth -= filterWidth + 4;
            }

            this.drawSavedFilter(fromLayout, filterTop, filterWidth);
        }

        this.drawText("Time", fromData.headerTime, timeLeft, fromLayout.timeTop,
            timeWidth, 12, clrWhite);
        if (this.hasSavedComparison() && this.savedFilterOpen) {
            return;
        }

        string metadata = fromData.metadata;
        if (StringLen(fromData.status) > 0 && fromData.rowCount > 0) {
            metadata = fromData.status + " / " + metadata;
        }

        this.drawText("Metadata", metadata, fromLayout.contentLeft, fromLayout.metadataTop,
            metadataWidth, 9, clrSilver);
    }

    /**
     * 前・次の絞り込みを表示し、展開中だけメタデータの行を選択肢に使う。
     */
    void drawSavedFilter(const ElliotPanelLayout &fromLayout, const int fromTop, const int fromWidth) {
        string labels[] = {"全件", "補正成功", "D1補正", "H4補正", "H1補正", "M15補正"};
        string label = labels[this.savedFilterIndex];
        string tooltip = "前・次の移動条件を選択します。H1チャートでは各時間の代表記録が対象です。";
        if (fromLayout.panelWidth < 320) {
            tooltip = "クリックで前・次の条件を順に切り替えます。全件、補正成功、D1、H4、H1、M15の順です。";
        } else if (this.savedFilterOpen) {
            label += " ▲";
        } else {
            label += " ▼";
        }
        if (fromWidth >= 118) {
            label = "移動 " + label;
        }

        this.drawButton("SavedFilter", label, tooltip, fromLayout.contentLeft + fromLayout.contentWidth - fromWidth,
            fromTop, fromWidth, true);
        if (!this.savedFilterOpen) {
            return;
        }

        string choices[] = {"全件", "成功", "D1", "H4", "H1", "M15"};
        int step = fromLayout.contentWidth / 6;
        for (int i = 0; i < 6; i++) {
            string choice = labels[i];
            if (step < 70) {
                choice = choices[i];
            }

            this.drawButton("SavedFilterOption" + IntegerToString(i), choice, "前・次の移動対象：" + labels[i],
                fromLayout.contentLeft + i * step, fromLayout.metadataTop, step - 3, i != this.savedFilterIndex);
        }
    }

    /**
     * 保存・判定時比較・最新の一枚を選ぶ。異なる時点の行や値幅を組み合わせない。
     */
    ElliotPanelData getDisplayData() {
        if (this.savedMode) {
            if (!this.hasSavedComparison()) {
                return this.savedData;
            }

            ElliotPanelData data = this.savedData;
            if (this.savedComparison.available) {
                data = this.savedComparison.original;
                if (this.savedCorrected) {
                    data = this.savedComparison.corrected;
                }
                // H1表示では従来どおりMN1～H1だけを残す。保存した前後値は変更しない。
                if (this.savedData.rowCount == 5 && data.rowCount >= 5
                        && data.frames[4].timeFrame == PERIOD_H1) {
                    data.rowCount = 5;
                }
            }
            data.title = "保存：元";
            if (this.savedCorrected && this.savedComparison.available) {
                data.title = "保存：補正後";
            }
            data.savedTime = this.savedData.savedTime;
            data.savedAlertId = 0;
            data.allowLive = true;
            data.alternateLabel = "";
            data.canPrevious = this.savedData.canPrevious;
            data.canNext = this.savedData.canNext;
            data.headerTime = this.savedData.headerTime;
            data.metadata = this.savedData.metadata;
            data.status = this.savedComparison.reason;
            data.hint = this.savedData.hint + " / " + this.savedComparison.reason;

            return data;
        }

        if (this.liveComparison.available && this.liveAnalysisMode == 1) {
            return this.liveComparison.original;
        }

        if (this.liveComparison.available && this.liveAnalysisMode == 2) {
            return this.liveComparison.corrected;
        }

        return this.liveData;
    }

    /**
     * GMMA付きの一覧を2段見出しで描画し、幅に余裕がある場合はElliot列を項目別に表示する。
     */
    void drawTable(const ElliotPanelData &fromData, const ElliotPanelLayout &fromLayout) {
        ElliotTableLayout layout;
        layout.objects = this.objects;
        layout.originX = fromLayout.contentLeft;
        layout.originY = fromLayout.tableTop;
        layout.paddingX = 3;
        layout.paddingY = 3;
        layout.rowHeight = fromLayout.rowHeight;
        layout.showBackground = true;
        layout.showSeparators = false;
        layout.clipText = true;
        layout.splitElliot = fromLayout.splitElliot;
        layout.columnVisible[3] = false;
        layout.timeFrameHeader = "時間";
        layout.showJpyPips = true;
        layout.showParentWave = false;
        layout.showParentGroup = true;
        for (int i = 0; i < 3; i++) {
            layout.parentColumnXs[i] = fromLayout.parentColumnXs[i];
            layout.parentColumnWidths[i] = fromLayout.parentColumnWidths[i];
        }

        layout.showGmma = true;
        layout.groupHeaderHeight = fromLayout.groupHeaderHeight;
        layout.headerColor = clrWhiteSmoke;
        layout.backgroundColor = C'38,47,62';
        layout.backgroundZOrder = 31;
        layout.textZOrder = 32;
        for (int i = 0; i < 5; i++) {
            layout.columnXs[i] = fromLayout.columnXs[i];
            layout.columnWidths[i] = fromLayout.columnWidths[i];
            layout.columnFontSizes[i] = fromLayout.tableFontSize;
        }

        // 32px内に「時間」の見出しとMN1を収める。
        layout.columnFontSizes[0] = 10;

        for (int i = 0; i < 2; i++) {
            layout.gmmaColumnXs[i] = fromLayout.gmmaColumnXs[i];
            layout.gmmaColumnWidths[i] = fromLayout.gmmaColumnWidths[i];
        }

        // EMA200は見出しだけ9ptにし、44px内に名称を省略せず表示する。
        layout.columnFontSizes[2] = 9;
        bool drawn = DrawElliotTable::drawHeader(this.chartId, this.objectPrefix + "Header", layout);
        layout.columnFontSizes[2] = fromLayout.tableFontSize;
        this.drawingSucceeded = drawn && this.drawingSucceeded;
        layout.showSeparators = true;
        for (int i = 0; i < fromLayout.rowCount; i++) {
            layout.originY = fromLayout.getTableRowTop(i);
            layout.backgroundColor = C'25,31,41';
            if (i % 2 == 1) {
                layout.backgroundColor = C'31,38,49';
            }
            if (fromData.frames[i].timeFrame == this.selectedTimeFrame) {
                layout.backgroundColor = C'42,59,83';
            }

            bool correctedRow = this.hasSavedComparison() && this.savedComparison.available
                && fromData.frames[i].timeFrame == this.savedComparison.correctionTimeFrame;
            if (correctedRow) {
                layout.backgroundColor = C'77,57,22';
                if (fromData.frames[i].timeFrame == this.selectedTimeFrame) {
                    layout.backgroundColor = C'99,73,29';
                }
            }

            string rowPrefix = this.objectPrefix + "Row" + IntegerToString(fromData.frames[i].timeFrame) + "-";
            layout.tooltips[0] = "時間足：" + fromData.frames[i].row.timeFrameLabel + "\n値動き："
                + ElliotTableFormatter::cellText(fromData.frames[i].row, 3, fromData.digits);
            if (fromData.frames[i].movementTooltip != "") {
                layout.tooltips[0] += "\n" + fromData.frames[i].movementTooltip;
            }
            if (correctedRow) {
                layout.tooltips[0] += "\n" + this.savedComparison.reason;
            }

            layout.jpyPipsText = fromData.frames[i].jpyPipsText;
            layout.jpyPipsTooltip = fromData.frames[i].jpyPipsTooltip;
            layout.parentTooltip = "同じ時間足の親波："
                + ElliotTableFormatter::parentGroupText(fromData.frames[i].row, 0);
            if (fromData.frames[i].row.hasParentWave && StringLen(fromData.frames[i].row.subWave) > 0) {
                layout.parentTooltip = ElliotTableFormatter::parentTooltip(fromData.frames[i].row, fromData.digits)
                    + "\n起点 SRV " + TimeUtil::formatYyyymmddhhmiss(fromData.frames[i].row.parentStartTime)
                    + "\n終点 SRV " + TimeUtil::formatYyyymmddhhmiss(fromData.frames[i].row.parentEndTime);
            }

            drawn = DrawElliotTable::drawRow(this.chartId, rowPrefix, fromData.frames[i].row,
                fromData.digits, fromData.palette, layout);
            this.drawingSucceeded = drawn && this.drawingSucceeded;
        }
    }

    /**
     * 表示中の銘柄のH1・H4統計を同じ表で切り替え、パネルの高さを維持する。
     */
    void drawStatistics(const ElliotPanelData &fromData, const ElliotPanelLayout &fromLayout) {
        this.statistics.selectSymbol(fromData.symbolName, this.statisticsTimeFrame);
        string frame = "H1";
        string h1Label = "[H1]";
        string h4Label = "H4";
        if (this.statisticsTimeFrame == PERIOD_H4) {
            frame = "H4";
            h1Label = "H1";
            h4Label = "[H4]";
        }

        string title = frame + "値幅統計 ▼";
        if (this.statisticsExpanded) {
            title = frame + "値幅統計 ▲";
        }

        this.drawButton("StatisticsToggle", title, "全期間参考統計の開閉。分析・売買判定には使用しません。",
            fromLayout.contentLeft, fromLayout.statisticsTop, 150, true);
        this.drawButton("StatisticsFrameH1", h1Label, "H1の従来条件の統計を表示します。",
            fromLayout.contentLeft + 156, fromLayout.statisticsTop, 42, true);
        this.drawButton("StatisticsFrameH4", h4Label, "H4・EXCLUDEの統計を表示します。",
            fromLayout.contentLeft + 202, fromLayout.statisticsTop, 42, true);
        string period = this.statistics.getPeriodText() + " / pips / 全期間参考";
        if (this.statisticsTimeFrame == PERIOD_H4) {
            period = this.statistics.getPeriodText() + " / pips / EXCLUDE参考";
        }

        this.drawText("StatisticsPeriod", period,
            fromLayout.contentLeft + 252, fromLayout.statisticsTop + 3, fromLayout.contentWidth - 252, 9, clrSilver,
            "元通貨pips。保存当時までの統計ではありません。\n" + this.statistics.getQuality());
        if (!fromLayout.showStatistics) {
            return;
        }

        this.drawRangeRemaining(fromData, fromLayout);
        if (this.statistics.getStatus() != "") {
            this.drawText("StatisticsStatus", fromData.symbolName + " / " + this.statistics.getStatus(),
                fromLayout.contentLeft, fromLayout.statisticsTop + 56, fromLayout.contentWidth, 10, clrSilver);

            return;
        }

        int halfWidth = (fromLayout.contentWidth - 12) / 2;
        int rightLeft = fromLayout.contentLeft + halfWidth + 12;
        this.drawText("StatisticsParentTitle", "親波", fromLayout.contentLeft,
            fromLayout.statisticsTop + 55, halfWidth, 10, clrWhiteSmoke);
        string subTitle = "副次波";
        if (this.statisticsTimeFrame == PERIOD_H4) {
            subTitle = "副次形状";
        }

        this.drawText("StatisticsSubTitle", subTitle, rightLeft,
            fromLayout.statisticsTop + 55, 64, 10, clrWhiteSmoke);
        string choices[] = {"全体", "親1", "親3", "親5"};
        int numbers[] = {-1, 1, 3, 5};
        for (int i = 0; i < 4; i++) {
            string text = choices[i];
            if (this.statisticsParent == numbers[i]) {
                text = "[" + text + "]";
            }

            this.drawButton("StatisticsParent" + IntegerToString(i), text,
                "副次波の対象を切り替えます。全体には複数親番号にまたがる形状も含みます。",
                rightLeft + 66 + i * 52, fromLayout.statisticsTop + 51, 48, true);
        }

        this.drawStatisticsTable(true, -1, fromLayout.contentLeft, halfWidth, fromLayout.statisticsTop + 80);
        this.drawStatisticsTable(false, this.statisticsParent, rightLeft, halfWidth, fromLayout.statisticsTop + 80);
        this.drawText("StatisticsNote", "全期間終了時点の参考統計 / 保存当時までの統計ではありません / 採用条件は各行の説明",
            fromLayout.contentLeft, fromLayout.statisticsTop + 204, fromLayout.contentWidth, 9, clrSilver);
    }

    /**
     * H1は保存された値幅・閾値・残り、H4は表示中の親区間と参考P50との差を表示する。
     * H4の全期間参考値を、保存当時の閾値や将来の伸び代として扱わない。
     */
    void drawRangeRemaining(const ElliotPanelData &fromData, const ElliotPanelLayout &fromLayout) {
        string labels[];
        ArrayResize(labels, 4);
        labels[0] = fromData.h1RangeTargetText;
        labels[1] = "値幅 " + fromData.h1RangeValueText;
        labels[2] = "閾値 " + fromData.h1RangeThresholdText;
        labels[3] = fromData.h1RangeRemainingText;
        string tooltip = fromData.h1RangeRemainingTooltip;
        if (this.statisticsTimeFrame == PERIOD_H4) {
            ElliotTableRowData row;
            row.clear();
            for (int i = 0; i < fromData.rowCount && i < 8; i++) {
                if (fromData.frames[i].timeFrame == PERIOD_H4) {
                    row = fromData.frames[i].row;
                    break;
                }
            }

            string source = "現在";
            if (this.savedMode) {
                source = "保存";
            }

            ElliotPanelH4RangeReference::fill(row, this.statistics, source, labels, tooltip);
        }

        int positions[] = {0, 20, 45, 75, 100};
        for (int i = 0; i < 4; i++) {
            int left = fromLayout.contentLeft + fromLayout.contentWidth * positions[i] / 100;
            int width = fromLayout.contentWidth * (positions[i + 1] - positions[i]) / 100;
            color textColor = clrSilver;
            if (i == 3 && this.statisticsTimeFrame == PERIOD_H1) {
                textColor = fromData.h1RangeRemainingColor;
            }

            this.drawText("StatisticsRemaining" + IntegerToString(i), labels[i], left,
                fromLayout.statisticsTop + 29, width - 4, 10, textColor, tooltip);
        }
    }

    /**
     * セル背景の再作成で既存文字を覆わないよう、破損した表は次世代へまとめて復旧する。
     */
    bool statisticsBackgroundsMissing() {
        string groups[] = {"StatisticsMain", "StatisticsSub"};
        for (int i = 0; i < 2; i++) {
            string group = groups[i];
            if (ObjectFind(this.chartId, this.objectPrefix + group + "Header0") < 0) {
                continue;
            }

            int rowCount = 3 + i;
            for (int j = 0; j < 6; j++) {
                string header = this.objectPrefix + group + "Header" + IntegerToString(j) + "Background";
                if (ObjectFind(this.chartId, header) < 0) {
                    return true;
                }

                for (int k = 0; k < rowCount; k++) {
                    string cell = this.objectPrefix + group + "Row" + IntegerToString(k)
                        + "Cell" + IntegerToString(j) + "Background";
                    if (ObjectFind(this.chartId, cell) < 0) {
                        return true;
                    }
                }
            }
        }

        return false;
    }

    /**
     * 親波3行または副次波4行を罫線付きの表で描画する。
     * 背景を文字より先に作成し、数値は右揃え、波動名は左揃えにする。
     */
    void drawStatisticsTable(const bool fromParent, const int fromParentNumber,
            const int fromLeft, const int fromWidth, const int fromTop) {
        string group = "StatisticsSub";
        if (fromParent) {
            group = "StatisticsMain";
        }

        string labels[] = {"波動", "件数", "中央値", "平均", "P75", "P90"};
        int positions[] = {0, 20, 32, 49, 66, 83, 100};
        string waves[] = {"i", "iii", "v", "CHANGED"};
        int count = 4;
        if (fromParent) {
            waves[0] = "1";
            waves[1] = "3";
            waves[2] = "5";
            count = 3;
        }

        // 隣接セルの境界を1px重ね、外枠・縦罫線・横罫線の太さを揃える。
        for (int i = 0; i < 6; i++) {
            int left = fromLeft + fromWidth * positions[i] / 100;
            int width = fromLeft + fromWidth * positions[i + 1] / 100 - left;
            string tooltip = labels[i];
            if (i == 2) {
                tooltip = "中央値（P50）：集計した値幅の50％がこの値以下になる境目。";
            } else if (i == 4) {
                tooltip = "P75：集計した値幅の75％がこの値以下になる境目。波動が終了する確率ではありません。";
            } else if (i == 5) {
                tooltip = "P90：集計した値幅の90％がこの値以下になる境目。波動が終了する確率ではありません。";
            }

            this.drawBackground(group + "Header" + IntegerToString(i) + "Background",
                left, fromTop, width + 1, 37, C'45,53,66', 31, tooltip);
            int textTop = fromTop + 11;
            if (i == 2) {
                textTop = fromTop + 3;
                this.drawText(group + "MedianPercentile", "（P50）", left + 4, fromTop + 19,
                    width - 8, 9, clrWhiteSmoke, tooltip, 1);
            }

            this.drawText(group + "Header" + IntegerToString(i), labels[i], left + 4, textTop,
                width - 8, 9, clrWhiteSmoke, tooltip, 1);
        }

        for (int i = 0; i < count; i++) {
            string tooltip = this.statistics.getTooltip(fromParent, fromParentNumber, waves[i]);
            for (int j = 0; j < 6; j++) {
                string value = waves[i];
                if (j == 0 && fromParent) {
                    value = "第" + value + "波";
                } else if (j > 0) {
                    value = this.statistics.getCell(fromParent, fromParentNumber, waves[i], j - 1);
                }

                int left = fromLeft + fromWidth * positions[j] / 100;
                int width = fromLeft + fromWidth * positions[j + 1] / 100 - left;
                string key = group + "Row" + IntegerToString(i) + "Cell" + IntegerToString(j);
                int top = fromTop + 36 + i * 20;
                color background = C'29,36,47';
                if (i % 2 == 1) {
                    background = C'35,43,55';
                }

                this.drawBackground(key + "Background", left, top, width + 1, 21, background, 31, tooltip);
                int alignment = 2;
                if (j == 0) {
                    alignment = 0;
                }

                this.drawText(key, value, left + 4, top + 4, width - 8, 9, clrWhiteSmoke, tooltip, alignment);
            }
        }
    }

    /**
     * 波動詳細パネルに選択した時間足を表示する。現在・保存とも値幅の次にJPY換算を追加する。
     */
    void drawDetails(const ElliotPanelFrame &fromFrame, const int fromDigits, const ElliotPanelLayout &fromLayout) {
        this.drawText("DetailTitle", "波動詳細パネル｜" + fromFrame.row.timeFrameLabel,
            fromLayout.contentLeft, fromLayout.detailTop, 244, 11, clrWhiteSmoke);
        this.drawText("DetailMovement", "値動き：" + ElliotTableFormatter::cellText(fromFrame.row, 3, fromDigits),
            fromLayout.contentLeft + 250, fromLayout.detailTop, fromLayout.contentWidth - 250,
            10, clrSilver, fromFrame.movementTooltip);
        if (fromLayout.parentComparisonHeight > 0) {
            this.drawParentComparison(fromFrame, fromDigits, fromLayout);
        }

        string labels[] = {"主波", "副次波", "元波", "確定状態", "補完状態", "前推進波の副",
            "F", "FE", "値幅", "ポイント価格", "ポイント時刻", "波動方向", "JPY換算"};
        for (int i = 0; i < fromLayout.detailCount; i++) {
            int position = i;
            if (fromLayout.detailCount == 13 && i >= 9) {
                position = i + 1;
                if (i == 12) {
                    position = 9;
                }
            }

            string value = detailValue(fromFrame, i, fromDigits);
            string tooltip = labels[i] + ": " + value;
            if (i == 12) {
                tooltip = fromFrame.jpyPipsTooltip;
            }

            color valueColor = clrWhiteSmoke;
            if ((i == 8 || i == 12) && fromFrame.row.rangeWarningText != "") {
                tooltip += "\n" + fromFrame.row.rangeWarningText;
                if (fromFrame.row.rangeWarning) {
                    valueColor = clrYellow;
                }
            }

            this.drawText("DetailLabel" + IntegerToString(i), labels[i], fromLayout.getDetailLeft(position),
                fromLayout.getDetailRowTop(position), 100, 10, clrSilver, tooltip);
            this.drawText("DetailValue" + IntegerToString(i), value, fromLayout.getDetailValueLeft(position),
                fromLayout.getDetailRowTop(position), fromLayout.getDetailValueWidth(), 10, valueColor, tooltip);
        }
    }

    /**
     * 親区間と従来の最新ポイント値を別行で表示する。
     * 最新点のF/FEは従来の元ポイント列の値であり、副次波列で再計算した比率とは区別する。
     */
    void drawParentComparison(const ElliotPanelFrame &fromFrame, const int fromDigits,
            const ElliotPanelLayout &fromLayout) {
        string tooltip = ElliotTableFormatter::parentTooltip(fromFrame.row, fromDigits);
        string summary = ElliotTableFormatter::parentSummaryText(fromFrame.row);
        if (!fromFrame.row.hasParentWave) {
            summary = ElliotTableFormatter::parentGroupText(fromFrame.row, 0);
            tooltip = "同じ時間足の親波：" + summary;
        }

        color parentColor = clrSilver;
        if (fromFrame.row.hasParentWave) {
            tooltip += "\n起点 SRV " + TimeUtil::formatYyyymmddhhmiss(fromFrame.row.parentStartTime)
                + "\n終点 SRV " + TimeUtil::formatYyyymmddhhmiss(fromFrame.row.parentEndTime);
            if (fromFrame.row.parentIsUptrend == 1) {
                parentColor = clrAqua;
            } else if (fromFrame.row.parentIsUptrend == 0) {
                parentColor = clrHotPink;
            }
        }

        this.drawText("ParentComparison", "親波    " + summary,
            fromLayout.contentLeft, fromLayout.detailTop + 24, fromLayout.contentWidth, 10, parentColor, tooltip);
        string latest = "最新点  " + fromFrame.row.mainWave;
        if (StringLen(fromFrame.row.subWave) > 0) {
            latest += "." + fromFrame.row.subWave;
        }

        latest += "  " + ElliotTableFormatter::elliotCellText(fromFrame.row, 7, fromDigits)
            + "  /  " + ElliotTableFormatter::elliotCellText(fromFrame.row, 8, fromDigits);
        this.drawText("LatestComparison", latest, fromLayout.contentLeft, fromLayout.detailTop + 46,
            fromLayout.contentWidth, 10, clrWhiteSmoke,
            "従来の最新ポイント値。F/FEは元ポイント列の基準、値幅は直前ポイントとの差。\n" + latest);
    }

    /**
     * 追加オシレーターを選択行の詳細末尾へ表示する。
     */
    void drawExtras(const ElliotPanelFrame &fromFrame, const ElliotPanelLayout &fromLayout) {
        this.drawText("ExtraTitle", "追加指標", fromLayout.contentLeft, fromLayout.extrasTop,
            fromLayout.contentWidth, 10, clrWhiteSmoke);
        for (int i = 0; i < fromLayout.extraCount; i++) {
            this.drawText("ExtraLabel" + IntegerToString(i), fromFrame.extraLabels[i],
                fromLayout.getDetailLeft(i), fromLayout.getExtraRowTop(i), 100, 10, clrSilver);
            this.drawText("ExtraValue" + IntegerToString(i), fromFrame.extraValues[i],
                fromLayout.getDetailValueLeft(i), fromLayout.getExtraRowTop(i),
                fromLayout.getDetailValueWidth(), 10, fromFrame.extraColors[i]);
        }
    }

    /**
     * 通貨強弱パネルに取得元と長中期・中短期の保存値または現在値を描画する。
     */
    void drawStrength(const ElliotPanelStrength &fromStrength, const ElliotPanelLayout &fromLayout) {
        string title = "通貨強弱パネル";
        if (fromStrength.title != "") {
            title += "｜" + fromStrength.title;
        }

        this.drawText("StrengthTitle", title, fromLayout.contentLeft, fromLayout.strengthTop,
            fromLayout.contentWidth, 10, clrWhiteSmoke, title + "\n" + fromStrength.tooltip);
        string status = fromStrength.status;
        if (!fromStrength.enabled) {
            status = "通貨強弱OFF";
        }
        if (status != "取得済み" && StringLen(status) > 0) {
            this.drawText("StrengthStatus", status, fromLayout.contentLeft, fromLayout.getStrengthStatusTop(),
                fromLayout.contentWidth, 10, clrSilver, fromStrength.tooltip);

            return;
        }

        string headers[] = {"期間", fromStrength.baseCurrency, fromStrength.quoteCurrency, "順位差", "前M5比"};
        for (int i = 0; i < 5; i++) {
            this.drawText("StrengthHeader" + IntegerToString(i), headers[i],
                fromLayout.getStrengthLeft(i), fromLayout.getStrengthHeaderTop(), fromLayout.getStrengthTextWidth(), 9, clrSilver);
        }

        this.drawStrengthRow(fromStrength.longMedium, "長中期", "LongMedium", fromLayout.getStrengthRowTop(0), fromLayout);
        this.drawStrengthRow(fromStrength.mediumShort, "中短期", "MediumShort", fromLayout.getStrengthRowTop(1), fromLayout);
    }

    /**
     * 順位差と前M5比を独立した色で表示する。
     */
    void drawStrengthRow(const ElliotPanelStrengthPeriod &fromPeriod, const string fromTitle,
            const string fromKey, const int fromTop, const ElliotPanelLayout &fromLayout) {
        string values[5];
        values[0] = fromTitle;
        values[1] = "未記録";
        values[2] = "未記録";
        values[3] = "未記録";
        values[4] = "未記録";
        if (fromPeriod.valid) {
            values[1] = IntegerToString(fromPeriod.baseRank) + "位";
            values[2] = IntegerToString(fromPeriod.quoteRank) + "位";
            values[3] = StringFormat("%+d", fromPeriod.gap);
            values[4] = "比較なし";
            if (fromPeriod.comparable) {
                values[4] = "→ 0";
                if (fromPeriod.delta > 0) {
                    values[4] = StringFormat("↑ +%d", fromPeriod.delta);
                } else if (fromPeriod.delta < 0) {
                    values[4] = StringFormat("↓ %d", fromPeriod.delta);
                }
            }
        }

        for (int i = 0; i < 5; i++) {
            color textColor = clrWhiteSmoke;
            if (!fromPeriod.valid && i > 0) {
                textColor = clrSilver;
            }
            if (i == 3) {
                textColor = strengthColor(fromPeriod.gap, fromPeriod.valid);
            }
            if (i == 4) {
                textColor = strengthColor(fromPeriod.delta, fromPeriod.valid && fromPeriod.comparable);
            }

            this.drawText("Strength" + fromKey + IntegerToString(i), values[i],
                fromLayout.getStrengthLeft(i), fromTop, fromLayout.getStrengthTextWidth(), 10, textColor);
        }
    }

    /**
     * 保存の欠損と取得済みゼロを区別して詳細値を整形する。
     */
    static string detailValue(const ElliotPanelFrame &fromFrame, const int fromIndex, const int fromDigits) {
        if (fromIndex == 12) {
            return fromFrame.jpyPipsText;
        }

        if (!fromFrame.row.hasData) {
            return "未記録";
        }

        if (fromIndex == 0) {
            return recordedText(fromFrame.row.mainWave);
        }
        if (fromIndex == 1) {
            if (StringLen(fromFrame.row.subWave) == 0) {
                return "なし";
            }

            return fromFrame.row.subWave;
        }
        if (fromIndex == 2) {
            return recordedText(fromFrame.row.originalWave);
        }
        if (fromIndex == 3) {
            return stateText(fromFrame.row.isConfirmed, "確定", "未確定");
        }
        if (fromIndex == 4) {
            return stateText(fromFrame.row.isAdded, "補完 ★", "通常");
        }
        if (fromIndex == 5) {
            if (fromFrame.row.previousMotiveSubElliotIndex < 0) {
                return "未記録";
            }
            if (fromFrame.row.previousMotiveSubElliotIndex == 0) {
                return "なし";
            }

            return IntegerToString(fromFrame.row.previousMotiveSubElliotIndex) + "副";
        }
        if (fromIndex == 6) {
            return numberText(fromFrame.row.pointFibonacciPercent, fromFrame.row.hasPointFibonacciPercent, 1, "%");
        }
        if (fromIndex == 7) {
            return numberText(fromFrame.row.pointFibonacciExpansionPercent,
                fromFrame.row.hasPointFibonacciExpansionPercent, 1, "%");
        }
        if (fromIndex == 8) {
            return numberText(fromFrame.row.pointPipsDiff, fromFrame.row.hasPointPipsDiff, 1, " pips");
        }
        if (fromIndex == 9) {
            return numberText(fromFrame.row.pointRate, fromFrame.row.hasPointRate, fromDigits, "");
        }
        if (fromIndex == 10) {
            if (fromFrame.pointJstTime > 0) {
                return "JST " + TimeUtil::formatYyyymmddhhmiss(fromFrame.pointJstTime);
            }
            if (fromFrame.pointTime > 0) {
                return "SRV " + TimeUtil::formatYyyymmddhhmiss(fromFrame.pointTime);
            }

            return "未記録";
        }
        if (fromIndex == 11) {
            return stateText(fromFrame.row.isUptrend, "上昇 ▲", "下降 ▼");
        }

        return "";
    }

    /**
     * 未取得状態を維持した数値を返す。
     */
    static string numberText(const double fromValue, const bool fromHasValue,
            const int fromDigits, const string fromSuffix) {
        if (!fromHasValue) {
            return "未記録";
        }

        return DoubleToString(fromValue, fromDigits) + fromSuffix;
    }

    /**
     * 空または未設定のラベルを未記録へ変換する。
     */
    static string recordedText(const string fromText) {
        if (StringLen(fromText) == 0) {
            return "未記録";
        }

        return fromText;
    }

    /**
     * 三状態のフラグを表示名へ変換する。
     */
    static string stateText(const int fromValue, const string fromTrue, const string fromFalse) {
        if (fromValue == 1) {
            return fromTrue;
        }
        if (fromValue == 0) {
            return fromFalse;
        }

        return "未記録";
    }

    /**
     * 順位差・増減の正負と欠損を色へ変換する。
     */
    static color strengthColor(const int fromValue, const bool fromValid) {
        if (!fromValid) {
            return clrSilver;
        }
        if (fromValue > 0) {
            return clrAqua;
        }
        if (fromValue < 0) {
            return clrHotPink;
        }

        return clrWhite;
    }

    /**
     * セル幅に収まる文字を描画し、全文をツールチップへ保持する。
     * @param fromAlignment 0は左、1は中央、2は右揃え。
     */
    void drawText(const string fromKey, const string fromText, const int fromX, const int fromY,
            const int fromWidth, const int fromSize, const color fromColor, const string fromTooltip = "",
            const int fromAlignment = 0) {
        string text = DrawElliotTable::fitText(fromText, fromWidth, "MS Gothic", fromSize);
        if (StringLen(text) == 0) {
            return;
        }

        string name = this.objectPrefix + fromKey;
        if (!this.objects.ensure(name, OBJ_LABEL)) {
            this.drawingSucceeded = false;
            return;
        }

        string tooltip = fromTooltip;
        if (StringLen(tooltip) == 0) {
            tooltip = fromText;
        }
        if (StringLen(tooltip) > 159) {
            tooltip = StringSubstr(tooltip, 0, 158) + "…";
        }

        int anchor = ANCHOR_LEFT_UPPER;
        int left = fromX;
        if (fromAlignment == 1) {
            anchor = ANCHOR_UPPER;
            left += fromWidth / 2;
        } else if (fromAlignment == 2) {
            anchor = ANCHOR_RIGHT_UPPER;
            left += fromWidth;
        }

        bool success = this.objects.setInteger(name, OBJPROP_CORNER, CORNER_LEFT_UPPER)
            && this.objects.setInteger(name, OBJPROP_ANCHOR, anchor)
            && this.objects.setInteger(name, OBJPROP_XDISTANCE, left)
            && this.objects.setInteger(name, OBJPROP_YDISTANCE, fromY)
            && this.objects.setInteger(name, OBJPROP_COLOR, fromColor)
            && this.objects.setInteger(name, OBJPROP_FONTSIZE, fromSize)
            && this.objects.setInteger(name, OBJPROP_BACK, false)
            && this.objects.setInteger(name, OBJPROP_SELECTABLE, false)
            && this.objects.setInteger(name, OBJPROP_HIDDEN, true)
            && this.objects.setInteger(name, OBJPROP_ZORDER, 32)
            && this.objects.setString(name, OBJPROP_FONT, "MS Gothic")
            && this.objects.setString(name, OBJPROP_TEXT, text)
            && this.objects.setString(name, OBJPROP_TOOLTIP, tooltip);
        this.drawingSucceeded = success && this.drawingSucceeded;
    }

    /**
     * 枠の背景を描画する。
     */
    void drawBackground(const string fromKey, const int fromX, const int fromY, const int fromWidth,
            const int fromHeight, const color fromColor, const long fromZOrder, const string fromTooltip = "\n") {
        string name = this.objectPrefix + fromKey;
        if (!this.objects.ensure(name, OBJ_RECTANGLE_LABEL)) {
            this.drawingSucceeded = false;
            return;
        }

        string tooltip = fromTooltip;
        if (StringLen(tooltip) > 159) {
            tooltip = StringSubstr(tooltip, 0, 158) + "…";
        }

        bool success = this.objects.setInteger(name, OBJPROP_CORNER, CORNER_LEFT_UPPER)
            && this.objects.setInteger(name, OBJPROP_XDISTANCE, fromX)
            && this.objects.setInteger(name, OBJPROP_YDISTANCE, fromY)
            && this.objects.setInteger(name, OBJPROP_XSIZE, fromWidth)
            && this.objects.setInteger(name, OBJPROP_YSIZE, fromHeight)
            && this.objects.setInteger(name, OBJPROP_BGCOLOR, fromColor)
            && this.objects.setInteger(name, OBJPROP_BORDER_TYPE, BORDER_FLAT)
            && this.objects.setInteger(name, OBJPROP_COLOR, clrSlateGray)
            && this.objects.setInteger(name, OBJPROP_BACK, false)
            && this.objects.setInteger(name, OBJPROP_SELECTABLE, false)
            && this.objects.setInteger(name, OBJPROP_HIDDEN, true)
            && this.objects.setInteger(name, OBJPROP_ZORDER, fromZOrder)
            && this.objects.setString(name, OBJPROP_TOOLTIP, tooltip);
        this.drawingSucceeded = success && this.drawingSucceeded;
    }

    /**
     * 共通操作ボタンを描画し、無効な移動先は灰色で表示する。
     */
    void drawButton(const string fromKey, const string fromText, const string fromTooltip,
            const int fromX, const int fromY, const int fromWidth, const bool fromEnabled) {
        string name = this.objectPrefix + fromKey;
        if (!this.objects.ensure(name, OBJ_BUTTON)) {
            this.drawingSucceeded = false;
            return;
        }

        color textColor = clrWhiteSmoke;
        if (!fromEnabled) {
            textColor = clrGray;
        }

        bool success = this.objects.setInteger(name, OBJPROP_CORNER, CORNER_LEFT_UPPER)
            && this.objects.setInteger(name, OBJPROP_XDISTANCE, fromX)
            && this.objects.setInteger(name, OBJPROP_YDISTANCE, fromY)
            && this.objects.setInteger(name, OBJPROP_XSIZE, fromWidth)
            && this.objects.setInteger(name, OBJPROP_YSIZE, 22)
            && this.objects.setInteger(name, OBJPROP_BGCOLOR, C'45,53,66')
            && this.objects.setInteger(name, OBJPROP_COLOR, textColor)
            && this.objects.setInteger(name, OBJPROP_FONTSIZE, 9)
            && this.objects.setInteger(name, OBJPROP_BACK, false)
            && this.objects.setInteger(name, OBJPROP_SELECTABLE, false)
            && this.objects.setInteger(name, OBJPROP_HIDDEN, true)
            && this.objects.setInteger(name, OBJPROP_STATE, false)
            && this.objects.setInteger(name, OBJPROP_ZORDER, 33)
            && this.objects.setString(name, OBJPROP_FONT, "MS Gothic")
            && this.objects.setString(name, OBJPROP_TEXT, fromText)
            && this.objects.setString(name, OBJPROP_TOOLTIP, fromTooltip);
        this.drawingSucceeded = success && this.drawingSucceeded;
    }
};

#endif // MSTNG_DRAW_ELLIOT_PANEL_MQH
