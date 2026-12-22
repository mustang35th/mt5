//+------------------------------------------------------------------+
//|                                 DrawZigZagElliotAlertMarkers.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DRAW_ZIGZAG_ELLIOT_ALERT_MARKERS_MQH
#define MSTNG_DRAW_ZIGZAG_ELLIOT_ALERT_MARKERS_MQH

#include <Mstng\Common\AlertDisplayTiming.mqh>
#include <Mstng\Common\DrawSyncTiming.mqh>
#include <Mstng\Draw\Alert\DrawZigZagElliotEntryLines.mqh>
#include <Mstng\Draw\Alert\ElliotAlertObjectName.mqh>
#include <Mstng\Draw\Cache\DrawChartObjectRegistry.mqh>
#include <Mstng\Draw\Cache\DrawChartViewCache.mqh>
#include <Mstng\Indicator\ZigZagElliotAlertHistory\ZigZagElliotAlertHistoryData.mqh>

/**
 * 通常ラベルへ設定したツールチップの所有情報。
 */
struct ZigZagElliotAlertTooltipOverride {
    string objectName;

    string originalTooltip;

    string appliedTooltip;

    /** 今回最後に要求された保存ツールチップ。 */
    string requestedTooltip;

    /** 今回の描画で通常ラベルの代わりに使用した場合true。 */
    bool used;
};

/**
 * 1回の描画中に同一足の通常ラベルを繰り返し読み取らないための照合結果。
 */
struct ElliotLiveLabelCheck {
    /** 最後に照合した通常ラベル名。 */
    string name;

    /** 取得した表示文字列。 */
    string text;

    /** 取得した文字色。 */
    long textColor;

    /** 通常ラベルが存在する場合true。 */
    bool found;
};

/**
 * 保存ラベルを表示領域に配置する。全件の保存座標は変更せず、リサイズ時に再配置する。
 */
class DrawZigZagElliotAlertMarkers {
public:
    /**
     * 通常アラートとDBアラートで共通のツールチップを生成する。
     *
     * @param fromMarker 判定時点の採用分析の概要。
     * @return 表示文字数へ収めたツールチップ。
     */
    string formatTooltip(const ZigZagElliotAlertHistoryMarker &fromMarker) {
        return this.tooltip(fromMarker);
    }

    /**
     * この履歴インスタンスの接頭辞を保持する。
     */
    DrawZigZagElliotAlertMarkers(const long fromChartId, const string fromPrefix) : objects(true), entryObjects(true) {
        this.chartId = fromChartId;
        this.prefix = fromPrefix;
        this.missingPrefix = "";
        this.missingSince = 0;
        this.layoutReady = false;
        this.createdMarkers = false;
        this.entrySourceCount = -1;
    }

    /**
     * 一覧ラベル・引出線・DBのENTRY縦線を削除し、通常ラベルのツールチップを戻す。
     */
    void clear() {
        this.missingPrefix = "";
        this.layoutReady = false;
        this.createdMarkers = false;
        ArrayFree(this.labelPoints);
        this.entrySourceCount = -1;
        ArrayFree(this.entryCandidates);
        ArrayFree(this.entryDrawn);
        this.objects.clear();
        this.entryObjects.clear();
        for (int i = 0; i < ArraySize(this.tooltipOverrides); i++) {
            this.tooltipOverrides[i].used = false;
        }

        this.finishTooltipOverrides();
        ObjectsDeleteAll(this.chartId, this.prefix + ElliotAlertObjectName::MARKER);
        ObjectsDeleteAll(this.chartId, this.prefix + ElliotAlertObjectName::LINK);
        DrawZigZagElliotEntryLines::clear(this.chartId, this.prefix + ElliotAlertObjectName::ENTRY);
    }

