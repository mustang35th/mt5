//+------------------------------------------------------------------+
//|                      ZigZagElliotCorrectionHistoryController.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_CORRECTION_HISTORY_CONTROLLER_MQH
#define MSTNG_CORRECTION_HISTORY_CONTROLLER_MQH

#include <Mstng\Common\ElliotCorrectionState.mqh>
#include <Mstng\Database\DatabaseYearSearch.mqh>
#include <Mstng\Database\ZigZagElliotCorrectionDatabase.mqh>
#include <Mstng\Draw\Panel\DrawElliotPanel.mqh>
#include <Mstng\ExpertAdvisor\Entry\ElliotEntryReason.mqh>
#include <Mstng\Log\Logger.mqh>

/**
 * 補正検証DBを読み取り、既存波動パネルで記録選択・前後比較を行う。
 * 再分析せず、マーカーは表示範囲内だけ、詳細は選択した一件だけを保持する。
 */
class ZigZagElliotCorrectionHistoryController {
public:
    /**
     * 未接続・未選択で初期化する。
     */
    ZigZagElliotCorrectionHistoryController() {
        this.panel = NULL;
        this.selected = -1;
        this.selectedRun = 0;
        this.sourceFilter = ELLIOT_CORRECTION_SOURCE_ALL;
        this.corrected = true;
        this.recordReady = false;
        this.chartDirty = true;
        this.navigationPending = false;
        this.navigationAttempts = 0;
        this.prefix = "";
        this.markerFirst = -1;
        this.markerLast = -1;
        this.initialized = false;
    }

    /**
     * 専用オブジェクトと接続を解放する。
     */
    ~ZigZagElliotCorrectionHistoryController() { this.close(); }

    /**
     * M5検証の保存値を現在チャートの銘柄で開く。Run 0は条件に合う最新Run。
     */
    bool initialize(const string fromFileName, const bool fromCommon, const long fromRunId,
            const datetime fromStart, const datetime fromEnd, const bool fromAppliedOnly,
            const ZigZagElliotCorrectionSource fromSource = ELLIOT_CORRECTION_SOURCE_ALL,
            const int fromFirstYear = 0) {
        this.chartId = ChartID();
        this.symbolName = _Symbol;
        this.chartTimeFrame = (ENUM_TIMEFRAMES)_Period;
        this.fileName = fromFileName;
        this.common = fromCommon;
        this.firstYear = fromFirstYear;
        this.selectedYear = -1;
        this.nextYearCheck = 0;
        this.runFilter = fromRunId;
        this.startTime = fromStart;
        this.endTime = fromEnd;
        this.appliedOnly = fromAppliedOnly;
        this.sourceFilter = fromSource;
        this.originalAutoScroll = (bool)ChartGetInteger(this.chartId, CHART_AUTOSCROLL);
        this.prefix = "CorrectionHistory-" + IntegerToString((long)GetTickCount64()) + "-";
        this.logger.setLevel(LOG_INFO);
        if (fromRunId < 0 || (fromEnd > 0 && fromStart >= fromEnd)
                || fromFileName == "") {
            this.logger.error(__FUNCTION__, "補正検証DBを開けません。ファイル名・Common設定・表示期間を確認してください。");
            return false;
        }

        this.panel = new DrawElliotPanel(this.chartId, this.prefix + "Panel-");
        if (this.panel == NULL) {
            return false;
        }

        this.panel.setTopOffset(32);
        this.panel.setBottomReservedHeight(30);
        this.initialized = true;
        this.logger.info(__FUNCTION__, "補正検証：保存されたパネルを表示します。波動の再分析・売買判定は行いません。");

        return this.reload();
    }

