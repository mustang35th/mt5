//+------------------------------------------------------------------+
//|                           ZigZagElliotAlertHistoryController.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZIGZAG_ELLIOT_ALERT_HISTORY_CONTROLLER_MQH
#define MSTNG_ZIGZAG_ELLIOT_ALERT_HISTORY_CONTROLLER_MQH

#include <Mstng\Common\AlertCorrectionTimeFrame.mqh>
#include <Mstng\Database\DatabaseYearSearch.mqh>
#include <Mstng\Database\Query\ZigZagElliotAlertHistoryReader.mqh>
#include <Mstng\Draw\Alert\DrawHistoryPanelStack.mqh>
#include <Mstng\Draw\Alert\DrawZigZagElliotAlertHistory.mqh>
#include <Mstng\Draw\Alert\DrawZigZagElliotAlertList.mqh>
#include <Mstng\Draw\Alert\DrawZigZagElliotAlertMarkers.mqh>
#include <Mstng\Draw\Alert\ElliotAlertObjectName.mqh>
#include <Mstng\Draw\Panel\Adapter\ElliotPanelAlertAdapter.mqh>
#include <Mstng\Draw\Panel\DrawElliotPanel.mqh>
#include <Mstng\Indicator\ZigZagElliotAlertHistory\ZigZagElliotAlertHistoryConditions.mqh>
#include <Mstng\Indicator\ZigZagElliotAlertHistory\ZigZagElliotAlertHistoryConfig.mqh>
#include <Mstng\Indicator\ZigZagElliotAlertHistory\ZigZagElliotAlertHistoryData.mqh>
#include <Mstng\Indicator\ZigZagElliotAlertHistory\ZigZagElliotAlertHistoryFilter.mqh>
#include <Mstng\Indicator\ZigZagElliotAlertHistory\ZigZagElliotAlertHistoryJudgment.mqh>
#include <Mstng\Indicator\ZigZagElliotAlertHistory\ZigZagElliotAlertHistoryNavigation.mqh>
#include <Mstng\Indicator\ZigZagElliotAlertHistory\ZigZagElliotAlertHistoryReview.mqh>
#include <Mstng\Indicator\ZigZagElliotAlertHistory\ZigZagElliotHistoryEma200.mqh>
#include <Mstng\Log\Logger.mqh>

/**
 * 保存済みM5アラートの選択・履歴準備・チャート表示を制御する。
 * 分析クラスや売買・メール送信の処理は呼び出さない。
 */
class ZigZagElliotAlertHistoryController {
public:
    /**
     * 操作状態を初期化する。
     */
    ZigZagElliotAlertHistoryController() {
        this.chartId = 0;
        this.drawer = NULL;
        this.markerDrawer = NULL;
        this.alertList = NULL;
        this.elliotPanel = NULL;
        this.ema200 = NULL;
        this.panelReopen = true;
        this.controlsExpanded = true;
        this.scopeExpanded = false;
        this.runListExpanded = false;
        this.runListPage = 0;
        this.runListDrawnFirst = 0;
        this.runListDrawnCount = 0;
        this.runListError = "";
        this.conditionsExpanded = false;
        this.judgmentDetails = false;
        this.reviewDetails = false;
        this.openFilterAction = "";
        this.jumpByDate = true;
        this.jumpDateText = "";
        this.jumpIdText = "";
        this.navigationMessage = "";
        this.comparisonOriginal = false;
        this.selectedIndex = -1;
        this.resolvedRunId = 0;
        this.snapshotLoaded = false;
        this.historyPending = false;
        this.needsRedraw = false;
        this.autoScrollCaptured = false;
        this.ownsMarker = false;
        this.view = ALERT_HISTORY_SELECTED;
        this.logger.setLevel(LOG_INFO);
    }

    /**
     * 自分が作成した描画と接続だけを解放する。
     */
    ~ZigZagElliotAlertHistoryController() {
        this.destroy();
    }

    /**
     * 検索条件を検証し、指定期間の最初のアラートを表示する。
     *
     * @return 初期化結果。
     */
    int initialize(const ZigZagElliotAlertHistoryConfig &fromConfig) {
        this.config = fromConfig;
        this.selectedYear = -1;
        this.nextYearCheck = 0;
        this.filter.reset(this.config.entryOnly);
        this.chartId = ChartID();
        this.symbolName = ChartSymbol(this.chartId);

        if (ChartPeriod(this.chartId) != PERIOD_M5) {
            this.logger.error(__FUNCTION__, "履歴表示はM5チャートで使用してください。");
            return INIT_PARAMETERS_INCORRECT;
        }

        if (!this.config.getPeriod(this.startTime, this.endTime, this.loadError)) {
            this.logger.error(__FUNCTION__, this.loadError);
            return INIT_PARAMETERS_INCORRECT;
        }

        this.scopeRunText = IntegerToString(this.config.runId);
        this.scopeStartText = "";
        this.scopeEndText = "";
        if (this.config.startDate > 0) {
            this.scopeStartText = TimeToString(this.config.startDate, TIME_DATE);
        }
        if (this.config.endDate > 0) {
            this.scopeEndText = TimeToString(this.config.endDate, TIME_DATE);
        }

        if (ObjectFind(this.chartId, "ZzeHistoryOwner") >= 0) {
            this.logger.error(__FUNCTION__, "同じチャートには履歴表示を一つだけ追加してください。");
            return INIT_FAILED;
        }

        this.ownsMarker = ObjectCreate(this.chartId, "ZzeHistoryOwner", OBJ_LABEL, 0, 0, 0);
        if (!this.ownsMarker) {
            return INIT_FAILED;
        }

        // オブジェクト名の63文字制限内に収め、重複起動時は既存の接頭辞を所有しない。
        this.prefix = "ZzeHistory-" + IntegerToString((long)GetMicrosecondCount()) + "-";
        this.panelStack.initialize(this.chartId, this.prefix);
        ObjectSetInteger(this.chartId, "ZzeHistoryOwner", OBJPROP_HIDDEN, true);
        ObjectSetString(this.chartId, "ZzeHistoryOwner", OBJPROP_TEXT, "");

        this.drawer = new DrawZigZagElliotAlertHistory(this.chartId, this.prefix + "Wave-");
        if (this.drawer == NULL) {
            return INIT_FAILED;
        }

        this.markerDrawer = new DrawZigZagElliotAlertMarkers(this.chartId, this.prefix);
        if (this.markerDrawer == NULL) {
            return INIT_FAILED;
        }

        this.alertList = new DrawZigZagElliotAlertList(this.chartId, this.prefix + "List-");
        if (this.alertList == NULL) {
            return INIT_FAILED;
        }

        if (this.config.showTable) {
            this.elliotPanel = new DrawElliotPanel(this.chartId, this.prefix + "Panel-");
            if (this.elliotPanel == NULL) {
                return INIT_FAILED;
            }
        }

        this.originalAutoScroll = (bool)ChartGetInteger(this.chartId, CHART_AUTOSCROLL);
        this.autoScrollCaptured = true;

        PlotIndexSetInteger(0, PLOT_DRAW_TYPE, DRAW_NONE);
        if (this.config.showEma200) {
            this.ema200 = new ZigZagElliotHistoryEma200();
            if (this.ema200 == NULL || !this.ema200.initialize(this.chartId,
                    this.prefix + "Ema-", this.symbolName, this.config.ema200TimeFrame)) {
                this.logger.error(__FUNCTION__, "履歴EMA200の初期化に失敗しました。");
                return INIT_FAILED;
            }
        }

        if (!EventSetTimer(1)) {
            this.logger.error(__FUNCTION__, "履歴表示タイマーを開始できません。");
            return INIT_FAILED;
        }

        IndicatorSetString(INDICATOR_SHORTNAME, "ZigZagElliot Alert History");
        this.reload();

        return INIT_SUCCEEDED;
    }