    /**
     * 保存済みENTRY縦線だけを再配置する。文字の表示可否や価格座標には依存しない。
     *
     * @param fromMarkers DBから取得した発生足・判定日時・方向。
     * @param fromKnownTime 表示してよい判定時刻の上限。0は制限なし。
     * @param fromEnabled 縦線を表示する場合true。
     * @param fromSameMarkers 保存配列の内容・順序が前回から変わっていない場合true。
     */
    void drawEntryLines(const ZigZagElliotAlertHistoryMarker &fromMarkers[],
            const datetime fromKnownTime, const bool fromEnabled, const bool fromSameMarkers = false) {
        string entryLinePrefix = this.prefix + ElliotAlertObjectName::ENTRY;
        this.entryObjects.begin(this.chartId);
        if (!fromSameMarkers) {
            this.entrySourceCount = -1;
        }

        if (!fromEnabled) {
            this.entryObjects.finish();

            return;
        }

        if (this.entrySourceCount != ArraySize(fromMarkers) && !this.prepareEntryCandidates(fromMarkers)) {
            return;
        }

        if (this.entryCount == 0) {
            this.entryObjects.finish();

            return;
        }

        this.entryObjects.refreshExistingObjects(true);
        ArrayInitialize(this.entryDrawn, false);
        MarketContext marketContext(ChartSymbol(this.chartId), (ENUM_TIMEFRAMES)ChartPeriod(this.chartId));
        for (int j = 0; j < this.entryCount; j++) {
            int i = this.entryCandidates[j][0];
            int keyIndex = this.entryCandidates[j][1];
            if (this.entryDrawn[keyIndex] || (fromKnownTime > 0 && (fromMarkers[i].barTime > fromKnownTime
                    || fromMarkers[i].serverTime > fromKnownTime))) {
                continue;
            }

            // 既知時刻内で描画に成功した先頭行を採用する。失敗時は次の同一キーを試す。
            marketContext.setTimeFrame(fromMarkers[i].timeFrame);
            if (DrawZigZagElliotEntryLines::draw(marketContext, fromMarkers[i].barTime,
                fromMarkers[i].serverTime, fromMarkers[i].jstTime, fromMarkers[i].side == "BUY",
                    this.chartId, entryLinePrefix, GetPointer(this.entryObjects))) {
                this.entryDrawn[keyIndex] = true;
            }
        }

        this.entryObjects.finish();
    }

    /**
     * 同一足で遅れて成立した通常ENTRYとの重複だけを取り除く。
     */
    void removeLiveEntryDuplicates(const ENUM_TIMEFRAMES fromTimeFrame, const datetime fromBarTime) {
        DrawZigZagElliotEntryLines::removeLiveDuplicates(this.chartId,
            this.prefix + ElliotAlertObjectName::ENTRY,
            fromTimeFrame, fromBarTime, GetPointer(this.entryObjects));
    }

    /**
     * 表示範囲内の全ラベルを描画する。範囲外の記録もスクロール時に再評価する。
     *
     * @param fromExistingTextPrefix 重複を避ける通常ラベルの接頭辞。空は重複検査なし。
     * @param fromKnownTime 表示してよい判定時刻の上限。0は制限なし。
     * @param fromEntryLinesEnabled 保存済みENTRYの縦線を表示する場合true。
     * @param fromReuseObjects 既存の目印を再利用し、今回不要な目印だけを削除する場合true。
     * @param fromSameMarkers 前回と同一の保存配列を使用する場合だけtrue。
     */
    void draw(const ZigZagElliotAlertHistoryMarker &fromMarkers[],
            const string fromExistingTextPrefix = "", const datetime fromKnownTime = 0,
            const bool fromEntryLinesEnabled = false, const bool fromReuseObjects = false,
            AlertDisplayTiming *fromTiming = NULL, const bool fromSameMarkers = false) {
        if (!fromReuseObjects) {
            this.clear();
        }

        for (int i = 0; i < ArraySize(this.tooltipOverrides); i++) {
            this.tooltipOverrides[i].used = false;
        }

        AlertDisplayTiming::mark(fromTiming, alertDisplayLabels);
        this.drawEntryLines(fromMarkers, fromKnownTime, fromEntryLinesEnabled, fromSameMarkers && fromReuseObjects);
        this.createdMarkers = this.entryObjects.hasCreatedObjects();
        AlertDisplayTiming::mark(fromTiming, alertDisplayEntry);

        int chartWidth = (int)DrawChartViewCache::getInteger(this.chartId, CHART_WIDTH_IN_PIXELS);
        int chartHeight = (int)DrawChartViewCache::getInteger(this.chartId, CHART_HEIGHT_IN_PIXELS, 0);
        if (chartWidth <= 20 || chartHeight <= 40) {
            this.layoutReady = false;
            this.objects.begin(this.chartId);
            this.objects.finish();
            this.finishTooltipOverrides();
            return;
        }

        ArrayFree(this.occupied);
        this.reservePanel(this.prefix + "Wave-Panel");
        this.reservePanel(this.prefix + "Ui-Background");

        // 少数のラベルでは両端の逆変換を省く。縦線の表示範囲は変更しない。
        datetime leftTime = 0;
        datetime rightTime = 0;
        int periodSeconds = 0;
        if (fromReuseObjects && fromExistingTextPrefix != "" && fromKnownTime > 0) {
            this.prepareMissingCache(fromExistingTextPrefix, GetTickCount64());
            periodSeconds = PeriodSeconds(ChartPeriod(this.chartId));
        }

        bool filterTime = periodSeconds > 0 && ArraySize(fromMarkers) >= 4
            && this.visibleLabelTimes(chartWidth, periodSeconds, leftTime, rightTime);
        bool reusable = periodSeconds > 0 && ArrayRange(this.occupied, 0) == 0
            && ArraySize(this.tooltipOverrides) == 0;
        if (reusable && fromSameMarkers && this.layoutReady && this.layoutWidth == chartWidth
                && this.layoutHeight == chartHeight && this.canKeepLabels(fromMarkers, fromExistingTextPrefix,
                    fromKnownTime, periodSeconds, filterTime, leftTime, rightTime)) {
            return;
        }

        this.objects.begin(this.chartId);
        this.layoutWidth = chartWidth;
        this.layoutHeight = chartHeight;
        this.layoutReady = TextSetFont("MS Gothic", -200) && reusable;
        this.layoutCount = 0;
        ElliotLiveLabelCheck checkedLabel = {};
        for (int i = 0; i < ArraySize(fromMarkers); i++) {
            if (!this.isLabelTarget(fromMarkers[i], fromKnownTime, filterTime, leftTime, rightTime)) {
                continue;
            }

            if (fromExistingTextPrefix != "" && this.useLiveLabel(fromMarkers[i], fromExistingTextPrefix,
                    fromKnownTime, periodSeconds, checkedLabel)) {
                this.layoutReady = false;
                continue;
            }

            this.drawSavedLabel(fromMarkers[i], i);
        }

        this.layoutReady = this.objects.finish() && this.layoutReady;
        this.createdMarkers = this.createdMarkers || this.objects.hasCreatedObjects();
        this.finishTooltipOverrides();
    }

