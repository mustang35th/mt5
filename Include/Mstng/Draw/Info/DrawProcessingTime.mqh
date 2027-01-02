//+------------------------------------------------------------------+
//|                                           DrawProcessingTime.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DRAW_PROCESSING_TIME_MQH
#define MSTNG_DRAW_PROCESSING_TIME_MQH

#include <Mstng\Common\DrawSyncTiming.mqh>
#include <Mstng\Common\DrawWorkload.mqh>
#include <Mstng\Common\ProcessingTimeStats.mqh>
#include <Mstng\Constant\Constant.mqh>
#include <Mstng\Draw\Cache\DrawAuditBudget.mqh>
#include <Mstng\Draw\Cache\DrawLayerOrder.mqh>
#include <Mstng\Draw\Info\DrawLabelCheckSchedule.mqh>
#include <Mstng\Draw\Info\DrawZigZagElliotInfoLayout.mqh>
#include <Mstng\Util\Util.mqh>

/**
 * ZigZagElliotの時計の下へ更新処理の集計を表示し、各処理の詳細を説明文へまとめる。
 * オブジェクトを再利用し、文字・説明・色の変更だけを反映する。
 */
class DrawProcessingTime {
public:
    /**
     * 描画状態を初期化する。
     */
    DrawProcessingTime() {
        this.initialized = false;
        this.updateBatchDepth = 0;
        this.displayUpdatePending = false;
        this.positionX = 0;
        this.fontFace = "MS Gothic";
        this.labelCheckThrottled = !Util::isStrategyTester();
        this.resetLabelCache();
        this.resetMetricCache();
    }

    /**
     * 所有する表示オブジェクトを解放する。
     */
    ~DrawProcessingTime() {
        this.clear();
    }

    /**
     * 時計と同じX座標・フォントで集計欄を作成する。
     *
     * @param fromX チャート右端から時計表示の左端までの距離
     * @param fromFont 時計表示のフォント
     * @return 全ラベルの作成要求に成功した場合true
     */
    bool initialize(int fromX, string fromFont) {
        this.positionX = fromX;
        this.fontFace = fromFont;
        this.initialized = true;
        this.updateBatchDepth = 0;
        this.displayUpdatePending = true;
        this.resetLabelCache();
        this.resetMetricCache();

        // 以前の表示形式で作成された補助処理の行を削除する。
        for (int i = 2; i < 5; i++) {
            ObjectDelete(0, this.getObjectName(i));
        }

        return this.flushDisplay();
    }

    /**
     * 計測値やツールチップを保持したまま、見出しと集計行の座標を更新する。
     */
    void reposition(const int fromX) {
        if (!this.initialized || this.positionX == fromX) {
            return;
        }

        this.positionX = fromX;
        this.resetLabelCache();
        this.displayUpdatePending = true;
        this.flushDisplay();
    }

    /**
     * 指定した処理の集計を保持し、まとめ更新中は描画を終了時まで保留する。
     * 手動で削除されたラベルは、次の定期確認を伴う更新時に再作成する。
     * 通常チャートでは、丸め後の表示文字・色・説明が同じ場合は反映を追加しない。
     *
     * @param fromIndex 集計対象の処理
     * @param fromStats 表示する処理時間と実行状態
     * @return 集計の保持と、必要な描画要求に成功した場合true
     */
    bool updateRow(const ProcessingTimeMetric fromIndex, ProcessingTimeStats &fromStats) {
        if (!this.initialized || fromIndex < 0 || fromIndex >= processingMetricCount) {
            return false;
        }

        // 画面に表示する更新処理だけ、桁幅をそろえた行と文字色を用意する。
        if (fromIndex == processingAnalysis) {
            this.updateAnalysisText(fromIndex, fromStats);
        }

        string tooltip = this.getTooltip(fromIndex, fromStats);
        if (this.metricTooltips[fromIndex] != tooltip) {
            this.metricTooltips[fromIndex] = tooltip;
            this.displayTooltip = "";
            this.displayUpdatePending = true;
        }

        // テスターは計測更新ごとの存在確認と、削除後の即時復元を維持する。
        if (!this.labelCheckThrottled) {
            this.displayUpdatePending = true;
        }

        return this.flushDisplay();
    }