    /**
     * ボタンクリックと表示領域の変更を処理する。
     */
    void onChartEvent(const int fromEventId, const string fromObjectName,
            const long fromKeyCode = 0, const double fromMouseY = 0) {
        if (fromEventId == CHARTEVENT_OBJECT_ENDEDIT) {
            this.panelStack.endEdit();
            this.captureJumpInputs();
            this.captureScopeInputs();
            this.flushReview();
            this.needsRedraw = true;
            return;
        }

        // 保存に失敗した下書きは、アラート選択やタブ切替で失わない。
        if ((fromEventId == CHARTEVENT_OBJECT_CLICK
                    && fromObjectName != this.prefix + "Ui-Conditions-Review-Note"
                    && fromObjectName != this.prefix + "Ui-Conditions-Review-Revert")
                || (fromEventId == CHARTEVENT_KEYDOWN && fromKeyCode == 27)) {
            if (!this.flushReview()) {
                this.render();
                return;
            }
        }

        if (fromEventId == CHARTEVENT_CHART_CHANGE) {
            this.closeFilterOptions();
            this.needsRedraw = true;
            return;
        }

        if (fromEventId == CHARTEVENT_OBJECT_CLICK) {
            this.panelStack.onClick(fromObjectName);
            this.needsRedraw = true;
        }

        if (fromEventId == CHARTEVENT_KEYDOWN && fromKeyCode == 27 && this.runListExpanded) {
            this.runListExpanded = false;
            this.scopeExpanded = true;
            this.panelStack.activate(2);
            this.render();
            return;
        }

        if (fromEventId == CHARTEVENT_KEYDOWN && fromKeyCode == 27 && this.conditionsExpanded) {
            this.conditionsExpanded = false;
            this.render();
            return;
        }

        if (fromEventId == CHARTEVENT_KEYDOWN && fromKeyCode == 27
                && this.alertList != NULL && this.alertList.isVisible()) {
            this.alertList.close();
            this.render();
            return;
        }

        if (fromEventId == CHARTEVENT_OBJECT_CLICK && this.alertList != NULL) {
            if (this.alertList.isPageInput(fromObjectName)) {
                return;
            }

            int listIndex = -1;
            if (this.alertList.onObjectClick(fromObjectName, listIndex)) {
                if (listIndex >= 0) {
                    this.select(listIndex);
                } else {
                    this.render();
                }

                return;
            }
        }

        if (fromEventId == CHARTEVENT_CLICK
                || (fromEventId == CHARTEVENT_KEYDOWN && fromKeyCode == 27)) {
            if (fromEventId == CHARTEVENT_CLICK
                    && this.containsFilterOptions((int)fromKeyCode, (int)fromMouseY)) {
                return;
            }

            if (this.openFilterAction != "") {
                this.closeFilterOptions();
                this.render();
            }

            return;
        }

        if (fromEventId == CHARTEVENT_OBJECT_CLICK) {
            string action = "";
            if (StringFind(fromObjectName, this.prefix + "Ui-") == 0) {
                action = StringSubstr(fromObjectName, StringLen(this.prefix + "Ui-"));
            }

            if (this.getOptionCount(action) > 0) {
                if (this.alertList != NULL) {
                    this.alertList.close();
                }

                ObjectSetInteger(this.chartId, fromObjectName, OBJPROP_STATE, false);
                string previousAction = this.openFilterAction;
                this.closeFilterOptions();
                if (previousAction != action) {
                    this.openFilterAction = action;
                }

                this.render();
                return;
            }

            int optionCount = this.getOptionCount(this.openFilterAction);
            for (int i = 0; i < optionCount; i++) {
                if (fromObjectName == this.prefix + "Ui-Option-" + IntegerToString(i)) {
                    long previousId = 0;
                    if (this.selectedIndex >= 0 && this.selectedIndex < ArraySize(this.alertIds)) {
                        previousId = this.alertIds[this.selectedIndex];
                    }

                    if (this.openFilterAction == "JumpMode") {
                        this.captureJumpInputs();
                        this.jumpByDate = i == 0;
                        this.closeFilterOptions();
                        this.render();
                        return;
                    }

                    this.filter.selectOption(this.openFilterAction, i);
                    this.closeFilterOptions();
                    this.applyFilter(previousId);
                    return;
                }
            }

            if (this.openFilterAction != "") {
                this.closeFilterOptions();
                this.needsRedraw = true;
                ChartRedraw(this.chartId);
            }
        }

        if (fromEventId == CHARTEVENT_OBJECT_CLICK && this.elliotPanel != NULL) {
            ENUM_ELLIOT_PANEL_ACTION action = this.elliotPanel.onObjectClick(fromObjectName);
            if (action != ELLIOT_PANEL_ACTION_NONE) {
                if (action == ELLIOT_PANEL_ACTION_PREVIOUS) {
                    this.select(this.selectedIndex - 1);
                } else if (action == ELLIOT_PANEL_ACTION_NEXT) {
                    this.select(this.selectedIndex + 1);
                } else if (action == ELLIOT_PANEL_ACTION_ALTERNATE && this.view == ALERT_HISTORY_COMPARISON) {
                    this.comparisonOriginal = !this.comparisonOriginal;
                    this.renderEma200();
                    this.renderPanel();
                }

                this.applyPanelOrder();
                ChartRedraw(this.chartId);
                return;
            }
        }

        if (fromEventId == CHARTEVENT_OBJECT_CLICK
                && StringFind(fromObjectName, this.prefix + ElliotAlertObjectName::MARKER) == 0) {
            for (int i = 0; i < ArraySize(this.alertIds); i++) {
                if (fromObjectName == this.prefix + ElliotAlertObjectName::MARKER
                        + IntegerToString(this.alertIds[i])) {
                    this.select(i);
                    return;
                }
            }

            return;
        }

        if (fromEventId != CHARTEVENT_OBJECT_CLICK
                || StringFind(fromObjectName, this.prefix + "Ui-") != 0) {
            return;
        }

        ObjectSetInteger(this.chartId, fromObjectName, OBJPROP_STATE, false);
        string action = StringSubstr(fromObjectName, StringLen(this.prefix + "Ui-"));
        if (this.handleRunList(action)) {
            this.render();
            return;
        }

        if (action == "AlertList" && this.alertList != NULL) {
            this.scopeExpanded = false;
            this.runListExpanded = false;
            this.conditionsExpanded = false;
            this.alertList.toggle(this.selectedIndex);
            if (this.alertList.isVisible()) {
                this.panelStack.activate(5);
            }
            this.render();
            return;
        }

        if (action == "JumpDateInput" || action == "JumpIdInput"
                || action == "ScopeRunInput" || action == "ScopeStartInput" || action == "ScopeEndInput") {
            return;
        }

        if (this.handleReview(action)) {
            this.render();
            return;
        }

        if (action == "Conditions-Settings" || action == "Conditions-Judgment" || action == "Conditions-Review") {
            this.judgmentDetails = action == "Conditions-Judgment";
            this.reviewDetails = action == "Conditions-Review";
            this.render();
            return;
        }

        if (action == "ToggleConditions" || action == "Conditions-Close") {
            if (action == "Conditions-Close") {
                this.conditionsExpanded = false;
            } else {
                if (!this.snapshotLoaded || this.getScopeWidth() < 320
                        || ChartGetInteger(this.chartId, CHART_HEIGHT_IN_PIXELS, 0) < 464) {
                    return;
                }

                this.conditionsExpanded = !this.conditionsExpanded;
                if (this.conditionsExpanded) {
                    this.panelStack.activate(3);
                }
                this.runListExpanded = false;
                this.controlsExpanded = true;
                this.scopeExpanded = false;
                if (this.alertList != NULL) {
                    this.alertList.close();
                }
            }

            this.render();
            return;
        }

        if (action == "ToggleScope" || action == "ScopeClose") {
            if (this.getScopeWidth() < 320) {
                return;
            }

            if (this.alertList != NULL) {
                this.alertList.close();
            }

            this.scopeExpanded = !this.scopeExpanded;
            if (this.scopeExpanded) {
                this.panelStack.activate(2);
            }
            this.runListExpanded = false;
            this.conditionsExpanded = false;
            this.controlsExpanded = true;
            this.render();
            return;
        }

        if (action == "ApplyScope") {
            this.applyScope();
            return;
        }

        if (action == "Jump") {
            this.jumpToAlert(this.jumpByDate);
            return;
        }

        if (action == "ToggleControls") {
            this.controlsExpanded = !this.controlsExpanded;
            this.render();
            return;
        }

        if (action == "FilterClear" && this.filter.change(action)) {
            long previousId = 0;
            if (this.selectedIndex >= 0 && this.selectedIndex < ArraySize(this.alertIds)) {
                previousId = this.alertIds[this.selectedIndex];
            }

            this.applyFilter(previousId);
            return;
        }

        if (action == "Previous" && this.selectedIndex > 0) {
            this.select(this.selectedIndex - 1);
        } else if (action == "Next" && this.selectedIndex + 1 < ArraySize(this.alertIds)) {
            this.select(this.selectedIndex + 1);
        } else if (action == "Refresh") {
            this.reload();
        } else if (action == "Locate" && this.snapshotLoaded) {
            this.beginHistory();
        } else if (this.snapshotLoaded) {
            bool canCompare = this.snapshot.correctionStatus == "APPLIED";
            if (action == "Selected" && (canCompare || this.snapshot.correctionStatus == "NONE")) {
                this.view = ALERT_HISTORY_SELECTED;
            } else if (action == "Original" && this.snapshot.originalAvailable) {
                this.view = ALERT_HISTORY_ORIGINAL;
            } else if (action == "Comparison" && canCompare) {
                this.view = ALERT_HISTORY_COMPARISON;
                this.comparisonOriginal = false;
            }
        }

        this.panelReopen = true;
        this.render();
    }

    /**
     * 非同期で取得される価格履歴を再確認し、必要な場合だけ描画する。
     */
    void onTimer() {
        if (this.config.firstYear > 0 && this.config.runId == 0 && this.endTime == 0
                && GetTickCount64() >= this.nextYearCheck && !this.review.isDirty()) {
            this.nextYearCheck = GetTickCount64() + 60000;
            if (DatabaseYear::resolve(TimeCurrent(), this.config.firstYear) > this.selectedYear) {
                this.reload();
            }
        }

        if (this.historyPending) {
            this.prepareHistory();
            this.needsRedraw = true;
        }

        if (this.needsRedraw) {
            this.render();
        }

        if (this.ema200 != NULL) {
            if (!this.ema200.update()) {
                ChartRedraw(this.chartId);
            }
        }
    }

    /**
     * 価格履歴の更新を参考EMA曲線だけに通知する。
     */
    void onCalculate(const bool fromReset) {
        if (this.ema200 == NULL) {
            return;
        }

        if (fromReset) {
            this.ema200.reset();
        }

        this.ema200.update();
    }

    /**
     * タイマー、DB接続、所有オブジェクトを解放する。
     */
    void destroy() {
        if (!this.flushReview()) {
            this.logger.error(__FUNCTION__, this.review.error);
        }

        if (this.alertList != NULL) {
            this.alertList.close();
            delete this.alertList;
            this.alertList = NULL;
        }

        EventKillTimer();
        this.reader.close();
        if (this.ema200 != NULL) {
            delete this.ema200;
            this.ema200 = NULL;
        }
        if (this.elliotPanel != NULL) {
            delete this.elliotPanel;
            this.elliotPanel = NULL;
        }
        if (this.drawer != NULL) {
            delete this.drawer;
            this.drawer = NULL;
        }
        if (this.markerDrawer != NULL) {
            this.markerDrawer.clear();
            delete this.markerDrawer;
            this.markerDrawer = NULL;
        }
        if (this.prefix != "") {
            ObjectsDeleteAll(this.chartId, this.prefix);
        }
        if (this.ownsMarker) {
            ObjectDelete(this.chartId, "ZzeHistoryOwner");
            this.ownsMarker = false;
        }

        if (this.autoScrollCaptured) {
            ChartSetInteger(this.chartId, CHART_AUTOSCROLL, this.originalAutoScroll);
            this.autoScrollCaptured = false;
        }
        ArrayFree(this.alertIds);
        ArrayFree(this.markers);
        ArrayFree(this.allMarkers);
        this.snapshot.clear();
    }

private:
    /** 履歴パネルのクリック順と表示順の共通管理。 */
    DrawHistoryPanelStack panelStack;

    /** 再計算曲線と保存値を分離して表示するEMA描画。 */
    ZigZagElliotHistoryEma200 *ema200;

    /** 通常版と共有する保存分析パネル。 */
    DrawElliotPanel *elliotPanel;

    /** 選択・操作で閉じたパネルを再表示する場合true。 */
    bool panelReopen;

    /** 左下の操作欄を展開する場合true。再読込や前後移動では維持する。 */
    bool controlsExpanded;

    /** Run・期間の編集欄を開く場合true。 */
    bool scopeExpanded;

    /** Run候補の選択欄を開く場合true。 */
    bool runListExpanded;

    /** Run候補のページ。0が先頭、1ページ5件。 */
    int runListPage;

    /** 直前に描画したRun行の先頭位置。 */
    int runListDrawnFirst;

    /** 直前に描画したRun行数。再描画で残る行は再利用する。 */
    int runListDrawnCount;

    /** Run候補読取のエラー。表示中のアラートの状態とは分離する。 */
    string runListError;

    /** 同じ通貨・M5の保存Run候補。 */
    ZigZagElliotAlertHistoryRun runChoices[];

    /** 保存Run条件パネルを開いている場合true。 */
    bool conditionsExpanded;

    /** 保存情報パネルで判定詳細を表示する場合true。 */
    bool judgmentDetails;

    /** 保存情報パネルで確認・メモを表示する場合true。 */
    bool reviewDetails;

    /** 選択アラートの確認・メモ編集状態。 */
    ZigZagElliotAlertHistoryReview review;