    /**
     * 直近の描画で保存マーカー・引出線・縦線を新しく作成した場合true。
     */
    bool hasCreatedMarkers() {
        return this.createdMarkers;
    }

private:
    /** 表示順を戻す必要がある新規作成の有無。 */
    bool createdMarkers;

    /** 通常版でリンク・重複・失敗がない表示を確定した場合true。 */
    bool layoutReady;

    /** 前回の描画幅。 */
    int layoutWidth;

    /** 前回の描画高さ。 */
    int layoutHeight;

    /** 前回表示したラベル数。 */
    int layoutCount;

    /** 表示順の保存配列添字と変換後のX・Y座標。 */
    int labelPoints[][3];

    /** 連続する画面操作で通常ラベルが見つからなかった過去足。衝突時は再検索する。 */
    datetime missingBars[61];

    /** 未検出の足に対応する通常ラベルの接頭辞。 */
    string missingPrefix;

    /** 未検出の足を再利用し始めた単調増加時刻。 */
    ulong missingSince;

    /** 目印と引出線の所有一覧。 */
    DrawChartObjectRegistry objects;

    /** 保存ENTRY縦線の所有一覧。通常線との交代・手動削除を毎回確認する。 */
    DrawChartObjectRegistry entryObjects;

    /** 候補を構築した保存配列の長さ。未構築・内容変更時は-1。 */
    int entrySourceCount;

    /** 有効な縦線候補の件数。 */
    int entryCount;

    /** 元の順序で保持した保存配列添字と重複グループの添字。 */
    int entryCandidates[][2];

    /** 今回の描画で採用済みのグループ。 */
    bool entryDrawn[];

    /** 表示先チャート。 */
    long chartId;

    /** 履歴インスタンスの接頭辞。 */
    string prefix;

    /** 配置済み領域の左・上・幅・高さ。 */
    int occupied[][4];

    /** 通常ラベルへ設定したツールチップ。 */
    ZigZagElliotAlertTooltipOverride tooltipOverrides[];

    /**
     * 再利用の照合と新規描画で共通の表示対象を選ぶ。既知時刻0は上限なし。
     */
    bool isLabelTarget(const ZigZagElliotAlertHistoryMarker &fromMarker, const datetime fromKnownTime,
            const bool fromFilter, const datetime fromLeft, const datetime fromRight) {
        if (!fromMarker.available || (fromKnownTime > 0 && (fromMarker.barTime > fromKnownTime
                || fromMarker.serverTime > fromKnownTime))) {
            return false;
        }

        return !fromFilter || (fromMarker.barTime >= fromLeft && fromMarker.barTime <= fromRight);
    }