    /**
     * 保存索引を再読込する。可能なら同じ記録を選択し直す。
     */
    bool reload() {
        long previousId = 0;
        if (this.selected >= 0 && this.selected < ArraySize(this.items)) {
            previousId = this.items[this.selected].id;
        }

        int previousYear = this.selectedYear;
        if (!this.loadYearIndex()) {
            ArrayFree(this.items);
            this.selectedRun = 0;
            this.selected = -1;
            this.recordReady = false;
            this.navigationPending = false;
            this.message = "検証索引を読み込めません。DBの版・破損・アクセス状態を確認してください。";
            this.showRecord();
            this.invalidateMarkers();
            this.drawControls();
            ChartRedraw(this.chartId);
            this.logger.error(__FUNCTION__, this.message);
            return false;
        }

        this.selected = -1;
        this.recordReady = false;
        this.navigationPending = false;
        this.message = "条件に一致する検証記録がありません。収集種別・Run・期間・補正成功のみの設定を確認してください。";
        this.invalidateMarkers();
        if (ArraySize(this.items) > 0) {
            int target = 0;
            for (int i = 0; i < ArraySize(this.items); i++) {
                if (this.selectedYear == previousYear && this.items[i].id == previousId) {
                    target = i;
                    break;
                }
            }

            this.select(target, true);
        } else {
            this.showRecord();
        }
        this.drawMarkers();
        this.drawControls();
        ChartRedraw(this.chartId);

        return true;
    }

    /**
     * スクロール・履歴取得後の描画を一秒単位にまとめる。
     */
    void onTimer() {
        if (!this.initialized) {
            return;
        }

        if (this.firstYear > 0 && this.runFilter == 0 && this.endTime == 0
                && GetTickCount64() >= this.nextYearCheck) {
            this.nextYearCheck = GetTickCount64() + 60000;
            if (DatabaseYear::resolve(TimeCurrent(), this.firstYear) > this.selectedYear) {
                this.reload();
            }
        }

        if (this.navigationPending) {
            this.navigate();
        }
        if (this.chartDirty) {
            this.chartDirty = false;
            this.drawMarkers();
            this.panel.draw();
            this.drawControls();
            ChartRedraw(this.chartId);
        }
    }

    /**
     * 共通パネルの操作と保存マーカーのクリックを処理する。
     */
    void onChartEvent(const int fromId, const string fromName) {
        if (!this.initialized) {
            return;
        }

        if (fromId == CHARTEVENT_CHART_CHANGE) {
            this.chartDirty = true;
            return;
        }
        if (fromId != CHARTEVENT_OBJECT_CLICK) {
            return;
        }

        if (fromName == this.prefix + "Reload") {
            ObjectSetInteger(this.chartId, fromName, OBJPROP_STATE, false);
            this.reload();
            return;
        }
        if (fromName == this.prefix + "Locate") {
            ObjectSetInteger(this.chartId, fromName, OBJPROP_STATE, false);
            if (this.selected >= 0) {
                this.navigationPending = true;
                this.navigationAttempts = 0;
                this.navigate();
                this.showRecord();
            }
            return;
        }

        ENUM_ELLIOT_PANEL_ACTION action = this.panel.onObjectClick(fromName);
        if (action == ELLIOT_PANEL_ACTION_PREVIOUS) {
            this.select(this.selected - 1, true);
        } else if (action == ELLIOT_PANEL_ACTION_NEXT) {
            this.select(this.selected + 1, true);
        } else if (action == ELLIOT_PANEL_ACTION_ALTERNATE) {
            if (this.recordReady && this.record.state == ElliotCorrectionState::APPLIED) {
                this.corrected = !this.corrected;
                this.showRecord();
            }
        } else if (action == ELLIOT_PANEL_ACTION_NONE) {
            string markerPrefix = this.prefix + "Marker-";
            if (StringFind(fromName, markerPrefix) == 0) {
                string indexText = StringSubstr(fromName, StringLen(markerPrefix));
                int index = (int)StringToInteger(indexText);
                if (IntegerToString(index) == indexText) {
                    this.select(index, false);
                }
            }
        }
        this.drawControls();
        ChartRedraw(this.chartId);
    }