    /** 適用前のRun入力。0は条件に一致する最新Run。 */
    string scopeRunText;

    /** 適用前の開始日入力。空欄は制限なし。 */
    string scopeStartText;

    /** 適用前の終了日入力。当日を含む。空欄は制限なし。 */
    string scopeEndText;

    /** 移動欄で日時を選択中の場合true。入力値は方法ごとに保持する。 */
    bool jumpByDate;

    /** 上方向に開いている選択欄。空文字は閉じた状態。 */
    string openFilterAction;

    /** 日時移動欄の入力。再描画と折り畳みで維持する。 */
    string jumpDateText;

    /** Alert ID移動欄の入力。再描画と折り畳みで維持する。 */
    string jumpIdText;

    /** 移動できない理由。選択中の詳細とは別に保持する。 */
    string navigationMessage;

    /** 前後比較中の表で補正前を表示する場合true。 */
    bool comparisonOriginal;

    /** 履歴表示設定。 */
    ZigZagElliotAlertHistoryConfig config;

    /** 読み取り専用Reader。 */
    ZigZagElliotAlertHistoryReader reader;

    /** 開いているDBの年。旧DBは0。 */
    int selectedYear;

    /** 新年側の対象Runの再確認期限。 */
    ulong nextYearCheck;

    /** 選択した保存分析。 */
    ZigZagElliotAlertHistorySnapshot snapshot;

    /** 保存波動の描画。 */
    DrawZigZagElliotAlertHistory *drawer;

    /** 絞り込み後の保存ラベル描画。 */
    DrawZigZagElliotAlertMarkers *markerDrawer;

    /** 絞り込み結果をページ単位で選択する一時一覧。 */
    DrawZigZagElliotAlertList *alertList;

    /** 選択一覧と同じ順序の保存ラベル。 */
    ZigZagElliotAlertHistoryMarker markers[];

    /** 同じRun・期間内の全件。ボタン操作ではDB一覧を再取得しない。 */
    ZigZagElliotAlertHistoryMarker allMarkers[];

    /** チャート内で選択した絞り込み条件。 */
    ZigZagElliotAlertHistoryFilter filter;

    /** 操作ログ。 */
    Logger logger;

    /** 対象チャート。 */
    long chartId;

    /** 対象通貨。 */
    string symbolName;

    /** 自分の描画だけを識別する接頭辞。 */
    string prefix;

    /** 条件に一致するアラートIDの時刻順配列。 */
    long alertIds[];

    /** 現在の一覧内位置。 */
    int selectedIndex;

    /** 検索対象Run。 */
    long resolvedRunId;

    /** 開始日時以上。 */
    datetime startTime;

    /** 終了日の翌日未満。 */
    datetime endTime;

    /** 現在の表示モード。 */
    ZigZagElliotAlertHistoryView view;

    /** 親アラートを読み込めた場合true。 */
    bool snapshotLoaded;

    /** 価格履歴を取得中の場合true。 */
    bool historyPending;

    /** 描画更新が必要な場合true。 */
    bool needsRedraw;

    /** 価格履歴の再確認回数。 */
    int historyAttempts;

    /** 波動を表示するために必要な最初の時刻。 */
    datetime historyStartTime;

    /** 一覧の全ラベルを含む履歴終了時刻。 */
    datetime historyEndTime;

    /** 価格履歴の状態説明。 */
    string historyMessage;

    /** 読取エラーまたは検索結果の説明。 */
    string loadError;

    /** 元の自動スクロール状態を保持した場合true。 */
    bool autoScrollCaptured;

    /** 初期化前の自動スクロール。 */
    bool originalAutoScroll;

    /** チャート内の二重起動防止マーカーを所有する場合true。 */
    bool ownsMarker;

    /**
     * 一覧を再読込する。同じIDが残っている場合は選択を維持する。
     */
    void reload() {
        if (!this.flushReview()) {
            this.render();
            return;
        }

        this.runListExpanded = false;
        ArrayFree(this.runChoices);
        this.panelStack.invalidate();
        this.navigationMessage = "";
        long previousId = 0;
        if (this.selectedIndex >= 0 && this.selectedIndex < ArraySize(this.alertIds)) {
            previousId = this.alertIds[this.selectedIndex];
        }

        this.reader.close();
        this.snapshot.clear();
        this.snapshotLoaded = false;
        this.historyPending = false;
        this.historyMessage = "";
        this.selectedIndex = -1;
        this.resolvedRunId = 0;
        ArrayFree(this.alertIds);
        ArrayFree(this.markers);
        ArrayFree(this.allMarkers);
        this.drawer.clear();
        this.markerDrawer.clear();

        int previousYear = this.selectedYear;
        if (!this.loadYearMarkers()) {
            ArrayFree(this.alertIds);
            ArrayFree(this.allMarkers);
            this.logger.error(__FUNCTION__, this.loadError);
            this.render();
            return;
        }

        // 最新Runの解決は従来の入力条件を維持し、解決したRun内ではENTRYを切替可能にする。
        if (this.config.entryOnly && this.resolvedRunId > 0) {
            long runId = this.resolvedRunId;
            if (!this.reader.selectMarkers(this.symbolName, runId,
                    this.startTime, this.endTime, false,
                    this.resolvedRunId, this.alertIds, this.allMarkers, this.loadError)) {
                ArrayFree(this.alertIds);
                ArrayFree(this.allMarkers);
                this.logger.error(__FUNCTION__, this.loadError);
                this.render();
                return;
            }
        }

        if (this.selectedYear != previousYear) {
            previousId = 0;
        }

        this.applyFilter(previousId);
    }

    /**
     * 一覧、詳細、確認メモを同じ年に揃える。読取失敗を該当なしとして扱わない。
     */
    bool loadYearMarkers() {
        DatabaseYearSearch search;
        int pinned = -1;
        if (this.startTime == 0 && this.endTime == 0) {
            pinned = this.selectedYear;
        }

        search.initialize(this.config.firstYear, this.startTime, this.endTime, this.config.runId,
            pinned, TimeCurrent());
        string opened = "";
        this.loadError = "検索期間のAlert DBが見つかりません。";
        for (int year = search.next(); year >= 0; year = search.next()) {
            string path = DatabaseYear::path(this.config.databaseFileName, year);
            if (this.config.firstYear > 0 && !DatabaseYear::exists(path, this.config.useCommonFolder)) {
                continue;
            }

            if (!this.reader.open(path, this.config.useCommonFolder, this.loadError)
                    || !this.reader.selectMarkers(this.symbolName, this.config.runId,
                        this.startTime, this.endTime, this.config.entryOnly,
                        this.resolvedRunId, this.alertIds, this.allMarkers, this.loadError)) {
                return false;
            }

            opened = path;
            this.selectedYear = year;
            if (ArraySize(this.alertIds) > 0) {
                break;
            }
        }

        if (opened == "") {
            return false;
        }

        this.review.configure(opened, this.config.useCommonFolder);

        return true;
    }

    /**
     * 同じ条件の一覧をラベル・件数・前後移動へ反映し、残るAlert IDの選択を維持する。
     */
    void applyFilter(const long fromPreviousId) {
        if (!this.flushReview()) {
            this.render();
            return;
        }

        this.navigationMessage = "";
        if (this.alertList != NULL) {
            this.alertList.focus(0);
        }

        int sourceCount = ArraySize(this.allMarkers);
        ArrayResize(this.alertIds, sourceCount);
        ArrayResize(this.markers, sourceCount);
        int count = 0;
        int initialIndex = 0;
        for (int i = 0; i < sourceCount; i++) {
            if (!this.filter.matches(this.allMarkers[i].side, this.allMarkers[i].isEntry,
                    this.allMarkers[i].waves[6].wave, this.allMarkers[i].correctionStatus)) {
                continue;
            }

            this.alertIds[count] = this.allMarkers[i].alertId;
            this.markers[count] = this.allMarkers[i];
            if (this.alertIds[count] == fromPreviousId) {
                initialIndex = count;
            }
            count++;
        }

        ArrayResize(this.alertIds, count);
        ArrayResize(this.markers, count);
        this.panelReopen = true;
        if (count == 0) {
            this.selectedIndex = -1;
            this.snapshot.clear();
            this.snapshotLoaded = false;
            this.historyPending = false;
            this.historyMessage = "";
            this.view = ALERT_HISTORY_SELECTED;
            if (sourceCount > 0) {
                this.loadError = "絞り込み条件に一致するアラートはありません。";
            } else if (this.loadError == "") {
                this.loadError = "指定した通貨・Run・期間に一致するM5アラートがありません。";
            }

            this.render();
            return;
        }

        this.select(initialIndex);
    }

    /**
     * 一件の分析へ切り替え、前の波動を確実に消してから読み込む。
     */
    void select(const int fromIndex) {
        if (fromIndex < 0 || fromIndex >= ArraySize(this.alertIds)) {
            return;
        }

        if (!this.flushReview()) {
            this.render();
            return;
        }

        this.panelStack.invalidate();

        this.navigationMessage = "";
        this.drawer.clear();
        this.snapshot.clear();
        this.snapshotLoaded = false;
        this.historyPending = false;
        this.historyMessage = "";
        this.loadError = "";
        this.selectedIndex = fromIndex;
        if (this.alertList != NULL) {
            this.alertList.focus(fromIndex);
        }

        this.view = ALERT_HISTORY_SELECTED;
        this.comparisonOriginal = false;
        this.panelReopen = true;

        if (!this.reader.loadSnapshot(this.alertIds[fromIndex], this.snapshot, this.loadError)) {
            this.logger.error(__FUNCTION__, this.loadError);
            this.render();
            return;
        }

        if (this.snapshot.alert.symbolName != this.symbolName
                || this.snapshot.alert.timeFrame != PERIOD_M5
                || this.snapshot.alert.runId != this.resolvedRunId) {
            this.loadError = "選択したアラートの通貨・時間足・Runが検索条件と一致しません。";
            this.snapshot.clear();
            this.render();
            return;
        }

        this.snapshotLoaded = true;
        this.loadReview();
        if (this.snapshot.correctionStatus == "UNRECORDED"
                || this.snapshot.correctionStatus == "INCOMPLETE") {
            this.view = ALERT_HISTORY_ORIGINAL;
        }

        this.beginHistory();
        this.render();
    }

    /**
     * 発生位置と表示対象Waveの価格履歴の準備を開始する。
     */
    void beginHistory() {
        this.historyStartTime = this.snapshot.alert.currentBarTime;
        this.historyEndTime = this.historyStartTime;
        for (int i = 0; i < ArraySize(this.markers); i++) {
            if (!this.markers[i].available) {
                continue;
            }
            if (this.markers[i].barTime < this.historyStartTime) {
                this.historyStartTime = this.markers[i].barTime;
            }
            if (this.markers[i].barTime > this.historyEndTime) {
                this.historyEndTime = this.markers[i].barTime;
            }
        }

        this.findHistoryStart(this.snapshot.originalPoints);
        if (this.snapshot.correctionStatus == "APPLIED") {
            this.findHistoryStart(this.snapshot.correctedPoints);
        }

        this.historyPending = true;
        this.historyAttempts = 0;
        this.historyMessage = "価格履歴を確認しています。";
        this.prepareHistory();
    }