    /**
     * 文字と色が一致する通常ラベルにだけ、保存時のツールチップを設定する。
     */
    bool useLiveLabel(const ZigZagElliotAlertHistoryMarker &fromMarker, const string fromPrefix,
            const datetime fromKnownTime, const int fromSeconds, ElliotLiveLabelCheck &fromCheck) {
        string name = fromPrefix + IntegerToString((long)fromMarker.barTime);
        if (fromCheck.name != name) {
            fromCheck.name = name;
            fromCheck.found = this.hasLiveLabel(name, fromMarker.barTime, fromKnownTime, fromSeconds);
            if (fromCheck.found) {
                fromCheck.text = DrawSyncTiming::objectString(this.chartId, name, OBJPROP_TEXT);
                fromCheck.textColor = DrawSyncTiming::objectInteger(this.chartId, name, OBJPROP_COLOR);
            }
        }

        if (!fromCheck.found || fromCheck.text != fromMarker.text || fromCheck.textColor != this.textColor(fromMarker)) {
            return false;
        }

        this.overrideTooltip(name, this.tooltip(fromMarker));

        return true;
    }

    /**
     * 保存座標を画面に投影し、ラベルと必要な引出線を描画する。
     * 画面外は正常な除外として扱い、座標取得・文字計測の失敗時は再利用しない。
     */
    void drawSavedLabel(const ZigZagElliotAlertHistoryMarker &fromMarker, const int fromIndex) {
        int pointX = 0;
        int pointY = 0;
        if (!ChartTimePriceToXY(this.chartId, 0, fromMarker.barTime, fromMarker.price, pointX, pointY)) {
            this.layoutReady = false;

            return;
        }

        if (pointX < 0 || pointX >= this.layoutWidth || pointY < 0 || pointY >= this.layoutHeight) {
            return;
        }

        uint textWidth = 0;
        uint textHeight = 0;
        if (!TextGetSize(fromMarker.text, textWidth, textHeight)) {
            this.layoutReady = false;

            return;
        }

        int width = (int)textWidth + 8;
        int height = (int)textHeight + 6;
        int textX = (int)MathMax(4, MathMin(pointX - width / 2, this.layoutWidth - width - 4));
        int initialY = (int)MathMax(4, MathMin(pointY - height / 2, this.layoutHeight - height - 4));
        int textY = this.resolveLabelY(textX, initialY, width, height);

        this.reserve(textX, textY, width, height);
        if (!this.applyLabel(fromMarker, textX, textY)) {
            return;
        }

        if (textY != initialY) {
            this.layoutReady = false;
            this.drawLink(fromMarker, textX + width / 2, textY + height / 2);
        }

        if (this.layoutReady) {
            this.rememberLabelPoint(fromIndex, pointX, pointY);
        }
    }

    /**
     * 元の位置から上下交互に空きを探す。配置できなければ元の位置を使う。
     */
    int resolveLabelY(const int textX, const int initialY, const int width, const int height) {
        int steps = this.layoutHeight / height + 1;
        for (int j = 0; j < steps * 2; j++) {
            int offset = ((j + 1) / 2) * height;
            if (j % 2 == 1) {
                offset = -offset;
            }

            int candidateY = initialY + offset;
            if (candidateY < 4 || candidateY + height > this.layoutHeight - 4) {
                continue;
            }

            if (!this.overlaps(textX, candidateY, width, height)) {
                return candidateY;
            }
        }

        return initialY;
    }

    /**
     * ラベルを確保して各属性を反映する。属性設定に失敗しても残りの属性と引出線は処理する。
     *
     * @return オブジェクトを確保できた場合true
     */
    bool applyLabel(const ZigZagElliotAlertHistoryMarker &fromMarker, const int textX, const int textY) {
        string name = this.prefix + ElliotAlertObjectName::MARKER + IntegerToString(fromMarker.alertId);
        if (!this.objects.ensure(name, OBJ_LABEL)) {
            this.layoutReady = false;

            return false;
        }

        this.layoutReady = this.objects.setInteger(name, OBJPROP_CORNER, CORNER_LEFT_UPPER) && this.layoutReady;
        this.layoutReady = this.objects.setInteger(name, OBJPROP_ANCHOR, ANCHOR_LEFT_UPPER) && this.layoutReady;
        this.layoutReady = this.objects.setInteger(name, OBJPROP_XDISTANCE, textX) && this.layoutReady;
        this.layoutReady = this.objects.setInteger(name, OBJPROP_YDISTANCE, textY) && this.layoutReady;
        this.layoutReady = this.objects.setInteger(name, OBJPROP_FONTSIZE, 20) && this.layoutReady;
        this.layoutReady = this.objects.setInteger(name, OBJPROP_COLOR, this.textColor(fromMarker)) && this.layoutReady;
        this.layoutReady = this.objects.setInteger(name, OBJPROP_SELECTABLE, false) && this.layoutReady;
        this.layoutReady = this.objects.setInteger(name, OBJPROP_HIDDEN, true) && this.layoutReady;
        this.layoutReady = this.objects.setInteger(name, OBJPROP_ZORDER, 10) && this.layoutReady;
        this.layoutReady = this.objects.setString(name, OBJPROP_FONT, "MS Gothic") && this.layoutReady;
        this.layoutReady = this.objects.setString(name, OBJPROP_TEXT, fromMarker.text) && this.layoutReady;
        this.layoutReady = this.objects.setString(name, OBJPROP_TOOLTIP, this.tooltip(fromMarker)) && this.layoutReady;

        return true;
    }

