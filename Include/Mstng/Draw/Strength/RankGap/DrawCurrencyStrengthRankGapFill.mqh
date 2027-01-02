//+------------------------------------------------------------------+
//|                              DrawCurrencyStrengthRankGapFill.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#property copyright "Copyright 2026, MetaQuotes Ltd."
#property link      "https://www.mql5.com"
#property strict

#ifndef MSTNG_DRAW_CURRENCY_STRENGTH_RANK_GAP_FILL_MQH
#define MSTNG_DRAW_CURRENCY_STRENGTH_RANK_GAP_FILL_MQH

#include <Canvas\Canvas.mqh>
#include <Mstng\Constant\Constant.mqh>
#include <Mstng\Draw\Chart\ChartRedrawRequest.mqh>
#include <Mstng\Draw\Strength\CurrencyStrengthRankCanvas.mqh>
#include <Mstng\Draw\Strength\RankGap\DrawCurrencyStrengthRankGapCoordinates.mqh>
#include <Mstng\Draw\Strength\RankGap\DrawCurrencyStrengthRankGapSnapshot.mqh>

/**
 * 順位差とゼロの間を、直近の変化方向を引き継いで塗り分ける。
 * 可視範囲の隣接足だけを描き、欠損を接続せず、ゼロ交差も線に沿わせる。
 */
class DrawCurrencyStrengthRankGapFill {
public:
    /**
     * このインスタンス専用の描画先と再描画要求先を保持する。
     */
    DrawCurrencyStrengthRankGapFill(const long fromChartId, const string fromObjectSuffix,
            ChartRedrawRequest *fromRedrawRequest) {
        this.chartId = fromChartId;
        string prefix = Constant::PREFIX_FIXED + "RankGapFill_";
        this.objectName = prefix + StringSubstr(fromObjectSuffix, 0, 63 - StringLen(prefix));
        this.redrawRequest = fromRedrawRequest;
        this.created = false;
        this.windowIndex = -1;
        this.lastViewKey = "";
    }

    /**
     * 所有する画像とオブジェクトを解放する。
     */
    ~DrawCurrencyStrengthRankGapFill() {
        this.clear();
    }

    /**
     * データまたは画面が変わった場合だけ、可視範囲の塗りを更新する。
     *
     * @param fromSubWindow 描画先のサブウィンドウ。
     * @param fromGap 最新足が添字0の順位差バッファ。欠損はEMPTY_VALUE。
     * @param fromBarTime 同じ添字に対応するチャート足時刻。欠損は0。
     * @param fromDataChanged 前回描画後にバッファが変更された場合true。
     * @param fromCoordinates 今回の描画処理で共有する座標。NULLの場合はこの描画だけで取得する。
     * @param fromVerify 正常描画済みの画像も存在確認する場合true。
     * @return 描画済み、または変更不要の場合true。失敗時は再試行が必要。
     */
    bool draw(const int fromSubWindow, const double &fromGap[], const double &fromBarTime[],
            const bool fromDataChanged, DrawCurrencyStrengthRankGapCoordinates *fromCoordinates = NULL,
            const bool fromVerify = true) {
        if (fromSubWindow < 1) {
            return false;
        }

        DrawCurrencyStrengthRankGapCoordinates localCoordinates;
        DrawCurrencyStrengthRankGapCoordinates *coordinates = fromCoordinates;
        if (coordinates == NULL) {
            coordinates = GetPointer(localCoordinates);
        }

        if (!coordinates.viewport.load(this.chartId, fromSubWindow)) {
            return false;
        }

        int width = coordinates.viewport.width;
        int height = coordinates.viewport.height;
        int offset = coordinates.viewport.offset;
        int count = MathMin(ArraySize(fromGap), ArraySize(fromBarTime));
        string viewKey = coordinates.viewport.key(count);
        bool objectReady = this.created && this.windowIndex == fromSubWindow;
        if (objectReady && (fromVerify || this.lastViewKey == "")) {
            objectReady = ObjectFind(this.chartId, this.objectName) == fromSubWindow;
        }

        if (objectReady && !fromDataChanged && this.lastViewKey == viewKey) {
            return true;
        }

        int newest = coordinates.viewport.newestIndex();
        int fillOldest = coordinates.viewport.oldestIndex(count);
        color previousFillColor = this.getPreviousFillColor(fromGap, fromBarTime, count, fillOldest);
        if (objectReady && this.lastViewKey == viewKey
                && this.snapshot.matches(fromGap, fromBarTime, newest, fillOldest)
                && this.lastPreviousFillColor == previousFillColor) {
            return true;
        }

        if (!this.prepareCanvas(fromSubWindow, width, height, objectReady)) {
            this.lastViewKey = "";

            return false;
        }

        // 順位文字が線との重なり判定に使う、可視範囲の古い側の隣まで共用する。
        int oldest = MathMin(count - 1, fillOldest + 1);
        if (!coordinates.prepare(this.chartId, fromSubWindow, viewKey, fromGap, fromBarTime,
                newest, oldest, offset)) {
            this.lastViewKey = "";

            return false;
        }

        this.canvas.Erase(0);
        bool rendered = this.renderSegments(fromGap, fromBarTime, newest, fillOldest,
            width, height, coordinates, previousFillColor);
        ResetLastError();
        this.canvas.Update(false);
        bool updated = GetLastError() == 0;
        this.requestRedraw();
        if (!rendered || !updated || !this.snapshot.capture(fromGap, fromBarTime, newest, fillOldest)) {
            this.lastViewKey = "";

            return false;
        }

        this.lastPreviousFillColor = previousFillColor;
        this.lastViewKey = viewKey;

        return true;
    }