    /**
     * 描画対象の現在足・上位足から必要履歴の開始時刻を探す。
     */
    void findHistoryStart(const ZigZagElliotAlertPointEntity &fromPoints[]) {
        for (int i = 0; i < ArraySize(fromPoints); i++) {
            int timeFrame = fromPoints[i].timeFrame;
            bool isVisible = timeFrame == PERIOD_M5 || timeFrame == PERIOD_M15
                || timeFrame == PERIOD_H1;
            if (this.config.higherCount == 3 && timeFrame == PERIOD_H4) {
                isVisible = true;
            }
            if (isVisible && fromPoints[i].barTime > 0
                    && fromPoints[i].barTime < this.historyStartTime) {
                this.historyStartTime = fromPoints[i].barTime;
            }
        }
    }

    /**
     * 履歴の非同期取得を進める。別の足へ代用して移動しない。
     */
    void prepareHistory() {
        this.historyAttempts++;
        datetime barTime = this.snapshot.alert.currentBarTime;
        datetime copiedTimes[];
        CopyTime(this.symbolName, PERIOD_M5, this.historyStartTime, this.historyEndTime, copiedTimes);
        int barIndex = iBarShift(this.symbolName, PERIOD_M5, barTime, true);
        datetime firstDate = (datetime)SeriesInfoInteger(this.symbolName, PERIOD_M5, SERIES_FIRSTDATE);
        bool hasWaveHistory = firstDate > 0 && firstDate <= this.historyStartTime;
        bool hasAlertHistoryEnd = iBarShift(this.symbolName, PERIOD_M5, this.historyEndTime, true) >= 0;

        if (barIndex >= 0 && hasWaveHistory && hasAlertHistoryEnd) {
            this.historyPending = false;
            this.historyMessage = "保存時点の最新Waveを表示しています。";
            if (!this.navigateToAlert(barIndex)) {
                this.historyMessage = "発生位置へ移動できません。「発生位置へ」で再試行してください。";
            }
            return;
        }

        if (this.historyAttempts >= 15) {
            this.historyPending = false;
            this.historyMessage = "価格履歴不足：接続先・履歴・最大バー数を確認し「発生位置へ」で再試行してください。";
            if (barIndex >= 0) {
                this.navigateToAlert(barIndex);
            }
            this.logger.info(__FUNCTION__, this.historyMessage);
            return;
        }

        this.historyMessage = "価格履歴を準備中（" + IntegerToString(this.historyAttempts)
            + "/15）。保存波動の日時・価格は変更しません。";
    }

    /**
     * 発生足が画面内に入るように移動する。
     */
    bool navigateToAlert(const int fromBarIndex) {
        int totalBars = Bars(this.symbolName, PERIOD_M5);
        int visibleBars = (int)ChartGetInteger(this.chartId, CHART_WIDTH_IN_BARS);
        if (totalBars <= 0 || visibleBars <= 0) {
            return false;
        }

        int firstVisible = fromBarIndex + (int)((double)visibleBars * 0.6);
        if (firstVisible >= totalBars) {
            firstVisible = totalBars - 1;
        }

        if (!ChartSetInteger(this.chartId, CHART_AUTOSCROLL, false)
                || !ChartNavigate(this.chartId, CHART_BEGIN, totalBars - 1 - firstVisible)) {
            return false;
        }

        ChartRedraw(this.chartId);

        return true;
    }

    /**
     * 保存分析と操作欄を描画する。
     */
    void render() {
        this.needsRedraw = false;
        if (this.drawer == NULL) {
            return;
        }

        if (this.snapshotLoaded) {
            this.drawer.draw(this.snapshot, this.view, this.config.higherCount,
                this.config.showPrices, false, 8, false, !this.config.showTable);
        } else {
            this.drawer.clear();
        }

        this.drawControls();
        if (this.markerDrawer != NULL) {
            this.markerDrawer.draw(this.markers, "", 0, false, true);
        }

        this.renderEma200();
        this.renderPanel();
        if (this.alertList != NULL) {
            this.alertList.draw(this.markers, this.selectedIndex,
                10 + this.getControlsWidth(), this.getControlsTop());
        }

        if (this.scopeExpanded && this.getControlsHeight() > 70 && this.getScopeWidth() >= 320) {
            this.drawScopeControls();
        }

        this.drawConditions();
        this.drawRunList();

        this.drawFilterOptions();
        this.applyPanelOrder();
        ChartRedraw(this.chartId);
    }

    /**
     * パネルと同じ分析を選び、EMA200保存値の表示を更新する。
     */
    void renderEma200() {
        if (this.ema200 == NULL) {
            return;
        }

        if (!this.snapshotLoaded) {
            this.ema200.clearSaved();
            return;
        }

        bool original = this.view == ALERT_HISTORY_ORIGINAL
            || (this.view == ALERT_HISTORY_COMPARISON && this.comparisonOriginal);
        this.ema200.drawSaved(this.snapshot, original);
    }

    /**
     * 保存値を共通パネルへ渡す。描画変更で選択時間足・折り畳み・非表示を戻さない。
     */
    void renderPanel() {
        if (this.elliotPanel == NULL) {
            return;
        }

        int chartHeight = (int)ChartGetInteger(this.chartId, CHART_HEIGHT_IN_PIXELS, 0);
        this.elliotPanel.setTopOffset(12);
        this.elliotPanel.setBottomReservedHeight(chartHeight - this.getControlsTop());
        this.elliotPanel.setDetailFallbackLeft(0);
        ElliotPanelData data;
        data.symbolName = this.symbolName;
        data.title = "保存アラート / " + this.symbolName;
        data.allowLive = false;
        data.status = this.loadError;
        if (this.snapshotLoaded) {
            bool original = this.view == ALERT_HISTORY_ORIGINAL
                || (this.view == ALERT_HISTORY_COMPARISON && this.comparisonOriginal);
            ElliotPanelAlertAdapter::build(this.snapshot, original,
                (int)SymbolInfoInteger(this.symbolName, SYMBOL_DIGITS), data);
            if (this.view == ALERT_HISTORY_COMPARISON) {
                data.alternateLabel = "表：前へ";
                if (this.comparisonOriginal) {
                    data.alternateLabel = "表：後へ";
                }

                data.hint = "前後比較：後は実線・前は破線 / 表：前へ・後へで表示分析を切替";
            }
        }

        data.canPrevious = this.selectedIndex > 0;
        data.canNext = this.selectedIndex >= 0 && this.selectedIndex + 1 < ArraySize(this.alertIds);
        this.elliotPanel.beginDrawBatch();
        if (this.panelReopen) {
            this.elliotPanel.showSaved(data);
            this.panelReopen = false;
        } else {
            this.elliotPanel.updateSaved(data);
        }

        this.elliotPanel.endDrawBatch();
    }

    /**
     * パネルの前後関係を反映する。失敗時は次の描画で再試行する。
     */
    void applyPanelOrder() {
        if (!this.panelStack.apply()) {
            this.logger.error(__FUNCTION__, "panel stacking update failed");
            this.needsRedraw = true;
        }
    }

    /**
     * 操作欄と隣接する一覧の配置に共通で使う幅を返す。
     */
    int getControlsWidth() {
        int chartWidth = (int)ChartGetInteger(this.chartId, CHART_WIDTH_IN_PIXELS, 0);

        return (int)MathMin(372, MathMax(24, chartWidth - 20));
    }

    /**
     * 操作欄の高さを返す。小さなチャートでは表の最小高さも確保する。
     */
    int getControlsHeight() {
        int chartHeight = (int)ChartGetInteger(this.chartId, CHART_HEIGHT_IN_PIXELS, 0);
        if (this.controlsExpanded && chartHeight >= 464) {
            return 230;
        }

        return 70;
    }

    /**
     * メインチャート下端から余白を取り、操作欄の上端を求める。
     */
    int getControlsTop() {
        int chartHeight = (int)ChartGetInteger(this.chartId, CHART_HEIGHT_IN_PIXELS, 0);

        return (int)MathMax(8, chartHeight - this.getControlsHeight() - 12);
    }

    /**
     * 操作パネルの右側でRun・期間欄に使える幅を返す。
     */
    int getScopeWidth() {
        int chartWidth = (int)ChartGetInteger(this.chartId, CHART_WIDTH_IN_PIXELS, 0);

        return (int)MathMin(372, chartWidth - this.getControlsWidth() - 30);
    }

    /**
     * 操作欄とRun・期間欄の共通背景を描画する。
     */
    void controlsBackground(const string fromName, const int fromX, const int fromY,
            const int fromWidth, const int fromHeight) {
        string panelName = this.prefix + "Ui-" + fromName;
        if (ObjectFind(this.chartId, panelName) < 0) {
            ObjectCreate(this.chartId, panelName, OBJ_RECTANGLE_LABEL, 0, 0, 0);
        }
        ObjectSetInteger(this.chartId, panelName, OBJPROP_CORNER, CORNER_LEFT_UPPER);
        ObjectSetInteger(this.chartId, panelName, OBJPROP_XDISTANCE, fromX);
        ObjectSetInteger(this.chartId, panelName, OBJPROP_YDISTANCE, fromY);
        ObjectSetInteger(this.chartId, panelName, OBJPROP_XSIZE, fromWidth);
        ObjectSetInteger(this.chartId, panelName, OBJPROP_YSIZE, fromHeight);
        ObjectSetInteger(this.chartId, panelName, OBJPROP_BGCOLOR, C'25,31,41');
        ObjectSetInteger(this.chartId, panelName, OBJPROP_BORDER_TYPE, BORDER_FLAT);
        ObjectSetInteger(this.chartId, panelName, OBJPROP_COLOR, clrSlateGray);
        ObjectSetInteger(this.chartId, panelName, OBJPROP_BACK, false);
        ObjectSetInteger(this.chartId, panelName, OBJPROP_SELECTABLE, false);
        ObjectSetInteger(this.chartId, panelName, OBJPROP_HIDDEN, true);
        ObjectSetInteger(this.chartId, panelName, OBJPROP_ZORDER, 10);
        ObjectSetString(this.chartId, panelName, OBJPROP_TOOLTIP, "\n");
    }