    /**
     * 引出線や重複のない再利用可能な配置だけ、保存配列の添字と投影座標を記録する。
     */
    void rememberLabelPoint(const int fromIndex, const int fromX, const int fromY) {
        if (this.layoutCount >= ArrayRange(this.labelPoints, 0)
                && ArrayResize(this.labelPoints, this.layoutCount + 1, 32) < 0) {
            this.layoutReady = false;

            return;
        }

        this.labelPoints[this.layoutCount][0] = fromIndex;
        this.labelPoints[this.layoutCount][1] = fromX;
        this.labelPoints[this.layoutCount][2] = fromY;
        this.layoutCount++;
    }

    /**
     * 保存配列が同じときに、現在の表示対象と実座標を照合する。
     * 価格軸・スクロール・既知時刻の変化、通常ラベルの出現と外部削除を反映する。
     */
    bool canKeepLabels(const ZigZagElliotAlertHistoryMarker &fromMarkers[], const string fromPrefix,
            const datetime fromKnownTime, const int fromSeconds, const bool fromFilter,
            const datetime fromLeft, const datetime fromRight) {
        int count = 0;
        for (int i = 0; i < ArraySize(fromMarkers); i++) {
            if (!this.isLabelTarget(fromMarkers[i], fromKnownTime, fromFilter, fromLeft, fromRight)) {
                continue;
            }

            datetime bar = fromMarkers[i].barTime;
            if (this.hasLiveLabel(fromPrefix + IntegerToString((long)bar), bar, fromKnownTime, fromSeconds)) {
                return false;
            }

            int pointX = 0;
            int pointY = 0;
            if (!ChartTimePriceToXY(this.chartId, 0, bar, fromMarkers[i].price, pointX, pointY)) {
                return false;
            }

            if (pointX < 0 || pointX >= this.layoutWidth || pointY < 0 || pointY >= this.layoutHeight) {
                continue;
            }

            if (count >= this.layoutCount || this.labelPoints[count][0] != i
                    || this.labelPoints[count][1] != pointX || this.labelPoints[count][2] != pointY) {
                return false;
            }

            count++;
        }

        return count == this.layoutCount && !this.objects.refreshExistingObjects();
    }

    /**
     * 時間足・方向・足時刻が同じENTRYをまとめ、元の順序で候補を保持する。
     * 表示時刻や通常線の有無、オブジェクトの削除は描画ごとに判定する。
     */
    bool prepareEntryCandidates(const ZigZagElliotAlertHistoryMarker &fromMarkers[]) {
        this.entrySourceCount = -1;
        int count = ArraySize(fromMarkers);
        long entryKeys[];
        if (ArrayResize(entryKeys, count) != count || ArrayResize(this.entryCandidates, count) < 0) {
            return false;
        }

        this.entryCount = 0;
        for (int i = 0; i < count; i++) {
            if (fromMarkers[i].isEntry != 1 || fromMarkers[i].barTime <= 0 || fromMarkers[i].serverTime <= 0
                    || (fromMarkers[i].side != "BUY" && fromMarkers[i].side != "SELL")) {
                continue;
            }

            this.entryCandidates[this.entryCount][0] = i;
            entryKeys[this.entryCount] = this.entryKey(fromMarkers[i]);
            this.entryCount++;
        }

        if (ArrayResize(entryKeys, this.entryCount) != this.entryCount
                || ArrayResize(this.entryDrawn, this.entryCount) != this.entryCount) {
            return false;
        }

        if (this.entryCount > 1 && !ArraySort(entryKeys)) {
            return false;
        }

        for (int j = 0; j < this.entryCount; j++) {
            int i = this.entryCandidates[j][0];
            int group = ArrayBsearch(entryKeys, this.entryKey(fromMarkers[i]));
            if (group < 0) {
                return false;
            }

            this.entryCandidates[j][1] = group;
        }

        this.entrySourceCount = count;

        return true;
    }

    /**
     * 足・時間足・方向を検索用のキーにする。標準時間足の最大値MN1は49153。
     */
    long entryKey(const ZigZagElliotAlertHistoryMarker &fromMarker) {
        long key = (long)fromMarker.barTime * 100000 + (long)fromMarker.timeFrame * 2;
        if (fromMarker.side == "BUY") {
            key++;
        }

        return key;
    }