    /**
     * このインスタンスの画像とオブジェクトだけを削除する。
     */
    void clear() {
        this.snapshot.clear();
        bool hadCanvas = this.created;
        this.canvas.Destroy();
        this.created = false;
        this.windowIndex = -1;
        this.lastViewKey = "";
        if (hadCanvas) {
            this.requestRedraw();
        }
    }

private:
    /** 最後に正常描画した塗りの対象範囲。 */
    DrawCurrencyStrengthRankGapSnapshot snapshot;

    /** 最後の描画時に左端へ引き継いだ塗り色。 */
    color lastPreviousFillColor;

    /** 描画対象チャート。 */
    long chartId;

    /** このインスタンス専用の画像オブジェクト名。 */
    string objectName;

    /** イベント内の再描画要求先。 */
    ChartRedrawRequest *redrawRequest;

    /** 可視範囲だけを塗る透過Canvas。 */
    CCanvas canvas;

    /** Canvasの作成完了状態。 */
    bool created;

    /** Canvasを配置したサブウィンドウ番号。 */
    int windowIndex;

    /** 最後に正常描画した画面の構成。 */
    string lastViewKey;

    /**
     * サブウィンドウの背景に、操作を受けない画像を作成または再配置する。
     */
    bool prepareCanvas(const int fromSubWindow, const int fromWidth, const int fromHeight,
            const bool fromObjectReady) {
        if (!fromObjectReady) {
            this.clear();
            if (!CurrencyStrengthRankCanvas::create(this.canvas, this.chartId, this.objectName,
                    fromSubWindow, 0, fromWidth, fromHeight)) {
                this.canvas.Destroy();
                ObjectDelete(this.chartId, this.objectName);

                return false;
            }

            this.created = true;
            this.windowIndex = fromSubWindow;
            if (!CurrencyStrengthRankCanvas::configure(this.chartId, this.objectName, true)
                    || !ObjectSetInteger(this.chartId, this.objectName, OBJPROP_SELECTED, false)
                    || !ObjectSetInteger(this.chartId, this.objectName, OBJPROP_ZORDER, 0)
                    || !ObjectSetString(this.chartId, this.objectName, OBJPROP_TOOLTIP, "\n")) {
                this.clear();

                return false;
            }
        } else if (this.canvas.Width() != fromWidth || this.canvas.Height() != fromHeight) {
            if (!this.canvas.Resize(fromWidth, fromHeight)) {
                this.clear();

                return false;
            }
        }

        return true;
    }

