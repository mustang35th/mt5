//+------------------------------------------------------------------+
//|                                 DrawZigZagElliotAlertMarkers.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DRAW_ZIGZAG_ELLIOT_ALERT_MARKERS_MQH
#define MSTNG_DRAW_ZIGZAG_ELLIOT_ALERT_MARKERS_MQH

#include <Mstng\Common\AlertDisplayTiming.mqh>
#include <Mstng\Common\DrawSyncTiming.mqh>
#include <Mstng\Draw\Alert\AlertEntryCandidates.mqh>
#include <Mstng\Draw\Alert\AlertEntryLineCheckCache.mqh>
#include <Mstng\Draw\Alert\AlertMarkerLayout.mqh>
#include <Mstng\Draw\Alert\AlertMarkerLayoutCache.mqh>
#include <Mstng\Draw\Alert\AlertMarkerTooltipFormatter.mqh>
#include <Mstng\Draw\Alert\AlertTooltipOverrideManager.mqh>
#include <Mstng\Draw\Alert\DrawZigZagElliotEntryLines.mqh>
#include <Mstng\Draw\Alert\ElliotAlertObjectName.mqh>
#include <Mstng\Draw\Cache\DrawChartObjectRegistry.mqh>
#include <Mstng\Draw\Cache\DrawChartViewCache.mqh>
#include <Mstng\Indicator\ZigZagElliotAlertHistory\ZigZagElliotAlertHistoryData.mqh>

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
 * DBアラートの一回の更新結果。前面復元は実際の新規作成だけを対象とする。
 */
struct AlertMarkerDrawResult {
    /** 読込を省略し、保存マーカーを描画しなかった場合true。 */
    bool readSkipped;

    /** 保存マーカー・引出線・縦線を新しく作成した場合true。 */
    bool markersCreated;

    /** 管理中のオブジェクトに作成・変更・削除を送信した場合true。 */
    bool markersChanged;