    /**
     * 処理時間ラベルの描画を、対応する終了呼び出しまで保留する。
     */
    void beginUpdateBatch() {
        if (this.initialized) {
            this.updateBatchDepth++;
        }
    }

    /**
     * 最外側のまとめ更新を終え、保留中の表示を一度だけ反映する。
     * 前回の描画が失敗している場合は、新しい計測がなくても再試行する。
     *
     * @return 保留中、更新不要、または描画要求に成功した場合true
     */
    bool endUpdateBatch(const bool fromDeferLabels = false) {
        if (this.updateBatchDepth > 0) {
            this.updateBatchDepth--;
        }

        // 通常チャートのティックでは集計を保持し、次の通常タイマーで反映する。
        if (fromDeferLabels && this.labelCheckThrottled) {
            return true;
        }

        return this.flushDisplay();
    }

    /**
     * 削除通知のあった処理時間ラベルを次の表示更新ですぐに確認する。
     */
    void noticeDeletion(const string fromName) {
        if (!this.initialized || StringFind(fromName, Constant::PREFIX_FIXED + "ZigZagElliotProcessingTime") != 0) {
            return;
        }

        for (int i = 0; i < 2; i++) {
            if (fromName == this.getObjectName(i)) {
                this.labelReady[i] = false;
                this.displayUpdatePending = true;
                return;
            }
        }
    }

    /**
     * 所有する集計ラベルだけを削除する。
     */
    void clear() {
        for (int i = 0; i < 5; i++) {
            ObjectDelete(0, this.getObjectName(i));
        }

        this.initialized = false;
        this.updateBatchDepth = 0;
        this.displayUpdatePending = false;
        this.resetLabelCache();
        this.resetMetricCache();
    }

private:
    /** 処理時間ラベルの定期確認の延期状態。 */
    DrawLabelCheckSchedule checkSchedule;

    /** 時計の位置とフォントが設定済みの場合true。 */
    bool initialized;

    /** 描画を保留するまとめ更新の階層。0の場合は即時反映する。 */
    int updateBatchDepth;

    /** 未反映の集計、または再試行が必要な描画がある場合true。 */
    bool displayUpdatePending;

    /** チャート右端から時計と共通の左端までの距離。 */
    int positionX;

    /** 等幅表示に使用するフォント。 */
    string fontFace;

    /** 各ラベルの全設定要求が成功済みの場合true。0はヘッダー、1は更新処理。 */
    bool labelReady[2];

    /** 通常チャートで存在確認を5秒ごとに間引く場合true。 */
    bool labelCheckThrottled;

    /** 各ラベルの存在を最後に確認した単調増加ミリ秒。 */
    ulong lastLabelCheckTicks[2];

    /** 処理時間行の連続確認成功回数。再作成や失敗時に解除する。 */
    int stableRowChecks;

    /** 最後に反映した表示文字。 */
    string labelTexts[2];

    /** 最後に反映した説明文字。 */
    string labelTooltips[2];

    /** 最後に反映した文字色。 */
    color labelColors[2];

    /** 画面に表示する更新処理行の最新の文字。 */
    string updateText;

    /** 各処理の数値と失敗状態を1行にまとめた説明文字。 */
    string metricTooltips[processingMetricCount];

    /** 見出しと数値行で共有する説明文。計測行の変更時に破棄する。 */
    string displayTooltip;

    /** 画面に残す更新処理行の文字色。 */
    color updateTextColor;

    /**
     * ラベルの設定履歴を無効にする。
     */
    void resetLabelCache() {
        this.stableRowChecks = 0;
        for (int i = 0; i < 2; i++) {
            this.labelReady[i] = false;
            this.lastLabelCheckTicks[i] = 0;
            this.labelTexts[i] = "";
            this.labelTooltips[i] = "";
            this.labelColors[i] = clrNONE;
        }
    }