    /**
     * スクロール中の未検出情報を最大1秒間だけ共有する。再利用で期限を延ばさない。
     */
    void prepareMissingCache(const string fromPrefix, const ulong fromNow) {
        if (this.missingPrefix != fromPrefix || fromNow < this.missingSince || fromNow - this.missingSince >= 1000) {
            ArrayInitialize(this.missingBars, 0);
            this.missingPrefix = fromPrefix;
            this.missingSince = fromNow;
        }
    }

    /**
     * 未確定足や存在する通常ラベルは描画ごとに照合し、後発シグナルや編集を反映する。
     */
    bool hasLiveLabel(const string fromName, const datetime fromBar, const datetime fromKnownTime,
            const int fromSeconds) {
        if (fromSeconds <= 0 || fromBar <= 0 || fromBar + fromSeconds > fromKnownTime) {
            return DrawSyncTiming::findObject(this.chartId, fromName) >= 0;
        }

        int slot = (int)((fromBar / 60) % ArraySize(this.missingBars));
        if (this.missingBars[slot] == fromBar) {
            return false;
        }

        if (DrawSyncTiming::findObject(this.chartId, fromName) >= 0) {
            return true;
        }

        this.missingBars[slot] = fromBar;

        return false;
    }

    /**
     * メイン窓の左右端に1本分の余白を持たせる。逆変換失敗時は従来の座標判定に任せる。
     */
    bool visibleLabelTimes(const int fromWidth, const int fromSeconds, datetime &leftTime, datetime &rightTime) {
        int subWindow = 0;
        double price = 0.0;
        if (!ChartXYToTimePrice(this.chartId, 0, 1, subWindow, leftTime, price)
                || subWindow != 0 || leftTime <= 0
                || !ChartXYToTimePrice(this.chartId, fromWidth - 1, 1, subWindow, rightTime, price)
                || subWindow != 0 || rightTime <= leftTime) {
            return false;
        }

        leftTime -= fromSeconds;
        rightTime += fromSeconds;

        return true;
    }

    /**
     * 元のツールチップを一度だけ保持して、保存時点の情報へ切り替える。
     */
    void overrideTooltip(const string fromName, const string fromTooltip) {
        int index = -1;
        for (int i = 0; i < ArraySize(this.tooltipOverrides); i++) {
            if (this.tooltipOverrides[i].objectName == fromName) {
                index = i;
                break;
            }
        }

        if (index < 0) {
            index = ArraySize(this.tooltipOverrides);
            if (ArrayResize(this.tooltipOverrides, index + 1) != index + 1) {
                return;
            }

            this.tooltipOverrides[index].objectName = fromName;
            this.tooltipOverrides[index].originalTooltip = DrawSyncTiming::objectString(this.chartId, fromName, OBJPROP_TOOLTIP);
            this.tooltipOverrides[index].appliedTooltip = "";
        }

        this.tooltipOverrides[index].used = true;
        this.tooltipOverrides[index].requestedTooltip = fromTooltip;
    }

    /**
     * 通常ラベルへ最後の要求だけを反映し、今回重複しなかったラベルは元に戻す。
     * 他の描画処理による変更は復元時に上書きしない。
     */
    void finishTooltipOverrides() {
        int count = 0;
        for (int i = 0; i < ArraySize(this.tooltipOverrides); i++) {
            bool keep = this.tooltipOverrides[i].used;
            if (keep) {
                string currentTooltip = DrawSyncTiming::objectString(this.chartId,
                    this.tooltipOverrides[i].objectName, OBJPROP_TOOLTIP);
                if (currentTooltip != this.tooltipOverrides[i].appliedTooltip) {
                    this.tooltipOverrides[i].originalTooltip = currentTooltip;
                }

                if (currentTooltip == this.tooltipOverrides[i].requestedTooltip
                        || ObjectSetString(this.chartId, this.tooltipOverrides[i].objectName, OBJPROP_TOOLTIP,
                            this.tooltipOverrides[i].requestedTooltip)) {
                    this.tooltipOverrides[i].appliedTooltip = this.tooltipOverrides[i].requestedTooltip;
                }
            } else if (DrawSyncTiming::findObject(this.chartId, this.tooltipOverrides[i].objectName) >= 0
                    && DrawSyncTiming::objectString(this.chartId, this.tooltipOverrides[i].objectName, OBJPROP_TOOLTIP)
                        == this.tooltipOverrides[i].appliedTooltip) {
                keep = !ObjectSetString(this.chartId, this.tooltipOverrides[i].objectName, OBJPROP_TOOLTIP,
                    this.tooltipOverrides[i].originalTooltip);
            }

            if (keep) {
                this.tooltipOverrides[count] = this.tooltipOverrides[i];
                count++;
            }
        }

        ArrayResize(this.tooltipOverrides, count);
    }