    /** 描画中に座標取得・属性設定・削除などの失敗があった場合true。 */
    bool drawFailed;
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
        return this.tooltipFormatter.tooltip(fromMarker);
    }

    /**
     * この履歴インスタンスの接頭辞を保持する。
     */
    DrawZigZagElliotAlertMarkers(const long fromChartId, const string fromPrefix)
        : objects(true), entryObjects(true), overrides(fromChartId) {
        this.chartId = fromChartId;
        this.prefix = fromPrefix;
        this.cache.clear(this.chartId);
        ZeroMemory(this.drawResult);
        this.drawResult.readSkipped = true;
        this.entries.clear();
        this.entryChecks.invalidate();
    }

    /**
     * 一覧ラベル・引出線・DBのENTRY縦線を削除し、通常ラベルのツールチップを戻す。
     */
    void clear() {
        this.cache.clear(this.chartId);
        ZeroMemory(this.drawResult);
        this.drawResult.readSkipped = true;
        this.entries.clear();
        this.entryChecks.invalidate();
        this.objects.clear();
        this.entryObjects.clear();
        this.overrides.begin();
        this.overrides.finishTooltipOverrides();
        ObjectsDeleteAll(this.chartId, this.prefix + ElliotAlertObjectName::MARKER);
        ObjectsDeleteAll(this.chartId, this.prefix + ElliotAlertObjectName::LINK);
        DrawZigZagElliotEntryLines::clear(this.chartId, this.prefix + ElliotAlertObjectName::ENTRY);
    }

    /**
     * 削除された保存線だけを次の描画で再確認する。
     */
    void noticeEntryDeletion(const string fromName) {
        if (this.entryObjects.containsName(fromName)) {
            this.entryObjects.invalidateObject(fromName);
            this.entryChecks.invalidate();
        }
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
        ZeroMemory(this.drawResult);
        string entryLinePrefix = this.prefix + ElliotAlertObjectName::ENTRY;
        this.entryObjects.begin(this.chartId);
        if (!fromSameMarkers) {
            this.entries.invalidate();
        }

        if (!fromEnabled) {
            this.finishEntryLines();

            return;
        }

        if (!this.entries.begin(fromMarkers)) {
            this.drawResult.drawFailed = true;
            return;
        }

        if (this.entries.size() == 0) {
            this.finishEntryLines();

            return;
        }

        this.entryChecks.begin(fromSameMarkers, GetTickCount64());
        int extraMs = 0;
        if (fromSameMarkers && this.entries.allClosed(fromKnownTime) && DrawObjectAuditSchedule::hasDeleteEvents()
                && (DrawChartActivity::behind() || DrawChartActivity::minimized())) {
            extraMs = 25000;
        }

        this.entryObjects.refreshExistingObjects(true, extraMs);
        MarketContext marketContext(ChartSymbol(this.chartId), (ENUM_TIMEFRAMES)ChartPeriod(this.chartId));
        for (int j = 0; j < this.entries.size(); j++) {
            int i = this.entries.pendingIndex(j);
            if (i < 0 || (fromKnownTime > 0 && (fromMarkers[i].barTime > fromKnownTime
                    || fromMarkers[i].serverTime > fromKnownTime))) {
                continue;
            }

            // 既知時刻内で描画に成功した先頭行を採用する。失敗時は次の同一キーを試す。
            marketContext.setTimeFrame(fromMarkers[i].timeFrame);
            bool reuseClosed = this.entryChecks.canReuse(fromMarkers[i].barTime, fromMarkers[i].timeFrame, fromKnownTime);
            if (DrawZigZagElliotEntryLines::draw(marketContext, fromMarkers[i].barTime,
                fromMarkers[i].serverTime, fromMarkers[i].jstTime, fromMarkers[i].side == "BUY",
                    this.chartId, entryLinePrefix, GetPointer(this.entryObjects), reuseClosed)) {
                this.entries.markDrawn(j);
            } else {
                this.drawResult.drawFailed = true;
            }
        }

        this.finishEntryLines();
    }

    /**
     * 同一足で遅れて成立した通常ENTRYとの重複だけを取り除く。
     */
    void removeLiveEntryDuplicates(const ENUM_TIMEFRAMES fromTimeFrame, const datetime fromBarTime) {
        this.entryChecks.invalidate();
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

        this.overrides.begin();

        AlertDisplayTiming::mark(fromTiming, alertDisplayLabels);
        this.drawEntryLines(fromMarkers, fromKnownTime, fromEntryLinesEnabled, fromSameMarkers && fromReuseObjects);
        AlertDisplayTiming::mark(fromTiming, alertDisplayEntry);

        int chartWidth = (int)DrawChartViewCache::getInteger(this.chartId, CHART_WIDTH_IN_PIXELS);
        int chartHeight = (int)DrawChartViewCache::getInteger(this.chartId, CHART_HEIGHT_IN_PIXELS, 0);
        if (chartWidth <= 20 || chartHeight <= 40) {
            this.cache.invalidate();
            this.objects.begin(this.chartId);
            this.recordDrawResult(this.objects.finish());
            this.drawResult.markersChanged = this.drawResult.markersChanged || this.objects.hasChanges();
            this.overrides.finishTooltipOverrides();
            return;
        }

        this.layout.begin(this.chartId, chartHeight, this.prefix);

        // 少数のラベルでは両端の逆変換を省く。縦線の表示範囲は変更しない。
        datetime leftTime = 0;
        datetime rightTime = 0;
        int periodSeconds = 0;
        if (fromReuseObjects && fromExistingTextPrefix != "" && fromKnownTime > 0) {
            this.cache.prepareMissingCache(fromExistingTextPrefix, GetTickCount64());
            periodSeconds = PeriodSeconds(ChartPeriod(this.chartId));
        }

        bool filterTime = periodSeconds > 0 && ArraySize(fromMarkers) >= 4
            && this.layout.visibleLabelTimes(chartWidth, periodSeconds, leftTime, rightTime);
        bool reusable = periodSeconds > 0 && this.layout.isEmpty()
            && this.overrides.isEmpty();
        if (reusable && fromSameMarkers && this.cache.matchesSize(chartWidth, chartHeight)
                && this.cache.canKeepLabels(fromMarkers, fromExistingTextPrefix,
                    fromKnownTime, periodSeconds, filterTime, leftTime, rightTime, this.objects)) {
            return;
        }

        this.objects.begin(this.chartId);
        this.cache.begin(chartWidth, chartHeight, TextSetFont("MS Gothic", -200) && reusable);
        ElliotLiveLabelCheck checkedLabel = {};
        for (int i = 0; i < ArraySize(fromMarkers); i++) {
            if (!this.cache.isLabelTarget(fromMarkers[i], fromKnownTime, filterTime, leftTime, rightTime)) {
                continue;
            }

            if (fromExistingTextPrefix != "" && this.useLiveLabel(fromMarkers[i], fromExistingTextPrefix,
                    fromKnownTime, periodSeconds, checkedLabel)) {
                this.cache.invalidate();
                continue;
            }

            this.drawSavedLabel(fromMarkers[i], i);
        }

        this.recordLabelResult(this.objects.finish());
        this.drawResult.markersCreated = this.drawResult.markersCreated || this.objects.hasCreatedObjects();
        this.drawResult.markersChanged = this.drawResult.markersChanged || this.objects.hasChanges();
        this.overrides.finishTooltipOverrides();
    }

    /**
     * 読込を省略する更新にも前回の新規作成を持ち越さない。
     */
    void resetCreatedMarkers() {
        ZeroMemory(this.drawResult);
        this.drawResult.readSkipped = true;
    }

    /**
     * 直近の描画で保存マーカー・引出線・縦線を新しく作成した場合true。
     */
    bool hasCreatedMarkers() {
        return !this.drawResult.readSkipped && this.drawResult.markersCreated;
    }

    /**
     * 最後に完了した保存マーカー更新の結果を返す。
     */
    AlertMarkerDrawResult getDrawResult() const {
        return this.drawResult;
    }