    /**
     * 各処理の集計表示を未計測へ戻す。
     */
    void resetMetricCache() {
        this.displayTooltip = "";
        ProcessingTimeStats emptyStats;
        for (int i = 0; i < processingMetricCount; i++) {
            this.metricTooltips[i] = this.getTooltip((ProcessingTimeMetric)i, emptyStats);
        }

        this.updateText = StringFormat("%s %7s %7s %7s", this.getRowLabel(processingAnalysis), "--", "--", "--");
        this.updateTextColor = clrSilver;
    }

    /**
     * まとめ更新の外側で、保留しているラベル表示を反映する。
     * 描画要求の失敗時は保留状態を残し、次回の反映で再試行する。
     * 通常チャートでは表示変更がなくても、期限に達したラベルの存在を確認する。
     *
     * @return 保留中、更新不要、または描画要求に成功した場合true
     */
    bool flushDisplay() {
        if (!this.initialized) {
            return false;
        }

        if (this.updateBatchDepth > 0) {
            return true;
        }

        if (!this.displayUpdatePending && !this.labelCheckThrottled) {
            return true;
        }

        ulong currentTick = GetTickCount64();
        bool checkHeader = this.shouldCheckLabel(0, currentTick);
        bool checkRow = this.shouldCheckLabel(1, currentTick);
        if (checkHeader && checkRow && this.labelCheckThrottled && this.labelReady[0] && this.labelReady[1]) {
            // 同時に期限を迎えた場合は最終確認が古い方を優先し、未確認の方は次回に回す。
            checkHeader = this.lastLabelCheckTicks[0] <= this.lastLabelCheckTicks[1];
            checkRow = !checkHeader;
        }
        if (!this.displayUpdatePending && !checkHeader && !checkRow) {
            return true;
        }

        bool isSucceeded = this.updateDisplay(currentTick, checkHeader, checkRow);
        this.displayUpdatePending = !isSucceeded;

        return isSucceeded;
    }

    /**
     * 更新処理の1行を表示し、見出しと数値の両方へ全処理の説明文を設定する。
     *
     * @return 更新要求に成功した場合true
     */
    bool updateDisplay(ulong fromCurrentTick, bool fromCheckHeader, bool fromCheckRow) {
        if (this.displayTooltip == "") {
            // 標準ツールチップの後半が省略されないよう、画面にない処理を先頭へ短くまとめる。
            this.displayTooltip = "直近/平均/最大(ms・直近20回)";
            for (int i = processingEma200; i < processingMetricCount; i++) {
                this.displayTooltip += "\n" + this.metricTooltips[i];
            }

            this.displayTooltip += "\n" + this.metricTooltips[processingAnalysis];
        }

        bool headerSucceeded = this.updateLabel(0, "処理時間(ms)  直近    平均    最大",
            this.displayTooltip, clrSilver, fromCurrentTick, fromCheckHeader);
        bool rowSucceeded = this.updateLabel(1, this.updateText, this.displayTooltip,
            this.updateTextColor, fromCurrentTick, fromCheckRow);

        return headerSucceeded && rowSucceeded;
    }

    /**
     * 表示対象の分析時間を整形し、値または色が変わった場合だけ更新を予約する。
     */
    void updateAnalysisText(const ProcessingTimeMetric fromIndex, ProcessingTimeStats &fromStats) {
        string text = StringFormat("%s %7s %7s %7s", this.getRowLabel(fromIndex), "--", "--", "--");
        color textColor = clrSilver;

        if (fromStats.getCount() > 0) {
            text = StringFormat(
                "%s %7.1f %7.1f %7.1f",
                this.getRowLabel(fromIndex),
                fromStats.getLatestMilliseconds(),
                fromStats.getAverageMilliseconds(),
                fromStats.getMaximumMilliseconds()
            );
            textColor = clrWhite;
        }

        if (fromStats.getLastAttemptTime() > 0 && !fromStats.isLastSucceeded()) {
            text += " " + fromStats.getState();
            textColor = clrOrange;
        }

        if (this.updateText != text || this.updateTextColor != textColor) {
            this.updateText = text;
            this.updateTextColor = textColor;
            this.displayUpdatePending = true;
        }
    }