    /**
     * Run候補の選択は入力欄へ反映するだけとし、適用まで現在の検索を変更しない。
     */
    bool handleRunList(const string fromAction) {
        if (fromAction == "RunListOpen") {
            this.panelStack.activate(4);
            this.captureScopeInputs();
            this.scopeExpanded = false;
            this.conditionsExpanded = false;
            this.runListExpanded = true;
            this.runListPage = 0;
            if (this.alertList != NULL) {
                this.alertList.close();
            }

            this.reader.selectRuns(this.symbolName, this.runChoices, this.runListError);

            return true;
        }

        if (StringFind(fromAction, "RunList-") != 0) {
            return false;
        }

        if (!this.runListExpanded) {
            return true;
        }

        int pageCount = (int)MathMax(1, (ArraySize(this.runChoices) + 4) / 5);
        if (fromAction == "RunList-Close") {
            this.runListExpanded = false;
            this.scopeExpanded = true;
            this.panelStack.activate(2);
        } else if (fromAction == "RunList-Refresh") {
            this.reader.selectRuns(this.symbolName, this.runChoices, this.runListError);
            this.runListPage = 0;
        } else if (fromAction == "RunList-First") {
            this.runListPage = 0;
        } else if (fromAction == "RunList-Previous") {
            this.runListPage = (int)MathMax(0, this.runListPage - 1);
        } else if (fromAction == "RunList-Next") {
            this.runListPage = (int)MathMin(pageCount - 1, this.runListPage + 1);
        } else if (fromAction == "RunList-Last") {
            this.runListPage = pageCount - 1;
        } else {
            for (int i = this.runListPage * 5; i < MathMin(ArraySize(this.runChoices), this.runListPage * 5 + 5); i++) {
                if (StringFind(fromAction, "RunList-Row-" + IntegerToString(i) + "-") == 0) {
                    this.scopeRunText = IntegerToString(this.runChoices[i].id);
                    this.runListExpanded = false;
                    this.scopeExpanded = true;
                    this.panelStack.activate(2);
                    this.navigationMessage = "Run " + this.scopeRunText + "を入力しました。期間を確認し「適用」で切り替えます。";
                    break;
                }
            }
        }

        return true;
    }

    /**
     * 全期間のRun候補を5件ずつ表示する。画面の期間・ENTRY絞り込みとは独立する。
     */
    void drawRunList() {
        if (!this.runListExpanded || this.getControlsHeight() <= 70 || this.getScopeWidth() < 320) {
            ObjectsDeleteAll(this.chartId, this.prefix + "Ui-RunList-");
            this.runListDrawnCount = 0;
            return;
        }

        int panelX = 10 + this.getControlsWidth() + 10;
        int chartWidth = (int)ChartGetInteger(this.chartId, CHART_WIDTH_IN_PIXELS, 0);
        int panelWidth = (int)MathMin(660, chartWidth - panelX - 10);
        int panelTop = this.getControlsTop() + this.getControlsHeight() - 414;
        int contentX = panelX + 12;
        int contentWidth = panelWidth - 24;
        int total = ArraySize(this.runChoices);
        int pageCount = (int)MathMax(1, (total + 4) / 5);
        this.runListPage = (int)MathMin(this.runListPage, pageCount - 1);
        this.controlsBackground("RunList-Background", panelX, panelTop, panelWidth, 414);
        this.label("RunList-Title", this.symbolName + " M5 / Run " + IntegerToString(total) + "件",
            contentX, panelTop + 11, clrWhite, contentWidth - 120);
        this.button("RunList-Refresh", "更新", panelX + panelWidth - 114, panelTop + 6, 48, true, false);
        this.button("RunList-Close", "戻る", panelX + panelWidth - 60, panelTop + 6, 48, true, false);
        string message = "全保存期間 / 選択後に「適用」で切替";
        color messageColor = clrSilver;
        if (this.runListError != "") {
            message = this.runListError;
            messageColor = clrOrangeRed;
        } else if (total == 0) {
            message = "この通貨・M5の保存アラートがあるRunはありません。";
        }

        this.label("RunList-Message", message, contentX, panelTop + 40, messageColor, contentWidth);
        // ページ変更で残った行だけを削除する。入力欄や選択アラートは変更しない。
        int first = this.runListPage * 5;
        int end = (int)MathMin(total, first + 5);
        for (int i = this.runListDrawnFirst; i < this.runListDrawnFirst + this.runListDrawnCount; i++) {
            if (i < first || i >= end) {
                ObjectsDeleteAll(this.chartId, this.prefix + "Ui-RunList-Row-" + IntegerToString(i) + "-");
            }
        }

        this.runListDrawnFirst = first;
        this.runListDrawnCount = end - first;
        for (int i = first; i < MathMin(total, first + 5); i++) {
            ZigZagElliotAlertHistoryRun item = this.runChoices[i];
            int top = panelTop + 66 + (i - first) * 60;
            string row = "RunList-Row-" + IntegerToString(i) + "-";
            string started = item.startedAtText;
            string mode = item.sourceMode;
            string version = item.strategyVersion;
            if (started == "") {
                started = "未記録";
            }
            if (mode == "") {
                mode = "未記録";
            }
            if (version == "") {
                version = "未記録";
            }

            this.button(row + "Select", "Run " + IntegerToString(item.id), contentX, top, 90, true,
                this.scopeRunText == IntegerToString(item.id));
            this.label(row + "Started", "実行 " + started + " / " + mode,
                contentX + 96, top + 5, clrSilver, contentWidth - 96);
            string period = "保存(SRV) " + TimeToString(item.firstBarTime, TIME_DATE)
                + "〜" + TimeToString(item.lastBarTime, TIME_DATE)
                + " / Alert " + IntegerToString(item.alertCount) + " / ENTRY " + IntegerToString(item.entryCount);
            this.label(row + "Period", period, contentX, top + 27, clrSilver, contentWidth);
            ObjectSetString(this.chartId, this.prefix + "Ui-" + row + "Period", OBJPROP_TOOLTIP,
                "同銘柄M5の保存アラート範囲(SRV)\n" + TimeToString(item.firstBarTime, TIME_DATE | TIME_SECONDS)
                + "〜" + TimeToString(item.lastBarTime, TIME_DATE | TIME_SECONDS)
                + "\nAlert " + IntegerToString(item.alertCount) + " / ENTRY " + IntegerToString(item.entryCount));
            this.label(row + "Version", "条件版 " + version, contentX, top + 43, clrSilver, contentWidth);
        }

        int footerTop = panelTop + 378;
        this.button("RunList-First", "先頭", contentX, footerTop, 44, this.runListPage > 0, false);
        this.button("RunList-Previous", "前", contentX + 50, footerTop, 44, this.runListPage > 0, false);
        string page = IntegerToString(this.runListPage + 1) + "/" + IntegerToString(pageCount);
        if (total == 0) {
            page = "0/0";
        }

        this.label("RunList-Page", page, contentX + 100, footerTop + 5, clrSilver, 72);
        this.button("RunList-Next", "次", contentX + 178, footerTop, 44, this.runListPage + 1 < pageCount, false);
        this.button("RunList-Last", "最後", contentX + 228, footerTop, 44, this.runListPage + 1 < pageCount, false);
    }

    /**
     * Run・期間の編集欄を操作パネルの右隣に下端を揃えて表示する。
     */
    void drawScopeControls() {
        int panelX = 10 + this.getControlsWidth() + 10;
        int panelWidth = this.getScopeWidth();
        int panelTop = this.getControlsTop() + this.getControlsHeight() - 128;
        int contentX = panelX + 12;
        int contentWidth = panelWidth - 24;
        int inputWidth = (int)MathMax(1, contentWidth - 134);
        int applyX = contentX + contentWidth - 48;
        this.controlsBackground("ScopeBackground", panelX, panelTop, panelWidth, 128);
        this.label("ScopeTitle", "Run・期間", contentX, panelTop + 11, clrSilver, contentWidth - 124);
        this.button("RunListOpen", "Run一覧", applyX - 76, panelTop + 6, 70, true, false);
        this.button("ScopeClose", "閉じる", applyX, panelTop + 6, 48, true, false);
        this.label("ScopeRunLabel", "Run ID", contentX, panelTop + 40, clrSilver, 80);
        this.jumpInput("ScopeRunInput", this.scopeRunText, contentX + 80, panelTop + 35, inputWidth,
            "0は条件に一致する最新Run。正の整数はそのRunだけを検索。適用で期間と一緒に反映。");
        this.button("ApplyScope", "適用", applyX, panelTop + 35, 48, true, false);
        this.label("ScopeStartLabel", "開始日(SRV)", contentX, panelTop + 69, clrSilver, 80);
        this.jumpInput("ScopeStartInput", this.scopeStartText, contentX + 80, panelTop + 64,
            contentWidth - 80, "YYYY.MM.DD。空欄・0は制限なし。開始日を含みます。");
        this.label("ScopeEndLabel", "終了日(SRV)", contentX, panelTop + 98, clrSilver, 80);
        this.jumpInput("ScopeEndInput", this.scopeEndText, contentX + 80, panelTop + 93,
            contentWidth - 80, "YYYY.MM.DD。空欄・0は制限なし。終了日を含みます。");
    }

    /**
     * メモ入力中の文字を再描画・非表示前に保持する。
     */
    void captureReviewInput() {
        string name = this.prefix + "Ui-Conditions-Review-Note";
        if (this.review.ready && ObjectFind(this.chartId, name) >= 0) {
            this.review.note = ObjectGetString(this.chartId, name, OBJPROP_TEXT);
        }
    }

    /**
     * 遷移前に下書きを保存する。失敗時は現在の選択と編集値を保持する。
     */
    bool flushReview() {
        this.captureReviewInput();
        string previousError = this.review.error;
        if (!this.review.save()) {
            this.navigationMessage = this.review.error;
            return false;
        }

        if (previousError != "" && this.navigationMessage == previousError && this.review.error == "") {
            this.navigationMessage = "";
        }

        return true;
    }

    /**
     * 選択アラートの保存メモを読み込み、前の入力欄を再利用しない。
     */
    void loadReview() {
        ObjectDelete(this.chartId, this.prefix + "Ui-Conditions-Review-Note");
        this.review.load(this.snapshot.run.runUid, this.snapshot.alert.id);
    }

    /**
     * 確認状態を即時保存し、指定状態の次のアラートへ移動する。
     */
    bool handleReview(const string fromAction) {
        if (StringFind(fromAction, "Conditions-Review-") != 0) {
            return false;
        }

        if (!this.snapshotLoaded) {
            return true;
        }

        if (fromAction == "Conditions-Review-Revert") {
            this.loadReview();
            this.navigationMessage = this.review.error;
            return true;
        }

        if (!this.review.ready || fromAction == "Conditions-Review-Note") {
            return true;
        }

        if (fromAction == "Conditions-Review-Unseen") {
            this.review.status = 0;
        } else if (fromAction == "Conditions-Review-Done") {
            this.review.status = 1;
        } else if (fromAction == "Conditions-Review-Flag") {
            this.review.status = 2;
        }

        if (!this.flushReview()) {
            return true;
        }

        if (fromAction == "Conditions-Review-NextUnseen" || fromAction == "Conditions-Review-NextFlag") {
            int state = 0;
            if (fromAction == "Conditions-Review-NextFlag") {
                state = 2;
            }

            int index = this.review.next(this.alertIds, this.selectedIndex, state);
            if (index >= 0) {
                this.select(index);
            } else if (this.review.error != "") {
                this.navigationMessage = this.review.error;
            } else {
                this.navigationMessage = "現在の絞り込み結果内に、指定状態の他のアラートはありません。";
            }
        }

        return true;
    }