    /**
     * パネルと既存ラベルの占有領域を追加する。
     */
    void reserve(const int fromX, const int fromY, const int fromWidth, const int fromHeight) {
        int count = ArrayRange(this.occupied, 0);
        if (ArrayResize(this.occupied, count + 1, 128) < 0) {
            return;
        }

        this.occupied[count][0] = fromX;
        this.occupied[count][1] = fromY;
        this.occupied[count][2] = fromWidth;
        this.occupied[count][3] = fromHeight;
    }

    /**
     * 保存情報と操作欄をラベル配置から除外する。
     */
    void reservePanel(const string fromName) {
        if (DrawSyncTiming::findObject(this.chartId, fromName) < 0) {
            return;
        }

        this.reserve((int)DrawSyncTiming::objectInteger(this.chartId, fromName, OBJPROP_XDISTANCE),
            (int)DrawSyncTiming::objectInteger(this.chartId, fromName, OBJPROP_YDISTANCE),
            (int)DrawSyncTiming::objectInteger(this.chartId, fromName, OBJPROP_XSIZE),
            (int)DrawSyncTiming::objectInteger(this.chartId, fromName, OBJPROP_YSIZE));
    }

    /**
     * 確保済みの領域との重なりを調べる。
     */
    bool overlaps(const int fromX, const int fromY, const int fromWidth, const int fromHeight) {
        for (int i = 0; i < ArrayRange(this.occupied, 0); i++) {
            if (fromX < this.occupied[i][0] + this.occupied[i][2]
                    && fromX + fromWidth > this.occupied[i][0]
                    && fromY < this.occupied[i][1] + this.occupied[i][3]
                    && fromY + fromHeight > this.occupied[i][1]) {
                return true;
            }
        }

        return false;
    }

    /**
     * 通常版と同じ保存方向・ENTRY成立色を返す。
     */
    color textColor(const ZigZagElliotAlertHistoryMarker &fromMarker) {
        if (fromMarker.side == "BUY") {
            if (fromMarker.isEntry == 1) {
                return clrDodgerBlue;
            }

            return clrBlue;
        }

        if (fromMarker.isEntry == 1) {
            return clrMagenta;
        }

        return clrRed;
    }

    /**
     * 保存された判定日時を月日・時分に短縮する。現在の時差では補完しない。
     */
    string timeText(const datetime fromTime) {
        MqlDateTime parts;
        if (fromTime <= 0 || !TimeToStruct(fromTime, parts)) {
            return "—";
        }

        return StringFormat("%02d/%02d %02d:%02d", parts.mon, parts.day, parts.hour, parts.min);
    }

    /**
     * セル内の改行を取り除く。極端に長い値は省略を明示する。
     */
    string cellText(string fromText, const int fromLimit = 0) {
        StringReplace(fromText, "\r", " ");
        StringReplace(fromText, "\n", " ");
        StringReplace(fromText, "\t", " ");
        StringTrimLeft(fromText);
        StringTrimRight(fromText);

        if (StringLen(fromText) == 0) {
            return "—";
        }

        if (fromLimit > 0 && StringLen(fromText) > fromLimit) {
            return StringSubstr(fromText, 0, fromLimit - 1) + "…";
        }

        return fromText;
    }

    /**
     * 有効な保存方向のみを表示する。
     */
    string directionText(const string fromDirection) {
        if (fromDirection == "B" || fromDirection == "S") {
            return fromDirection;
        }

        return "—";
    }

    /**
     * 採用分析のM1は8時間足、M5は7時間足、M15は6時間足、H1は5時間足を作る。
     */
    string waveRows(const ZigZagElliotAlertHistoryMarker &fromMarker, const bool fromIncludeSub,
            const int fromMainLimit = 0) {
        string frames[] = {"MN1", "W1", "D1", "H4", "H1", "M15", "M5", "M1"};
        string text = "\n足 分析/EMA 波動[元]";
        int frameCount = ArraySize(frames);
        if (fromMarker.timeFrame == PERIOD_H1) {
            frameCount = 5;
        } else if (fromMarker.timeFrame == PERIOD_M15) {
            frameCount = 6;
        } else if (fromMarker.timeFrame == PERIOD_M5) {
            frameCount = 7;
        }

        for (int i = 0; i < frameCount; i++) {
            string mainWave = this.cellText(fromMarker.waves[i].wave);
            string originalWave = this.cellText(fromMarker.waves[i].originalWave);
            string wave = this.cellText(mainWave, fromMainLimit);
            if (fromIncludeSub && wave != "—" && StringLen(fromMarker.waves[i].subWave) > 0) {
                wave += "." + this.cellText(fromMarker.waves[i].subWave);
            }
            if (mainWave != "—" && originalWave != "—" && originalWave != mainWave) {
                wave += "[" + this.cellText(originalWave, fromMainLimit) + "]";
            }
            string state = "—";
            if (fromMarker.waves[i].state == "確" || fromMarker.waves[i].state == "未") {
                state = fromMarker.waves[i].state;
            }
            string ema = "—";
            if (i > 0) {
                ema = this.directionText(fromMarker.waves[i].emaDirection);
            }

            text += "\n" + frames[i] + " " + this.directionText(fromMarker.waves[i].direction)
                + "/" + ema + " " + wave + state;
        }

        return text;
    }