    /**
     * 自分のパネル・目印だけを消し、自動スクロール設定を戻す。
     */
    void close() {
        if (this.panel != NULL) {
            delete this.panel;
            this.panel = NULL;
        }
        if (this.prefix != "") {
            ObjectsDeleteAll(this.chartId, this.prefix);
        }
        if (this.initialized) {
            ChartSetInteger(this.chartId, CHART_AUTOSCROLL, this.originalAutoScroll);
        }
        this.database.close();
        this.initialized = false;
    }

private:
    /** 年を含めない相対ファイル名。 */
    string fileName;

    /** 共通フォルダーを使用する場合true。 */
    bool common;

    /** LIVE分割開始年。0は固定DB。 */
    int firstYear;

    /** 現在開いている年。 */
    int selectedYear;

    /** 新年側の対象Runの再確認期限。 */
    ulong nextYearCheck;

    /** 読取専用DB。 */
    ZigZagElliotCorrectionDatabase database;

    /** 共通波動パネル。 */
    DrawElliotPanel *panel;

    /** 軽量な保存索引。 */
    ZigZagElliotCorrectionIndex items[];

    /** 現在選択した記録。 */
    ZigZagElliotCorrectionRecord record;

    /** チャートID。 */
    long chartId;

    /** このインスタンスが所有する名前の接頭辞。 */
    string prefix;

    /** 対象銘柄。 */
    string symbolName;

    /** 閲覧チャートの時間足。 */
    ENUM_TIMEFRAMES chartTimeFrame;

    /** 選択Runの入力値。0は最新。 */
    long runFilter;

    /** 実際に選択したRun。 */
    long selectedRun;

    /** 選択索引。 */
    int selected;

    /** 表示開始時刻。 */
    datetime startTime;

    /** 表示終了時刻。この時刻を含まない。 */
    datetime endTime;

    /** 最新Run選択・再読込に使用する収集種別。 */
    ZigZagElliotCorrectionSource sourceFilter;

    /** 補正成功だけを表示する場合true。 */
    bool appliedOnly;

    /** 選択した記録を完全に読み込めた場合true。 */
    bool recordReady;

    /** 補正後を表示中の場合true。 */
    bool corrected;

    /** チャート更新を待つ場合true。 */
    bool chartDirty;

    /** チャート移動のため価格履歴を取得中の場合true。 */
    bool navigationPending;

    /** 価格履歴取得試行回数。 */
    int navigationAttempts;

    /** 直前に描いたマーカー範囲の先頭。 */
    int markerFirst;

    /** 直前に描いたマーカー範囲の末尾。 */
    int markerLast;

    /** 移動・読込状態の説明。 */
    string message;

    /** 初期化完了状態。 */
    bool initialized;

    /** 起動前の自動スクロール設定。 */
    bool originalAutoScroll;

    /** 閲覧エラーのロガー。 */
    Logger logger;

    /**
     * 再読込時に保存先を解決し直し、詳細も同じDBから取得する。
     */
    bool loadYearIndex() {
        DatabaseYearSearch search;
        search.initialize(this.firstYear, this.startTime, this.endTime, this.runFilter,
            this.selectedYear, TimeCurrent());
        this.database.close();
        bool opened = false;
        for (int year = search.next(); year >= 0; year = search.next()) {
            string path = DatabaseYear::path(this.fileName, year);
            if (this.firstYear > 0 && !DatabaseYear::exists(path, this.common)) {
                continue;
            }

            if (!this.database.openReader(path, this.common)
                    || !this.database.loadIndex(this.symbolName, this.runFilter, this.startTime,
                        this.endTime, this.appliedOnly, this.items, this.selectedRun, this.sourceFilter)) {
                return false;
            }

            opened = true;
            this.selectedYear = year;
            if (ArraySize(this.items) > 0) {
                break;
            }
        }

        return opened;
    }