    /**
     * 確認状態と一行メモを保存情報パネル内へ描画する。
     */
    void drawReview(const int fromX, const int fromTop, const int fromWidth) {
        string status = "未確認";
        if (this.review.status == 1) {
            status = "確認済み";
        } else if (this.review.status == 2) {
            status = "要確認";
        }
        if (!this.review.ready) {
            status = "取得不可";
        }

        this.label("Conditions-Review-State", "確認状態：" + status, fromX, fromTop + 114, clrSilver, fromWidth);
        this.button("Conditions-Review-Unseen", "未確認", fromX, fromTop + 138, 84,
            this.review.ready, this.review.ready && this.review.status == 0);
        this.button("Conditions-Review-Done", "確認済み", fromX + 90, fromTop + 138, 84,
            this.review.ready, this.review.ready && this.review.status == 1);
        this.button("Conditions-Review-Flag", "要確認", fromX + 180, fromTop + 138, 84,
            this.review.ready, this.review.ready && this.review.status == 2);
        this.label("Conditions-Review-Hint", "メモ（1行・500文字まで）", fromX, fromTop + 178, clrSilver, fromWidth);
        this.jumpInput("Conditions-Review-Note", this.review.note, fromX, fromTop + 198, fromWidth,
            "入力確定・アラート移動前に自動保存。保存失敗時は下書きを残します。");
        ObjectSetInteger(this.chartId, this.prefix + "Ui-Conditions-Review-Note", OBJPROP_READONLY, !this.review.ready);
        this.button("Conditions-Review-Save", "保存", fromX, fromTop + 232, 72, this.review.ready, false);
        this.button("Conditions-Review-Revert", "保存値に戻す", fromX + 78, fromTop + 232, 132, true, false);
        this.button("Conditions-Review-NextUnseen", "次の未確認", fromX, fromTop + 266, 126, this.review.ready, false);
        this.button("Conditions-Review-NextFlag", "次の要確認", fromX + 132, fromTop + 266, 126, this.review.ready, false);
        string message = "保存値と一致 / 状態変更・入力確定時に自動保存";
        color messageColor = clrSilver;
        if (this.review.isDirty()) {
            message = "未保存（編集中） / 入力確定時に自動保存";
            messageColor = clrOrange;
        }
        if (this.review.error != "") {
            message = this.review.error;
            messageColor = clrOrangeRed;
        }

        this.label("Conditions-Review-Message", message, fromX, fromTop + 303, messageColor, fromWidth);
    }

    /**
     * 選択Runの条件と採用分析の判定詳細を右隣に表示する。
     */
    void drawConditions() {
        this.captureReviewInput();
        if (!this.conditionsExpanded || !this.snapshotLoaded
                || this.getControlsHeight() <= 70 || this.getScopeWidth() < 320) {
            ObjectsDeleteAll(this.chartId, this.prefix + "Ui-Conditions-");
            return;
        }

        int panelX = 10 + this.getControlsWidth() + 10;
        int chartWidth = (int)ChartGetInteger(this.chartId, CHART_WIDTH_IN_PIXELS, 0);
        int panelWidth = (int)MathMin(520, chartWidth - panelX - 10);
        int panelHeight = 360;
        if (this.judgmentDetails) {
            panelHeight = 430;
        }
        int panelTop = this.getControlsTop() + this.getControlsHeight() - panelHeight;
        int contentX = panelX + 12;
        int contentWidth = panelWidth - 24;
        this.controlsBackground("Conditions-Background", panelX, panelTop, panelWidth, panelHeight);
        this.label("Conditions-Title", "保存情報 / Run " + IntegerToString(this.snapshot.run.id)
            + " / Alert " + IntegerToString(this.snapshot.alert.id),
            contentX, panelTop + 11, clrWhite, contentWidth - 54);
        this.button("Conditions-Close", "閉じる", panelX + panelWidth - 60, panelTop + 6, 48, true, false);
        this.button("Conditions-Settings", "保存条件", contentX, panelTop + 35, 100, true,
            !this.judgmentDetails && !this.reviewDetails);
        this.button("Conditions-Judgment", "判定詳細", contentX + 106, panelTop + 35, 100, true,
            this.judgmentDetails);
        this.button("Conditions-Review", "確認・メモ", contentX + 212, panelTop + 35, 84, true,
            this.reviewDetails);

        string program = this.snapshot.run.programName;
        if (program == "") {
            program = "未記録";
        }
        string version = this.snapshot.run.programVersion;
        if (version == "") {
            version = "未記録";
        }
        string strategy = this.snapshot.run.strategyVersion;
        if (strategy == "") {
            strategy = "未記録";
        }

        this.label("Conditions-Program", "M5 / " + program + " / 版 " + version,
            contentX, panelTop + 69, clrSilver, contentWidth);
        this.label("Conditions-Version", "条件版：" + strategy,
            contentX, panelTop + 90, clrSilver, contentWidth);
        if (this.reviewDetails) {
            for (int i = 0; i < 14; i++) {
                ObjectDelete(this.chartId, this.prefix + "Ui-Conditions-Row" + IntegerToString(i));
            }

            this.drawReview(contentX, panelTop, contentWidth);
            this.label("Conditions-Note", "別ファイルに自動保存。終了時の保存失敗はログに記録。",
                contentX, panelTop + panelHeight - 23, clrDarkGray, contentWidth);
            return;
        }

        ObjectsDeleteAll(this.chartId, this.prefix + "Ui-Conditions-Review-");
        string text = ZigZagElliotAlertHistoryConditions::formatM5(this.snapshot.run.inputText);
        string note = "Run保存値のみ。未記録は推定しません。";
        if (this.judgmentDetails) {
            text = ZigZagElliotAlertHistoryJudgment::format(this.snapshot);
            note = "合否は保存記録のみ。数値は採用分析の値です。";
        }

        string lines[];
        StringSplit(text, '\n', lines);
        for (int i = 0; i < ArraySize(lines); i++) {
            this.label("Conditions-Row" + IntegerToString(i), lines[i],
                contentX, panelTop + 111 + i * 20, clrSilver, contentWidth);
        }

        // 判定詳細から条件へ切り替えたとき、余った行を残さない。
        for (int i = ArraySize(lines); i < 14; i++) {
            ObjectDelete(this.chartId, this.prefix + "Ui-Conditions-Row" + IntegerToString(i));
        }

        this.label("Conditions-Note", note,
            contentX, panelTop + panelHeight - 23, clrDarkGray, contentWidth);
    }