    /**
     * 159文字を超える場合はServer行、副次波の順で省き、主波・元主波を個別に短縮する。
     * 全時間足とJST、および元主波の括弧を残す。
     */
    string tooltip(const ZigZagElliotAlertHistoryMarker &fromMarker) {
        string header = "採用 ";
        if (fromMarker.correctionStatus != "NONE" && fromMarker.correctionStatus != "APPLIED") {
            header = "元分析(未記録) ";
        }
        string entry = this.cellText(fromMarker.entryResult);
        if (StringLen(entry) > 12) {
            entry = "非ENTRY";
            if (fromMarker.isEntry == 1) {
                entry = "ENTRY";
            }
        }
        header += this.cellText(fromMarker.side, 4) + "/" + entry;

        string correction = "";
        if (fromMarker.correctionStatus == "APPLIED") {
            correction = fromMarker.correctionText;
            StringReplace(correction, "BUY", "B");
            StringReplace(correction, "SELL", "S");
            StringReplace(correction, "H1 ", "H1補正 ");
            StringReplace(correction, "H4 ", "H4補正 ");
            StringReplace(correction, "M15 ", "M15補正 ");
            StringReplace(correction, "D1 ", "D1補正 ");
            correction = "\n" + this.cellText(correction, 12);
        }

        string tail = correction + "\nJST " + this.timeText(fromMarker.jstTime);
        string text = header + this.waveRows(fromMarker, true) + tail
            + "\nSV " + this.timeText(fromMarker.serverTime);
        if (StringLen(text) <= 159) {
            return text;
        }

        text = header + this.waveRows(fromMarker, true) + tail;
        if (StringLen(text) <= 159) {
            return text;
        }

        text = header + this.waveRows(fromMarker, false) + tail;
        for (int i = 4; StringLen(text) > 159 && i >= 1; i--) {
            text = header + this.waveRows(fromMarker, false, i) + tail;
        }

        return text;
    }

    /**
     * 引出線の端点が変わった場合だけ移動する。
     */
    bool moveLinkPoint(const string fromName, const int fromPoint,
            const datetime fromTime, const double fromPrice) {
        long currentTime = 0;
        double currentPrice = 0;
        if (DrawSyncTiming::objectInteger(this.chartId, fromName, OBJPROP_TIME, fromPoint, currentTime)
                && ObjectGetDouble(this.chartId, fromName, OBJPROP_PRICE, fromPoint, currentPrice)
                && currentTime == (long)fromTime && currentPrice == fromPrice) {
            return true;
        }

        return ObjectMove(this.chartId, fromName, fromPoint, fromTime, fromPrice);
    }

    /**
     * 表示文字をずらした場合だけ、保存座標から文字へ引出線を描く。
     */
    void drawLink(const ZigZagElliotAlertHistoryMarker &fromMarker, const int fromX, const int fromY) {
        int subWindow = 0;
        datetime displayTime = 0;
        double displayPrice = 0;
        if (!ChartXYToTimePrice(this.chartId, fromX, fromY, subWindow, displayTime, displayPrice)
                || subWindow != 0) {
            return;
        }

        string name = this.prefix + ElliotAlertObjectName::LINK + IntegerToString(fromMarker.alertId);
        if (!this.objects.ensure(name, OBJ_TREND)
                || !this.moveLinkPoint(name, 0, fromMarker.barTime, fromMarker.price)
                || !this.moveLinkPoint(name, 1, displayTime, displayPrice)) {
            return;
        }

        this.objects.setInteger(name, OBJPROP_COLOR, clrDimGray);
        this.objects.setInteger(name, OBJPROP_STYLE, STYLE_DOT);
        this.objects.setInteger(name, OBJPROP_RAY_LEFT, false);
        this.objects.setInteger(name, OBJPROP_RAY_RIGHT, false);
        this.objects.setInteger(name, OBJPROP_SELECTABLE, false);
        this.objects.setInteger(name, OBJPROP_HIDDEN, true);
        this.objects.setInteger(name, OBJPROP_BACK, true);
        this.objects.setString(name, OBJPROP_TOOLTIP, "\n");
    }
};

#endif
