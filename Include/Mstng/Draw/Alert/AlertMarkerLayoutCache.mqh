//+------------------------------------------------------------------+
//|                                       AlertMarkerLayoutCache.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ALERT_MARKER_LAYOUT_CACHE_MQH
#define MSTNG_ALERT_MARKER_LAYOUT_CACHE_MQH

#include <Mstng\Common\DrawSyncTiming.mqh>
#include <Mstng\Draw\Cache\DrawChartObjectRegistry.mqh>
#include <Mstng\Indicator\ZigZagElliotAlertHistory\ZigZagElliotAlertHistoryData.mqh>

/**
 * 保存ラベルの再利用判定と通常ラベルの未検出記録を管理する。
 */
class AlertMarkerLayoutCache {
public:
    /**
     * 表示先を設定して前回の配置と未検出記録を破棄する。
     */
    void clear(const long fromChartId) {
        this.chartId = fromChartId;
        this.missingPrefix = "";
        this.missingSince = 0;
        this.layoutReady = false;
        ArrayFree(this.labelPoints);
    }

    /**
     * 前回の配置が同じ表示サイズで確定したか返す。
     */
    bool matchesSize(const int fromWidth, const int fromHeight) const {
        return this.layoutReady && this.layoutWidth == fromWidth && this.layoutHeight == fromHeight;
    }

    /**
     * 新しい配置の記録を開始する。
     */
    void begin(const int fromWidth, const int fromHeight, const bool fromReusable) {
        this.layoutWidth = fromWidth;
        this.layoutHeight = fromHeight;
        this.layoutReady = fromReusable;
        this.layoutCount = 0;
    }

    /**
     * 今回の配置を再利用の対象外にする。
     */
    void invalidate() {
        this.layoutReady = false;
    }

    /**
     * 描画失敗後も残りのプロパティを設定し、失敗した配置の再利用を防ぐ。
     */
    void recordResult(const bool fromSuccess) {
        this.layoutReady = this.layoutReady && fromSuccess;
    }

    /**
     * 表示幅を返す。
     */
    int width() const {
        return this.layoutWidth;
    }

    /**
     * 表示高さを返す。
     */
    int height() const {
        return this.layoutHeight;
    }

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
     * 引出線や重複のない再利用可能な配置だけ、保存配列の添字と投影座標を記録する。
     */
    void rememberLabelPoint(const int fromIndex, const int fromX, const int fromY) {
        if (!this.layoutReady) {
            return;
        }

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
            const datetime fromLeft, const datetime fromRight, DrawChartObjectRegistry &fromObjects) {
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
            if (!DrawSyncTiming::project(this.chartId, 0, bar, fromMarkers[i].price, pointX, pointY)) {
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

        return count == this.layoutCount && !fromObjects.refreshExistingObjects();
    }

private:
    /** 表示先チャート。 */
    long chartId;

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
};

#endif // MSTNG_ALERT_MARKER_LAYOUT_CACHE_MQH