    /**
     * 前後移動・表示モード・選択状態を左下へ配置し、折り畳み時は操作の要約を残す。
     */
    void drawControls() {
        this.captureJumpInputs();
        this.captureScopeInputs();
        color foreground = clrSilver;
        int panelWidth = this.getControlsWidth();
        int panelX = 10;
        int panelTop = this.getControlsTop();
        int panelHeight = this.getControlsHeight();
        int contentX = panelX + 12;
        int contentWidth = panelWidth - 24;
        int selectedWidth = (int)(contentWidth * 126.0 / 348.0);
        int originalWidth = (int)(contentWidth * 100.0 / 348.0);
        int comparisonX = contentX + selectedWidth + originalWidth + 12;

        this.controlsBackground("Background", panelX, panelTop, panelWidth, panelHeight);

        string toggleText = "操作 ▲";
        if (panelHeight > 70) {
            toggleText = "操作 ▼";
        }

        this.button("ToggleControls", toggleText, contentX, panelTop + 6, 84, true, false);
        bool listVisible = this.alertList != NULL && this.alertList.isVisible();
        this.button("AlertList", "アラート一覧", contentX + 90, panelTop + 6, 112, true, listVisible);
        bool scopeVisible = this.scopeExpanded && panelHeight > 70 && this.getScopeWidth() >= 320;
        string scopeText = "Run・期間 ▲";
        if (scopeVisible) {
            scopeText = "Run・期間 ▼";
        }
        this.button("ToggleScope", scopeText, contentX + 208, panelTop + 6,
            (int)MathMax(1, contentWidth - 208), this.getScopeWidth() >= 320, scopeVisible);
        ObjectSetString(this.chartId, this.prefix + "Ui-ToggleScope", OBJPROP_TOOLTIP,
            "Run・期間の入力欄を右側に開閉。右側に320px以上の空き幅が必要です。");
        ObjectSetString(this.chartId, this.prefix + "Ui-ToggleControls", OBJPROP_TOOLTIP,
            "操作欄を展開・折り畳み。チャートの高さが464px未満の場合は自動で折り畳みます。");
        int total = ArraySize(this.alertIds);
        this.button("Previous", "← 前", contentX, panelTop + 35, 72, this.selectedIndex > 0, false);
        this.button("Next", "次 →", contentX + 78, panelTop + 35, 72,
            this.selectedIndex >= 0 && this.selectedIndex + 1 < total, false);
        this.label("Count", IntegerToString(this.selectedIndex + 1) + " / "
            + IntegerToString(total) + "件 / 全" + IntegerToString(ArraySize(this.allMarkers)),
            contentX + 162, panelTop + 40, foreground, contentWidth - 248);
        bool conditionsEnabled = this.snapshotLoaded && this.getScopeWidth() >= 320
            && ChartGetInteger(this.chartId, CHART_HEIGHT_IN_PIXELS, 0) >= 464;
        this.button("ToggleConditions", "保存情報", contentX + contentWidth - 80,
            panelTop + 35, 80, conditionsEnabled, this.conditionsExpanded && panelHeight > 70);
        ObjectSetString(this.chartId, this.prefix + "Ui-ToggleConditions", OBJPROP_TOOLTIP,
            "選択アラートの保存条件・判定詳細・確認メモを右側に表示。\n"
            "右側に320px以上の空き幅と、チャート高さ464px以上が必要です。");
        if (!scopeVisible) {
            string scopeObjects[] = {"ScopeRunLabel", "ScopeRunInput", "ScopeStartLabel", "ScopeStartInput",
                "ScopeEndLabel", "ScopeEndInput", "ApplyScope", "ScopeBackground", "ScopeTitle", "ScopeClose", "RunListOpen"};
            for (int i = 0; i < ArraySize(scopeObjects); i++) {
                ObjectDelete(this.chartId, this.prefix + "Ui-" + scopeObjects[i]);
            }
        }

        if (panelHeight == 70) {
            string details[] = {"Refresh", "Locate", "FilterClear", "Selected", "Original", "Comparison",
                "FilterSide", "FilterEntry", "FilterWave", "FilterCorrection", "Run", "Selection", "Correction", "Status",
                "JumpMode", "JumpDateInput", "JumpIdInput", "Jump"};
            for (int i = 0; i < ArraySize(details); i++) {
                ObjectDelete(this.chartId, this.prefix + "Ui-" + details[i]);
            }

            return;
        }

        this.button("Refresh", "再読込", contentX, panelTop + 64, 75, true, false);
        this.button("Locate", "発生位置へ", contentX + 81, panelTop + 64, 105, this.snapshotLoaded, false);
        this.button("FilterClear", "絞込解除", contentX + 192, panelTop + 64,
            (int)MathMax(1, contentWidth - 192), true, false);

        bool canCompare = this.snapshotLoaded && this.snapshot.correctionStatus == "APPLIED";
        bool canSelect = canCompare
            || (this.snapshotLoaded && this.snapshot.correctionStatus == "NONE");
        this.button("Selected", "採用分析", contentX, panelTop + 93, selectedWidth, canSelect,
            this.view == ALERT_HISTORY_SELECTED);
        string originalLabel = "補正前";
        if (!canCompare) {
            originalLabel = "元分析";
        }
        this.button("Original", originalLabel, contentX + selectedWidth + 6, panelTop + 93, originalWidth,
            this.snapshotLoaded && this.snapshot.originalAvailable,
            this.view == ALERT_HISTORY_ORIGINAL);
        this.button("Comparison", "前後比較", comparisonX, panelTop + 93,
            (int)MathMax(1, contentX + contentWidth - comparisonX), canCompare,
            this.view == ALERT_HISTORY_COMPARISON);

        int filterWidth = (int)MathMax(1, (contentWidth - 6) / 2);
        this.filterButton("FilterSide", contentX, panelTop + 122, filterWidth,
            "クリックして方向を選択。保存されたアラート方向。");
        this.filterButton("FilterEntry", contentX + filterWidth + 6, panelTop + 122, filterWidth,
            "クリックしてENTRYを選択。保存された最終ENTRY判定。");
        this.filterButton("FilterWave", contentX, panelTop + 151, filterWidth,
            "クリックして主波を選択。採用M5主波を使用。");
        this.filterButton("FilterCorrection", contentX + filterWidth + 6, panelTop + 151, filterWidth,
            "クリックして補正を選択。未記録・不完全は不明。");

        int inputWidth = (int)MathMax(1, contentWidth - 134);
        int jumpX = contentX + contentWidth - 48;
        string jumpModeLabel = "日時 ▲";
        if (!this.jumpByDate) {
            jumpModeLabel = "Alert ID ▲";
        }

        this.button("JumpMode", jumpModeLabel, contentX, panelTop + 180, 74, true,
            this.openFilterAction == "JumpMode");
        ObjectSetString(this.chartId, this.prefix + "Ui-JumpMode", OBJPROP_TOOLTIP,
            "日時(SRV)／Alert IDを選択。入力値はそれぞれ保持します。");
        if (this.jumpByDate) {
            ObjectDelete(this.chartId, this.prefix + "Ui-JumpIdInput");
            this.jumpInput("JumpDateInput", this.jumpDateText, contentX + 80, panelTop + 180, inputWidth,
                "サーバー時刻：YYYY.MM.DD HH:MM または YYYY.MM.DD HH:MM:SS。日付だけでも可。");
        } else {
            ObjectDelete(this.chartId, this.prefix + "Ui-JumpDateInput");
            this.jumpInput("JumpIdInput", this.jumpIdText, contentX + 80, panelTop + 180, inputWidth,
                "現在の通貨・Run・期間内のAlert ID。絞り込み条件は維持します。");
        }

        this.button("Jump", "移動", jumpX, panelTop + 180, 48, true, false);

        string runText = this.symbolName + " M5 | Run " + IntegerToString(this.resolvedRunId);
        if (this.selectedYear > 0) {
            runText += " / " + IntegerToString(this.selectedYear);
        }
        if (this.snapshotLoaded) {
            runText += " | " + this.snapshot.run.sourceMode;
        }
        string startText = "制限なし";
        string endText = "制限なし";
        if (this.startTime > 0) {
            startText = TimeToString(this.startTime, TIME_DATE);
        }
        if (this.endTime > 0) {
            endText = TimeToString(this.endTime - 86400, TIME_DATE);
        }
        string periodText = "適用中: Run " + IntegerToString(this.config.runId)
            + "（0=最新） | 開始: " + startText + " | 終了: " + endText;
        ObjectSetString(this.chartId, this.prefix + "Ui-ToggleScope", OBJPROP_TOOLTIP, runText + "\n" + periodText
            + "\n右側に320px以上の空き幅を確保して開いてください。");
        string selectedText = "選択アラートなし";
        if (this.selectedIndex >= 0) {
            selectedText = "Alert " + IntegerToString(this.alertIds[this.selectedIndex]);
        }
        if (this.snapshotLoaded) {
            selectedText += " | Server " + TimeToString(this.snapshot.alert.currentBarTime, TIME_DATE | TIME_SECONDS);
        }
        string correctionText = "";
        if (this.snapshotLoaded) {
            correctionText = this.snapshot.alert.side + " | ENTRY: "
                + this.snapshot.alert.entryResult + " | " + this.correctionLabel();
        }

        string status = this.historyMessage;
        color statusColor = foreground;
        if (this.loadError != "") {
            status = this.loadError;
            statusColor = clrOrangeRed;
        } else if (this.snapshotLoaded) {
            if (!this.snapshot.originalAvailable) {
                status = this.snapshot.originalReason;
                statusColor = clrOrangeRed;
            } else if (this.snapshot.correctionStatus == "INCOMPLETE") {
                status = this.snapshot.correctionReason + " | " + status;
                statusColor = clrOrangeRed;
            }
            string server = this.snapshot.run.sourceServer;
            if (server != "" && server != AccountInfoString(ACCOUNT_SERVER)) {
                status = "保存元サーバー: " + server + "（現在の接続先と異なります） | " + status;
                statusColor = clrOrange;
            }
        }
        int unavailableCount = 0;
        for (int i = 0; i < ArraySize(this.markers); i++) {
            if (!this.markers[i].available) {
                unavailableCount++;
            }
        }

        if (unavailableCount > 0) {
            status = "ラベル保存値不足 " + IntegerToString(unavailableCount) + "件 | " + status;
            statusColor = clrOrange;
        }

        if (this.navigationMessage != "") {
            status = this.navigationMessage;
            statusColor = clrOrange;
        }

        if (status == "") {
            status = runText;
        }

        this.label("Status", status, contentX, panelTop + 210, statusColor, contentWidth);
        ObjectSetString(this.chartId, this.prefix + "Ui-Status", OBJPROP_TOOLTIP,
            status + "\n" + runText + "\n" + selectedText + "\n" + correctionText + "\n" + periodText);
    }

    /**
     * 適用前の入力を保持する。編集中の文字で検索条件を変更しない。
     */
    void captureScopeInputs() {
        if (ObjectFind(this.chartId, this.prefix + "Ui-ScopeRunInput") >= 0) {
            this.scopeRunText = ObjectGetString(this.chartId, this.prefix + "Ui-ScopeRunInput", OBJPROP_TEXT);
        }
        if (ObjectFind(this.chartId, this.prefix + "Ui-ScopeStartInput") >= 0) {
            this.scopeStartText = ObjectGetString(this.chartId, this.prefix + "Ui-ScopeStartInput", OBJPROP_TEXT);
        }
        if (ObjectFind(this.chartId, this.prefix + "Ui-ScopeEndInput") >= 0) {
            this.scopeEndText = ObjectGetString(this.chartId, this.prefix + "Ui-ScopeEndInput", OBJPROP_TEXT);
        }
    }

    /**
     * 検証済みのRun・期間だけを反映し、絞り込みを維持して再読込する。
     * 入力不正では現在の検索条件と選択を維持する。
     */
    void applyScope() {
        this.captureScopeInputs();
        ZigZagElliotAlertHistoryConfig nextConfig = this.config;
        datetime nextStartTime = 0;
        datetime nextEndTime = 0;
        if (!ZigZagElliotAlertHistoryNavigation::parseScope(this.scopeRunText, this.scopeStartText,
                this.scopeEndText, nextConfig.runId, nextConfig.startDate, nextConfig.endDate, this.navigationMessage)
                || !nextConfig.getPeriod(nextStartTime, nextEndTime, this.navigationMessage)) {
            this.render();
            return;
        }

        this.config = nextConfig;
        this.startTime = nextStartTime;
        this.endTime = nextEndTime;
        this.closeFilterOptions();
        if (this.alertList != NULL) {
            this.alertList.close();
        }

        this.reload();
    }

    /**
     * 編集中の文字を取得する。欄がない折り畳み中は保存した入力を維持する。
     */
    void captureJumpInputs() {
        if (ObjectFind(this.chartId, this.prefix + "Ui-JumpDateInput") >= 0) {
            this.jumpDateText = ObjectGetString(this.chartId, this.prefix + "Ui-JumpDateInput", OBJPROP_TEXT);
        }

        if (ObjectFind(this.chartId, this.prefix + "Ui-JumpIdInput") >= 0) {
            this.jumpIdText = ObjectGetString(this.chartId, this.prefix + "Ui-JumpIdInput", OBJPROP_TEXT);
        }
    }

    /**
     * 現在の一覧から移動先を探す。入力不正・対象外では現在の選択を変更しない。
     */
    void jumpToAlert(const bool fromDate) {
        this.captureJumpInputs();
        this.navigationMessage = "";
        int index = -1;
        if (fromDate) {
            datetime targetTime = ZigZagElliotAlertHistoryNavigation::parseTime(this.jumpDateText);
            if (targetTime == 0) {
                this.navigationMessage = "日時は YYYY.MM.DD HH:MM（サーバー時刻）で入力してください。";
            } else {
                index = ZigZagElliotAlertHistoryNavigation::findTime(this.markers, targetTime);
                if (index < 0) {
                    if (ZigZagElliotAlertHistoryNavigation::findTime(this.allMarkers, targetTime) >= 0) {
                        this.navigationMessage = "指定日時以降のアラートは絞り込み対象外です。";
                    } else {
                        this.navigationMessage = "現在の通貨・Run・期間に指定日時以降のアラートはありません。";
                    }
                }
            }
        } else {
            long targetId = ZigZagElliotAlertHistoryNavigation::parseId(this.jumpIdText);
            if (targetId == 0) {
                this.navigationMessage = "Alert IDは正の整数で入力してください。";
            } else {
                index = ZigZagElliotAlertHistoryNavigation::findId(this.markers, targetId);
                if (index < 0) {
                    if (ZigZagElliotAlertHistoryNavigation::findId(this.allMarkers, targetId) >= 0) {
                        this.navigationMessage = "指定Alert IDは絞り込み対象外です。条件を確認してください。";
                    } else {
                        this.navigationMessage = "指定Alert IDは現在の通貨・Run・期間にありません。";
                    }
                }
            }
        }

        if (index >= 0) {
            this.select(index);
            return;
        }

        this.render();
    }