    /**
     * 一件だけ読み込み、失敗時は以前の比較値を表示しない。
     */
    void select(const int fromIndex, const bool fromNavigate) {
        if (fromIndex < 0 || fromIndex >= ArraySize(this.items)) {
            return;
        }

        this.selected = fromIndex;
        this.corrected = true;
        this.recordReady = this.database.load(this.items[fromIndex].id, this.record);
        this.message = "";
        if (!this.recordReady) {
            this.message = "記録を復元できません。未知の保存版またはデータ不完全です。";
            this.logger.error(__FUNCTION__, this.message + " id=" + IntegerToString(this.items[fromIndex].id));
        }
        this.navigationPending = fromNavigate;
        this.navigationAttempts = 0;
        if (fromNavigate) {
            this.navigate();
        }
        this.showRecord();
        this.chartDirty = true;
    }

    /**
     * 保存時の値に履歴用操作だけを付加し、ENTRY未評価と不成立を区別する。
     */
    void showRecord() {
        if (this.panel == NULL) {
            return;
        }

        ElliotPanelData data;
        if (this.recordReady && this.record.state == ElliotCorrectionState::APPLIED) {
            data = this.record.original;
            data.title = "補正検証：元（判定時）";
            data.alternateLabel = "補正後へ";
            if (this.corrected) {
                data = this.record.corrected;
                data.title = "補正検証：補正後（判定時）";
                data.alternateLabel = "元へ";
            }
        } else {
            data.title = "補正検証：状態";
            data.status = this.message;
            if (this.recordReady) {
                data.status = this.record.reason + "（前後の波動情報は保存対象外）";
            }
        }
        data.symbolName = this.symbolName;
        data.allowLive = false;
        data.canPrevious = this.selected > 0;
        data.canNext = this.selected >= 0 && this.selected + 1 < ArraySize(this.items);
        data.savedAlertId = 0;
        data.savedTime = 0;
        if (this.selected >= 0) {
            data.savedTime = this.items[this.selected].barTime;
        }
        data.metadata = "Run " + IntegerToString(this.selectedRun) + " / "
            + IntegerToString(this.selected + 1) + "/" + IntegerToString(ArraySize(this.items));
        if (this.recordReady) {
            data.headerTime = TimeToString(this.record.analysisTime, TIME_DATE | TIME_SECONDS) + " SRV";
            data.metadata += " / ID " + IntegerToString(this.record.id) + " / " + this.record.state;
            string entry = "未評価";
            if (this.record.isEntryEvaluated) {
                entry = "不成立";
                if (this.record.isEntry) {
                    entry = "成立";
                }
            }
            data.metadata += " / ENTRY " + entry + " / Alert=" + IntegerToString((int)this.record.isAlert)
                + " / Judge=" + IntegerToString((int)this.record.isJudge);
            if (this.record.entryResult == ElliotEntryReason::OBSERVATION_ONLY) {
                data.metadata = "Run " + IntegerToString(this.selectedRun) + " / ID " + IntegerToString(this.record.id)
                    + " / " + this.record.state + " / 観測専用：Judge・Alert・ENTRY 未判定";
            }
            data.hint = "保存値：" + this.record.reason + " / ENTRY " + entry;
            if (this.record.entryResult != "" && this.record.entryResult != ElliotEntryReason::OBSERVATION_ONLY) {
                data.hint += " / " + this.record.entryResult;
            }
        }
        if (this.selectedYear > 0) {
            data.metadata = IntegerToString(this.selectedYear) + " / " + data.metadata;
        }

        this.panel.showSaved(data);
    }