private:
    /** 同じ保存ENTRY線の重複確認を再利用する条件。 */
    AlertEntryLineCheckCache entryChecks;

    /** 保存ENTRYの候補と採用済みグループ。 */
    AlertEntryCandidates entries;

    /** ラベル配置と予約領域。 */
    AlertMarkerLayout layout;

    /** 前回の配置と通常ラベルの照合記録。 */
    AlertMarkerLayoutCache cache;

    /** 保存マーカーの今回の更新結果。 */
    AlertMarkerDrawResult drawResult;

    /** 目印と引出線の所有一覧。 */
    DrawChartObjectRegistry objects;

    /** 保存ENTRY縦線の所有一覧。通常線との交代・手動削除を毎回確認する。 */
    DrawChartObjectRegistry entryObjects;

    /** 表示先チャート。 */
    long chartId;

    /** 履歴インスタンスの接頭辞。 */
    string prefix;

    /** 通常・保存アラート共通の表示文。 */
    AlertMarkerTooltipFormatter tooltipFormatter;

    /** 通常ラベルのツールチップを一時変更する。 */
    AlertTooltipOverrideManager overrides;

    /**
     * 縦線だけを描画する場合やラベルを再利用する場合にも今回の結果を確定する。
     */
    void finishEntryLines() {
        this.recordDrawResult(this.entryObjects.finish());
        this.drawResult.markersCreated = this.entryObjects.hasCreatedObjects();
        this.drawResult.markersChanged = this.entryObjects.hasChanges();
    }

    /**
     * 描画命令は続け、失敗が一度でもあれば記録する。
     */
    void recordDrawResult(const bool fromSuccess) {
        if (!fromSuccess) {
            this.drawResult.drawFailed = true;
        }
    }

    /**
     * ラベルの書込失敗は次回の配置再利用も抑止する。
     */
    void recordLabelResult(const bool fromSuccess) {
        this.recordDrawResult(fromSuccess);
        this.cache.recordResult(fromSuccess);
    }

    /**
     * 文字と色が一致する通常ラベルにだけ、保存時のツールチップを設定する。
     */
    bool useLiveLabel(const ZigZagElliotAlertHistoryMarker &fromMarker, const string fromPrefix,
            const datetime fromKnownTime, const int fromSeconds, ElliotLiveLabelCheck &fromCheck) {
        string name = fromPrefix + IntegerToString((long)fromMarker.barTime);
        if (fromCheck.name != name) {
            fromCheck.name = name;
            fromCheck.found = this.cache.hasLiveLabel(name, fromMarker.barTime, fromKnownTime, fromSeconds);
            if (fromCheck.found) {
                fromCheck.text = DrawSyncTiming::objectString(this.chartId, name, OBJPROP_TEXT);
                fromCheck.textColor = DrawSyncTiming::objectInteger(this.chartId, name, OBJPROP_COLOR);
            }
        }

        if (!fromCheck.found || fromCheck.text != fromMarker.text || fromCheck.textColor != this.textColor(fromMarker)) {
            return false;
        }

        this.overrides.overrideTooltip(name, this.tooltipFormatter.tooltip(fromMarker));

        return true;
    }

    /**
     * 保存座標を画面に投影し、ラベルと必要な引出線を描画する。
     * 画面外は正常な除外として扱い、座標取得・文字計測の失敗時は再利用しない。
     */
    void drawSavedLabel(const ZigZagElliotAlertHistoryMarker &fromMarker, const int fromIndex) {
        int pointX = 0;
        int pointY = 0;
        if (!DrawSyncTiming::project(this.chartId, 0, fromMarker.barTime, fromMarker.price, pointX, pointY)) {
            this.drawResult.drawFailed = true;
            this.cache.invalidate();

            return;
        }

        if (pointX < 0 || pointX >= this.cache.width() || pointY < 0 || pointY >= this.cache.height()) {
            return;
        }

        uint textWidth = 0;
        uint textHeight = 0;
        if (!TextGetSize(fromMarker.text, textWidth, textHeight)) {
            this.drawResult.drawFailed = true;
            this.cache.invalidate();

            return;
        }

        int width = (int)textWidth + 8;
        int height = (int)textHeight + 6;
        int textX = (int)MathMax(4, MathMin(pointX - width / 2, this.cache.width() - width - 4));
        int initialY = (int)MathMax(4, MathMin(pointY - height / 2, this.cache.height() - height - 4));
        int textY = this.layout.place(textX, initialY, width, height);

        if (!this.applyLabel(fromMarker, textX, textY)) {
            return;
        }

        if (textY != initialY) {
            this.cache.invalidate();
            this.drawLink(fromMarker, textX + width / 2, textY + height / 2);
        }

        this.cache.rememberLabelPoint(fromIndex, pointX, pointY);
    }

    /**
     * ラベルを確保して各属性を反映する。属性設定に失敗しても残りの属性と引出線は処理する。
     *
     * @return オブジェクトを確保できた場合true
     */
    bool applyLabel(const ZigZagElliotAlertHistoryMarker &fromMarker, const int textX, const int textY) {
        string name = this.prefix + ElliotAlertObjectName::MARKER + IntegerToString(fromMarker.alertId);
        if (!this.objects.ensure(name, OBJ_LABEL)) {
            this.drawResult.drawFailed = true;
            this.cache.invalidate();

            return false;
        }

        this.recordLabelResult(this.objects.setInteger(name, OBJPROP_CORNER, CORNER_LEFT_UPPER));
        this.recordLabelResult(this.objects.setInteger(name, OBJPROP_ANCHOR, ANCHOR_LEFT_UPPER));
        this.recordLabelResult(this.objects.setInteger(name, OBJPROP_XDISTANCE, textX));
        this.recordLabelResult(this.objects.setInteger(name, OBJPROP_YDISTANCE, textY));
        this.recordLabelResult(this.objects.setInteger(name, OBJPROP_FONTSIZE, 20));
        this.recordLabelResult(this.objects.setInteger(name, OBJPROP_COLOR, this.textColor(fromMarker)));
        this.recordLabelResult(this.objects.setInteger(name, OBJPROP_SELECTABLE, false));
        this.recordLabelResult(this.objects.setInteger(name, OBJPROP_HIDDEN, true));
        this.recordLabelResult(this.objects.setInteger(name, OBJPROP_ZORDER, 10));
        this.recordLabelResult(this.objects.setString(name, OBJPROP_FONT, "MS Gothic"));
        this.recordLabelResult(this.objects.setString(name, OBJPROP_TEXT, fromMarker.text));
        this.recordLabelResult(this.objects.setString(name, OBJPROP_TOOLTIP, this.tooltipFormatter.tooltip(fromMarker)));

        return true;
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

        bool moved = ObjectMove(this.chartId, fromName, fromPoint, fromTime, fromPrice);
        if (moved) {
            this.drawResult.markersChanged = true;
        }

        return moved;
    }

    /**
     * 表示文字をずらした場合だけ、保存座標から文字へ引出線を描く。
     */
    void drawLink(const ZigZagElliotAlertHistoryMarker &fromMarker, const int fromX, const int fromY) {
        int subWindow = 0;
        datetime displayTime = 0;
        double displayPrice = 0;
        if (!DrawSyncTiming::inverse(this.chartId, fromX, fromY, subWindow, displayTime, displayPrice)
                || subWindow != 0) {
            this.drawResult.drawFailed = true;
            return;
        }

        string name = this.prefix + ElliotAlertObjectName::LINK + IntegerToString(fromMarker.alertId);
        if (!this.objects.ensure(name, OBJ_TREND)
                || !this.moveLinkPoint(name, 0, fromMarker.barTime, fromMarker.price)
                || !this.moveLinkPoint(name, 1, displayTime, displayPrice)) {
            this.drawResult.drawFailed = true;
            return;
        }

        this.recordDrawResult(this.objects.setInteger(name, OBJPROP_COLOR, clrDimGray));
        this.recordDrawResult(this.objects.setInteger(name, OBJPROP_STYLE, STYLE_DOT));
        this.recordDrawResult(this.objects.setInteger(name, OBJPROP_RAY_LEFT, false));
        this.recordDrawResult(this.objects.setInteger(name, OBJPROP_RAY_RIGHT, false));
        this.recordDrawResult(this.objects.setInteger(name, OBJPROP_SELECTABLE, false));
        this.recordDrawResult(this.objects.setInteger(name, OBJPROP_HIDDEN, true));
        this.recordDrawResult(this.objects.setInteger(name, OBJPROP_BACK, true));
        this.recordDrawResult(this.objects.setString(name, OBJPROP_TOOLTIP, "\n"));
    }
};

#endif