    /**
     * 入力欄を配置する。文字の設定は作成時だけ行い、入力中のカーソルを保つ。
     */
    void jumpInput(const string fromName, const string fromText, const int fromX,
            const int fromY, const int fromWidth, const string fromHint) {
        string name = this.prefix + "Ui-" + fromName;
        if (ObjectFind(this.chartId, name) < 0) {
            ObjectCreate(this.chartId, name, OBJ_EDIT, 0, 0, 0);
            ObjectSetString(this.chartId, name, OBJPROP_TEXT, fromText);
        }

        ObjectSetInteger(this.chartId, name, OBJPROP_CORNER, CORNER_LEFT_UPPER);
        ObjectSetInteger(this.chartId, name, OBJPROP_XDISTANCE, fromX);
        ObjectSetInteger(this.chartId, name, OBJPROP_YDISTANCE, fromY);
        ObjectSetInteger(this.chartId, name, OBJPROP_XSIZE, fromWidth);
        ObjectSetInteger(this.chartId, name, OBJPROP_YSIZE, 25);
        ObjectSetInteger(this.chartId, name, OBJPROP_COLOR, clrWhite);
        ObjectSetInteger(this.chartId, name, OBJPROP_BGCOLOR, C'35,35,35');
        ObjectSetInteger(this.chartId, name, OBJPROP_BORDER_COLOR, clrDimGray);
        ObjectSetInteger(this.chartId, name, OBJPROP_FONTSIZE, 9);
        ObjectSetInteger(this.chartId, name, OBJPROP_ALIGN, ALIGN_LEFT);
        ObjectSetInteger(this.chartId, name, OBJPROP_READONLY, false);
        ObjectSetInteger(this.chartId, name, OBJPROP_SELECTABLE, false);
        ObjectSetInteger(this.chartId, name, OBJPROP_HIDDEN, true);
        ObjectSetInteger(this.chartId, name, OBJPROP_ZORDER, 20);
        ObjectSetString(this.chartId, name, OBJPROP_FONT, "MS Gothic");
        ObjectSetString(this.chartId, name, OBJPROP_TOOLTIP, fromHint);
    }

    /**
     * 絞り込みまたは移動方法の選択肢数を返す。
     */
    int getOptionCount(const string fromAction) {
        if (fromAction == "JumpMode") {
            return 2;
        }

        return this.filter.getOptionCount(fromAction);
    }

    /**
     * 選択リストの項目名を返す。
     */
    string getOptionLabel(const string fromAction, const int fromIndex) {
        if (fromAction == "JumpMode") {
            if (fromIndex == 0) {
                return "日時(SRV)";
            }

            return "Alert ID";
        }

        return this.filter.getLabel(fromAction, fromIndex);
    }

    /**
     * 選択リストで強調する位置を返す。
     */
    int getSelectedOption(const string fromAction) {
        if (fromAction == "JumpMode") {
            if (this.jumpByDate) {
                return 0;
            }

            return 1;
        }

        return this.filter.getSelectedIndex(fromAction);
    }

    /**
     * 現在の選択値と上方向へ開く印を表示する。
     */
    void filterButton(const string fromAction, const int fromX, const int fromY,
            const int fromWidth, const string fromHint) {
        this.button(fromAction, this.filter.getLabel(fromAction) + " ▲", fromX, fromY, fromWidth,
            true, this.filter.isActive(fromAction) || this.openFilterAction == fromAction);
        ObjectSetString(this.chartId, this.prefix + "Ui-" + fromAction, OBJPROP_TOOLTIP, fromHint);
    }

    /**
     * 開いている選択欄を閉じる。検索条件は変更しない。
     */
    void closeFilterOptions() {
        this.openFilterAction = "";
        ObjectsDeleteAll(this.chartId, this.prefix + "Ui-Option-");
    }

    /**
     * オブジェクトとチャートへ重複通知されるクリックを、選択欄の内外で区別する。
     */
    bool containsFilterOptions(const int fromX, const int fromY) {
        int count = this.getOptionCount(this.openFilterAction);
        if (count == 0) {
            return false;
        }

        string anchor = this.prefix + "Ui-" + this.openFilterAction;
        int left = (int)ObjectGetInteger(this.chartId, anchor, OBJPROP_XDISTANCE);
        int top = (int)ObjectGetInteger(this.chartId, anchor, OBJPROP_YDISTANCE);
        int width = (int)ObjectGetInteger(this.chartId, anchor, OBJPROP_XSIZE);
        int menuTop = (int)MathMax(8, top - count * 25 - 4);

        return fromX >= left && fromX < left + width && fromY >= menuTop && fromY < top + 25;
    }

    /**
     * 選択肢を元ボタンの上へ並べ、情報表や既存ボタンより手前でクリックを受ける。
     */
    void drawFilterOptions() {
        ObjectsDeleteAll(this.chartId, this.prefix + "Ui-Option-");
        int count = this.getOptionCount(this.openFilterAction);
        if (count == 0) {
            return;
        }

        if (this.getControlsHeight() == 70) {
            this.openFilterAction = "";
            return;
        }

        string anchor = this.prefix + "Ui-" + this.openFilterAction;
        if (ObjectFind(this.chartId, anchor) < 0) {
            return;
        }

        int left = (int)ObjectGetInteger(this.chartId, anchor, OBJPROP_XDISTANCE);
        int top = (int)ObjectGetInteger(this.chartId, anchor, OBJPROP_YDISTANCE);
        int width = (int)ObjectGetInteger(this.chartId, anchor, OBJPROP_XSIZE);
        int menuTop = (int)MathMax(8, top - count * 25 - 4);
        int selectedOption = this.getSelectedOption(this.openFilterAction);
        for (int i = 0; i < count; i++) {
            this.button("Option-" + IntegerToString(i), this.getOptionLabel(this.openFilterAction, i),
                left, menuTop + i * 25, width, true, selectedOption == i, 100);
        }
    }

    /**
     * 補正情報の保存状態を表示用に取得する。
     */
    string correctionLabel() {
        if (this.snapshot.correctionStatus == "APPLIED") {
            string timeFrame = AlertCorrectionTimeFrame::label(this.snapshot.correction.correctionTimeFrame,
                AlertCorrectionTimeFrame::secondFromText(this.snapshot.alert.timeFrame,
                    this.snapshot.correction.correctionTimeFrame, this.snapshot.correction.selectedAlertText));

            return timeFrame + "補正 " + this.snapshot.correction.originalDirection
                + "→" + this.snapshot.correction.correctedDirection;
        }

        if (this.snapshot.correctionStatus == "NONE") {
            return "補正なし・元分析を採用";
        }

        if (this.snapshot.correctionStatus == "INCOMPLETE") {
            return "補正データ不完全・元分析は比較用";
        }

        return "補正情報未記録";
    }

    /**
     * 有効状態を色で区別した操作ボタンを描画する。
     */
    void button(const string fromName, const string fromText,
            const int fromX, const int fromY, const int fromWidth,
            const bool fromEnabled, const bool fromSelected, const long fromZOrder = 20) {
        string name = this.prefix + "Ui-" + fromName;
        if (ObjectFind(this.chartId, name) < 0) {
            ObjectCreate(this.chartId, name, OBJ_BUTTON, 0, 0, 0);
        }
        color foreground = clrWhite;
        color background = C'55,55,55';
        if (!fromEnabled) {
            foreground = clrGray;
            background = C'35,35,35';
        } else if (fromSelected) {
            background = C'30,85,140';
        }

        ObjectSetInteger(this.chartId, name, OBJPROP_XDISTANCE, fromX);
        ObjectSetInteger(this.chartId, name, OBJPROP_YDISTANCE, fromY);
        ObjectSetInteger(this.chartId, name, OBJPROP_XSIZE, fromWidth);
        ObjectSetInteger(this.chartId, name, OBJPROP_YSIZE, 25);
        ObjectSetInteger(this.chartId, name, OBJPROP_COLOR, foreground);
        ObjectSetInteger(this.chartId, name, OBJPROP_BGCOLOR, background);
        ObjectSetInteger(this.chartId, name, OBJPROP_BORDER_COLOR, clrDimGray);
        ObjectSetInteger(this.chartId, name, OBJPROP_FONTSIZE, 9);
        ObjectSetInteger(this.chartId, name, OBJPROP_STATE, false);
        ObjectSetInteger(this.chartId, name, OBJPROP_SELECTABLE, false);
        ObjectSetInteger(this.chartId, name, OBJPROP_HIDDEN, true);
        ObjectSetInteger(this.chartId, name, OBJPROP_ZORDER, fromZOrder);
        ObjectSetString(this.chartId, name, OBJPROP_FONT, "MS Gothic");
        ObjectSetString(this.chartId, name, OBJPROP_TEXT, fromText);
        ObjectSetString(this.chartId, name, OBJPROP_TOOLTIP, fromText);
    }

    /**
     * 幅に収まる一行ラベルを配置し、全文をツールチップへ保持する。
     */
    void label(const string fromName, const string fromText, const int fromX,
            const int fromY, const color fromColor, const int fromWidth) {
        string name = this.prefix + "Ui-" + fromName;
        if (ObjectFind(this.chartId, name) < 0) {
            ObjectCreate(this.chartId, name, OBJ_LABEL, 0, 0, 0);
        }

        string displayText = fromText;
        if (fromWidth < 20) {
            displayText = "";
        } else {
            TextSetFont("MS Gothic", -90);
            uint textWidth = 0;
            uint textHeight = 0;
            TextGetSize(displayText, textWidth, textHeight);
            while ((int)textWidth > fromWidth && StringLen(displayText) > 1) {
                displayText = StringSubstr(displayText, 0, StringLen(displayText) - 1);
                TextGetSize(displayText + "…", textWidth, textHeight);
            }

            if (displayText != fromText) {
                displayText += "…";
            }
        }

        // 空文字はMT5の既定文字「Label」が表示されるため、空白で非表示にする。
        if (displayText == "") {
            displayText = " ";
        }

        ObjectSetInteger(this.chartId, name, OBJPROP_XDISTANCE, fromX);
        ObjectSetInteger(this.chartId, name, OBJPROP_YDISTANCE, fromY);
        ObjectSetInteger(this.chartId, name, OBJPROP_COLOR, fromColor);
        ObjectSetInteger(this.chartId, name, OBJPROP_FONTSIZE, 9);
        ObjectSetInteger(this.chartId, name, OBJPROP_SELECTABLE, false);
        ObjectSetInteger(this.chartId, name, OBJPROP_HIDDEN, true);
        ObjectSetString(this.chartId, name, OBJPROP_FONT, "MS Gothic");
        ObjectSetString(this.chartId, name, OBJPROP_TEXT, displayText);
        ObjectSetString(this.chartId, name, OBJPROP_TOOLTIP, fromText);
    }
};

#endif