    /**
     * 前後移動時に対象足へ移動する。価格履歴不足でも保存パネルは閲覧できる。
     */
    void navigate() {
        if (this.selected < 0) {
            this.navigationPending = false;
            return;
        }

        datetime time = this.items[this.selected].barTime;
        int shift = iBarShift(this.symbolName, this.chartTimeFrame, time, false);
        datetime found = 0;
        if (shift >= 0) {
            found = iTime(this.symbolName, this.chartTimeFrame, shift);
        }
        if (found <= 0 || time < found || time >= found + PeriodSeconds(this.chartTimeFrame)) {
            MqlRates rates[];
            CopyRates(this.symbolName, this.chartTimeFrame, time, 1, rates);
            this.navigationAttempts++;
            this.navigationPending = this.navigationAttempts < 15;
            this.message = "価格履歴を準備中。保存パネルは閲覧できます。";
            if (!this.navigationPending) {
                this.message = "価格履歴不足。履歴取得後に「位置へ」を押してください。";
            }
            this.chartDirty = true;
            return;
        }

        int totalBars = Bars(this.symbolName, this.chartTimeFrame);
        int visible = (int)ChartGetInteger(this.chartId, CHART_WIDTH_IN_BARS);
        int first = MathMin(totalBars - 1, shift + (int)(visible * 0.6));
        bool moved = totalBars > 0 && visible > 0
            && ChartSetInteger(this.chartId, CHART_AUTOSCROLL, false)
            && ChartNavigate(this.chartId, CHART_BEGIN, totalBars - 1 - first);
        this.navigationPending = false;
        if (this.recordReady) {
            this.message = "";
            if (!moved) {
                this.message = "対象足への移動に失敗しました。「位置へ」で再試行できます。";
            }
        }
        this.chartDirty = true;
    }

    /**
     * 指定時刻以降の最初の索引を二分探索する。
     */
    int lowerBound(const datetime fromTime) {
        int first = 0;
        int last = ArraySize(this.items);
        while (first < last) {
            int middle = first + (last - first) / 2;
            if (this.items[middle].barTime < fromTime) {
                first = middle + 1;
            } else {
                last = middle;
            }
        }

        return first;
    }

    /**
     * Run再読込時に前回のマーカーを削除する。
     */
    void invalidateMarkers() {
        ObjectsDeleteAll(this.chartId, this.prefix + "Marker-");
        this.markerFirst = -1;
        this.markerLast = -1;
        this.chartDirty = true;
    }

    /**
     * 画面内の記録をクリック可能な縦線で示す。密集時は先頭800件まで描く。
     */
    void drawMarkers() {
        int visibleFirst = (int)ChartGetInteger(this.chartId, CHART_FIRST_VISIBLE_BAR);
        int visibleCount = (int)ChartGetInteger(this.chartId, CHART_WIDTH_IN_BARS);
        datetime start = iTime(this.symbolName, this.chartTimeFrame, visibleFirst);
        datetime end = iTime(this.symbolName, this.chartTimeFrame, MathMax(0, visibleFirst - visibleCount))
            + PeriodSeconds(this.chartTimeFrame);
        int first = this.lowerBound(start);
        int last = MathMin(this.lowerBound(end), first + 800);
        if (start <= 0 || end <= start) {
            first = 0;
            last = 0;
        }
        if (first == this.markerFirst && last == this.markerLast) {
            return;
        }

        ObjectsDeleteAll(this.chartId, this.prefix + "Marker-");
        this.markerFirst = first;
        this.markerLast = last;
        for (int i = first; i < last; i++) {
            string name = this.prefix + "Marker-" + IntegerToString(i);
            if (!ObjectCreate(this.chartId, name, OBJ_VLINE, 0, this.items[i].barTime, 0.0)) {
                continue;
            }
            color markerColor = clrDimGray;
            if (this.items[i].applied) {
                markerColor = clrDarkGoldenrod;
            }
            ObjectSetInteger(this.chartId, name, OBJPROP_COLOR, markerColor);
            ObjectSetInteger(this.chartId, name, OBJPROP_STYLE, STYLE_DOT);
            ObjectSetInteger(this.chartId, name, OBJPROP_BACK, true);
            ObjectSetInteger(this.chartId, name, OBJPROP_SELECTABLE, false);
            ObjectSetInteger(this.chartId, name, OBJPROP_HIDDEN, true);
            ObjectSetInteger(this.chartId, name, OBJPROP_ZORDER, 1);
            ObjectSetString(this.chartId, name, OBJPROP_TOOLTIP, "補正検証 ID " + IntegerToString(this.items[i].id)
                + " / " + TimeToString(this.items[i].barTime, TIME_DATE | TIME_SECONDS) + " SRV\nクリックして保存時の情報を表示");
        }
    }