    /**
     * 表示する行名を半角10文字相当の幅で返す。
     *
     * @param fromIndex 処理の行番号
     * @return 表示する行名
     */
    string getRowLabel(const ProcessingTimeMetric fromIndex) {
        switch (fromIndex) {
            case processingAnalysis:
                return "更新処理  ";
            case processingEma200:
                return "EMA200    ";
            case processingGmma:
                return "GMMA      ";
            case processingJapanTime:
                return "日本時間軸";
        }

        return "";
    }

    /**
     * 計測値と失敗状態を、桁合わせの空白を含まない1行へまとめる。
     *
     * @param fromIndex 処理の行番号
     * @param fromStats 処理時間と実行状態
     * @return マウスを重ねた際に表示する説明
     */
    string getTooltip(const ProcessingTimeMetric fromIndex, ProcessingTimeStats &fromStats) {
        string rowLabel = this.getRowLabel(fromIndex);
        StringTrimRight(rowLabel);
        string text = rowLabel + " --/--/--";
        if (fromStats.getCount() > 0) {
            text = StringFormat(
                "%s %.1f/%.1f/%.1f",
                rowLabel,
                fromStats.getLatestMilliseconds(),
                fromStats.getAverageMilliseconds(),
                fromStats.getMaximumMilliseconds()
            );
        }

        if (fromStats.getLastAttemptTime() > 0 && !fromStats.isLastSucceeded()) {
            text += " " + fromStats.getState();
        }

        return text;
    }

    /**
     * ラベル固有の名前を返す。
     *
     * @param fromIndex ヘッダー0・更新処理1・旧補助行2から4
     * @return 通常の全体描画で削除されないオブジェクト名
     */
    string getObjectName(int fromIndex) {
        return Constant::PREFIX_FIXED + "ZigZagElliotProcessingTime" + IntegerToString(fromIndex);
    }

    /**
     * ラベルの存在を確認する必要があるか判定する。
     * 初回・設定失敗後・時刻逆行時は、定期確認の期限を待たない。
     *
     * @param fromIndex ヘッダー0・更新処理1
     * @param fromCurrentTick 今回の単調増加ミリ秒
     * @return 存在確認が必要な場合true
     */
    bool shouldCheckLabel(int fromIndex, ulong fromCurrentTick) {
        ulong interval = 15000;
        if (fromIndex == 0) {
            interval = DrawLabelCheckSchedule::fixedInterval(interval);
        } else if (this.stableRowChecks >= 2) {
            interval = DrawLabelCheckSchedule::valueInterval(interval);
        }

        if (!this.labelCheckThrottled || this.checkSchedule.due(fromCurrentTick,
                this.lastLabelCheckTicks[fromIndex], this.labelReady[fromIndex], true, true, interval)) {
            return true;
        }

        DrawWorkload::recordTimerLabelSkip();

        return false;
    }