    /**
     * 共有済みの画面座標を使い、比較できる隣接足の間だけを塗る。
     * 同値では直前の色を維持し、欠損区間では方向をリセットする。
     */
    bool renderSegments(const double &fromGap[], const double &fromBarTime[],
            const int fromNewest, const int fromOldest,
            const int fromWidth, const int fromHeight, DrawCurrencyStrengthRankGapCoordinates &fromCoordinates,
            const color fromPreviousFillColor) {
        bool result = true;
        bool zeroReady = false;
        int zeroY = 0;
        color fillColor = fromPreviousFillColor;
        for (int i = fromOldest - 1; i >= fromNewest; i--) {
            if (!this.isSegmentAvailable(fromGap, fromBarTime, i)) {
                fillColor = C'38,38,38';
                continue;
            }

            fillColor = this.segmentColor(fromGap[i], fromGap[i + 1], fillColor);

            int pointIndex = i - fromNewest;
            if (!fromCoordinates.points[pointIndex].valid || !fromCoordinates.points[pointIndex + 1].valid) {
                result = false;
                continue;
            }

            if (!zeroReady) {
                if (!fromCoordinates.getZeroY((datetime)fromBarTime[i], zeroY)) {
                    result = false;
                    continue;
                }

                zeroReady = true;
            }

            this.fillSegment(fromCoordinates.points[pointIndex + 1].left, fromCoordinates.points[pointIndex + 1].top,
                fromCoordinates.points[pointIndex].left, fromCoordinates.points[pointIndex].top,
                zeroY, fromWidth, fromHeight, ColorToARGB(fillColor));
        }

        return result;
    }

    /**
     * 順位差の変化に応じた色を返す。同値の場合は指定された色を引き継ぐ。
     */
    color segmentColor(const double fromNewer, const double fromOlder, const color fromFlat) const {
        if (fromNewer > fromOlder) {
            return C'0,51,51';
        }

        if (fromNewer < fromOlder) {
            return C'51,21,36';
        }

        return fromFlat;
    }

    /**
     * 可視範囲の左端へ引き継ぐ色を、保持済みの古い隣接足から求める。
     * 最初の変化または欠損で探索を止め、方向不明なら灰色を返す。
     */
    color getPreviousFillColor(const double &fromGap[], const double &fromBarTime[],
            const int fromCount, const int fromIndex) {
        if (fromIndex < 0) {
            return C'38,38,38';
        }

        for (int i = fromIndex; i < fromCount - 1; i++) {
            if (!this.isSegmentAvailable(fromGap, fromBarTime, i)) {
                break;
            }

            color changed = this.segmentColor(fromGap[i], fromGap[i + 1], clrNONE);
            if (changed != clrNONE) {
                return changed;
            }
        }

        return C'38,38,38';
    }

    /**
     * 配列範囲内の隣接2足が、順位差と時刻を比較できる状態か判定する。
     */
    bool isSegmentAvailable(const double &fromGap[], const double &fromBarTime[],
            const int fromIndex) {
        return fromGap[fromIndex] != EMPTY_VALUE && fromGap[fromIndex + 1] != EMPTY_VALUE
            && fromBarTime[fromIndex] > 0 && fromBarTime[fromIndex + 1] > 0
            && fromBarTime[fromIndex] > fromBarTime[fromIndex + 1];
    }

    /**
     * 折れ線を横1pxずつ補間し、ゼロとの間だけを塗る。
     * 線の境界とゼロの1pxを空け、明るい線と基準線を覆わない。
     */
    void fillSegment(const int fromOlderX, const int fromOlderY, const int fromNewerX,
            const int fromNewerY, const int fromZeroY, const int fromWidth,
            const int fromHeight, const uint fromColor) {
        if (fromNewerX <= fromOlderX) {
            return;
        }

        int left = MathMax(0, fromOlderX);
        int right = MathMin(fromWidth - 1, fromNewerX - 1);
        for (int i = left; i <= right; i++) {
            double fraction = (double)(i - fromOlderX) / (fromNewerX - fromOlderX);
            double lineY = fromOlderY + (fromNewerY - fromOlderY) * fraction;
            int top = fromZeroY + 1;
            int bottom = (int)MathFloor(lineY) - 1;
            if (lineY < fromZeroY) {
                top = (int)MathCeil(lineY) + 1;
                bottom = fromZeroY - 1;
            }

            top = MathMax(0, top);
            bottom = MathMin(fromHeight - 1, bottom);
            if (top <= bottom) {
                this.canvas.LineVertical(i, top, bottom, fromColor);
            }
        }
    }

    /**
     * 画像の更新または削除をイベント末尾の再描画へ集約する。
     */
    void requestRedraw() {
        if (this.redrawRequest != NULL) {
            this.redrawRequest.request();
        } else {
            ChartRedraw(this.chartId);
        }
    }
};

#endif // MSTNG_DRAW_CURRENCY_STRENGTH_RANK_GAP_FILL_MQH