    /**
     * 閉じたパネルを再表示できる移動・再読込ボタンと状態を左下に置く。
     */
    void drawControls() {
        string names[] = {"Reload", "Locate"};
        string labels[] = {"再読込", "位置へ"};
        for (int i = 0; i < 2; i++) {
            string name = this.prefix + names[i];
            if (ObjectFind(this.chartId, name) < 0) {
                ObjectCreate(this.chartId, name, OBJ_BUTTON, 0, 0, 0);
            }
            ObjectSetInteger(this.chartId, name, OBJPROP_CORNER, CORNER_LEFT_LOWER);
            ObjectSetInteger(this.chartId, name, OBJPROP_XDISTANCE, 8 + 80 * i);
            ObjectSetInteger(this.chartId, name, OBJPROP_YDISTANCE, 26);
            ObjectSetInteger(this.chartId, name, OBJPROP_XSIZE, 74);
            ObjectSetInteger(this.chartId, name, OBJPROP_YSIZE, 22);
            ObjectSetInteger(this.chartId, name, OBJPROP_COLOR, clrWhite);
            ObjectSetInteger(this.chartId, name, OBJPROP_BGCOLOR, clrDimGray);
            ObjectSetInteger(this.chartId, name, OBJPROP_FONTSIZE, 9);
            ObjectSetInteger(this.chartId, name, OBJPROP_ZORDER, 100);
            ObjectSetInteger(this.chartId, name, OBJPROP_HIDDEN, true);
            ObjectSetString(this.chartId, name, OBJPROP_FONT, "MS Gothic");
            ObjectSetString(this.chartId, name, OBJPROP_TEXT, labels[i]);
        }

        string statusName = this.prefix + "Status";
        if (ObjectFind(this.chartId, statusName) < 0) {
            ObjectCreate(this.chartId, statusName, OBJ_LABEL, 0, 0, 0);
        }
        ObjectSetInteger(this.chartId, statusName, OBJPROP_CORNER, CORNER_LEFT_LOWER);
        ObjectSetInteger(this.chartId, statusName, OBJPROP_ANCHOR, ANCHOR_LEFT_LOWER);
        ObjectSetInteger(this.chartId, statusName, OBJPROP_XDISTANCE, 174);
        ObjectSetInteger(this.chartId, statusName, OBJPROP_YDISTANCE, 8);
        ObjectSetInteger(this.chartId, statusName, OBJPROP_COLOR, clrSilver);
        ObjectSetInteger(this.chartId, statusName, OBJPROP_FONTSIZE, 9);
        ObjectSetInteger(this.chartId, statusName, OBJPROP_HIDDEN, true);
        ObjectSetString(this.chartId, statusName, OBJPROP_FONT, "MS Gothic");

        string sourceLabel = "すべて";
        if (this.sourceFilter == ELLIOT_CORRECTION_SOURCE_JUDGMENT) {
            sourceLabel = "売買判定";
        } else if (this.sourceFilter == ELLIOT_CORRECTION_SOURCE_OBSERVATION) {
            sourceLabel = "観測専用";
        }

        string status = "補正検証 [" + sourceLabel + "] Run " + IntegerToString(this.selectedRun) + " / "
            + IntegerToString(this.selected + 1) + "/" + IntegerToString(ArraySize(this.items));
        if (this.message != "") {
            status += " / " + this.message;
        }
        ObjectSetString(this.chartId, statusName, OBJPROP_TEXT, status);
        ObjectSetString(this.chartId, statusName, OBJPROP_TOOLTIP,
            "保存値を表示。金色の縦線は補正成功、灰色は状態のみ。\n画面内マーカーは先頭800件まで。全件は波動パネルの前・次で移動できます。");
    }
};

#endif // MSTNG_CORRECTION_HISTORY_CONTROLLER_MQH