    /**
     * ラベルを再利用し、固定属性は初期設定時だけ反映する。
     * 途中で設定要求が失敗した場合は、次回に全属性を反映し直す。
     * 通常チャートの作成済みラベルは5秒ごとに存在を確認する。
     *
     * @param fromIndex ヘッダー0・更新処理1
     * @param fromText 表示文字
     * @param fromTooltip 説明文字
     * @param fromColor 文字色
     * @param fromCurrentTick 見出しと数値行に共通の確認時刻
     * @param fromCheckExistence 存在確認の対象ならtrue
     * @return 全設定要求に成功した場合true
     */
    bool updateLabel(int fromIndex, string fromText, string fromTooltip, color fromColor,
            ulong fromCurrentTick, bool fromCheckExistence) {
        bool periodic = this.labelCheckThrottled && this.labelReady[fromIndex];
        if (fromIndex == 1 && (!periodic || fromCurrentTick < this.lastLabelCheckTicks[fromIndex])) {
            this.stableRowChecks = 0;
        }

        fromCheckExistence = fromCheckExistence && this.checkSchedule.begin(fromCurrentTick,
            periodic, this.lastLabelCheckTicks[fromIndex]);
        if (!fromCheckExistence && this.labelTexts[fromIndex] == fromText && this.labelTooltips[fromIndex] == fromTooltip
                && this.labelColors[fromIndex] == fromColor) {
            return true;
        }

        string objectName = this.getObjectName(fromIndex);
        if (fromCheckExistence && !this.ensureLabel(fromIndex, objectName, periodic)) {
            return false;
        }

        // 途中で失敗した場合、次回は固定属性から再設定する。
        bool initializeProperties = !this.labelReady[fromIndex];
        this.labelReady[fromIndex] = false;
        if (initializeProperties && !this.initializeLabel(fromIndex, objectName)) {
            return false;
        }

        if (!this.applyLabelContent(fromIndex, objectName, fromText, fromTooltip, fromColor, initializeProperties)) {
            return false;
        }

        this.labelTexts[fromIndex] = fromText;
        this.labelTooltips[fromIndex] = fromTooltip;
        this.labelColors[fromIndex] = fromColor;
        this.labelReady[fromIndex] = true;
        if (fromIndex == 1 && fromCheckExistence) {
            if (initializeProperties) {
                this.stableRowChecks = 0;
            } else if (this.stableRowChecks < 2) {
                this.stableRowChecks++;
            }
        }

        return true;
    }

    /**
     * 存在確認に失敗したラベルを再生成し、前面の復元を予約する。
     */
    bool ensureLabel(const int fromIndex, const string fromName, const bool fromPeriodic) {
        if (DrawAuditBudget::find(0, fromName, fromPeriodic) >= 0) {
            return true;
        }

        this.labelReady[fromIndex] = false;
        DrawLayerOrder::invalidate(frontTiming);

        return ObjectCreate(0, fromName, OBJ_LABEL, 0, 0, 0);
    }

    /**
     * ラベル作成時・再試行時の位置と固定属性を設定する。
     */
    bool initializeLabel(const int fromIndex, const string fromName) {
        if (!ObjectSetInteger(0, fromName, OBJPROP_CORNER, CORNER_RIGHT_UPPER)
                || !ObjectSetInteger(0, fromName, OBJPROP_ANCHOR, ANCHOR_LEFT_UPPER)
                || !ObjectSetInteger(0, fromName, OBJPROP_XDISTANCE, this.positionX)
                || !ObjectSetInteger(0, fromName, OBJPROP_YDISTANCE,
                    DrawZigZagElliotInfoLayout::getProcessingTop() + fromIndex * 16)
                || !ObjectSetString(0, fromName, OBJPROP_FONT, this.fontFace)
                || !ObjectSetInteger(0, fromName, OBJPROP_FONTSIZE, 10)
                || !ObjectSetInteger(0, fromName, OBJPROP_BACK, false)
                || !ObjectSetInteger(0, fromName, OBJPROP_SELECTABLE, false)
                || !ObjectSetInteger(0, fromName, OBJPROP_SELECTED, false)
                || !ObjectSetInteger(0, fromName, OBJPROP_HIDDEN, true)) {
            return false;
        }

        return true;
    }

    /**
     * 表示文字列、説明、色の差分を反映する。
     */
    bool applyLabelContent(const int fromIndex, const string fromName, const string fromText,
            const string fromTooltip, const color fromColor, const bool fromInitialize) {
        if (fromInitialize || this.labelTexts[fromIndex] != fromText) {
            if (!ObjectSetString(0, fromName, OBJPROP_TEXT, fromText)) {
                return false;
            }
        }

        if (fromInitialize || this.labelTooltips[fromIndex] != fromTooltip) {
            if (!ObjectSetString(0, fromName, OBJPROP_TOOLTIP, fromTooltip)) {
                return false;
            }
        }

        if (fromInitialize || this.labelColors[fromIndex] != fromColor) {
            if (!ObjectSetInteger(0, fromName, OBJPROP_COLOR, fromColor)) {
                return false;
            }
        }

        return true;
    }
};

#endif
