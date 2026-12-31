//+------------------------------------------------------------------+
//|                                          DrawChartTextBounds.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DRAW_CHART_TEXT_BOUNDS_MQH
#define MSTNG_DRAW_CHART_TEXT_BOUNDS_MQH

#include <Mstng\Common\DrawSyncTiming.mqh>
#include <Mstng\Draw\Cache\DrawChartViewCache.mqh>
#include <Mstng\Draw\Wave\Label\ElliotLabelPositionCache.mqh>
#include <Mstng\Draw\Wave\WaveDrawTiming.mqh>

/**
 * 同一時間足の連続した文字描画で、取得済みの画面情報と計測用フォントを共用する。
 * 描画の開始ごとに生成し、途中で別の計測用フォントを設定する処理とは共用しない。
 */
class DrawChartTextContext {
public:
    /** 波動ラベルの描画間で共有する座標。その他の文字描画ではNULL。 */
    ElliotLabelPositionCache *labelPositions;

    /** 波動点の参照元時間足。座標と上下移動量を時間足ごとに照合する。 */
    ENUM_TIMEFRAMES labelTimeFrame;

    /** 直前のfitTimeで実測したアンカーから右端までの幅。未計測は0。 */
    int measuredRightWidth;

    /** 取得済みのチャート幅。 */
    long chartWidth;

    /** 取得済みのメインチャート高さ。 */
    long chartHeight;

    /** 取得済みの表示価格下限。 */
    double priceMin;

    /** 取得済みの表示価格上限。 */
    double priceMax;

    /** 表示価格範囲の取得に成功したときの1ピクセル当たりの価格幅。 */
    double pricePerPixel;

    /**
     * 画面情報とフォントを未取得として初期化する。
     */
    DrawChartTextContext() {
        this.labelPositions = NULL;
        this.labelTimeFrame = PERIOD_CURRENT;
        this.pointIndex = -1;
        this.measuredRightWidth = 0;
        this.chartWidth = 0;
        this.chartHeight = 0;
        this.priceMin = 0.0;
        this.priceMax = 0.0;
        this.pricePerPixel = 0.0;
        this.chartWidthReady = false;
        this.chartHeightReady = false;
        this.priceRangeReady = false;
        this.pointReady = false;
        this.fontReady = false;
        this.font = "";
        this.fontSize = 0;
    }

    /**
     * チャート幅を必要時に取得する。失敗時は次回に再試行する。
     */
    bool loadChartWidth() {
        if (!this.chartWidthReady) {
            this.chartWidthReady = DrawChartViewCache::getInteger(0, CHART_WIDTH_IN_PIXELS, 0, this.chartWidth);
        }

        return this.chartWidthReady;
    }

    /**
     * メインチャート高さを必要時に取得する。失敗時は次回に再試行する。
     */
    bool loadChartHeight() {
        if (!this.chartHeightReady) {
            this.chartHeightReady = DrawChartViewCache::getInteger(0, CHART_HEIGHT_IN_PIXELS, 0, this.chartHeight)
                && this.chartHeight > 0;
        }

        return this.chartHeightReady;
    }

    /**
     * 価格換算に必要な高さと表示価格範囲を取得する。成功値だけを保持する。
     */
    bool loadPriceRange() {
        if (this.priceRangeReady) {
            return true;
        }

        if (this.labelPositions != NULL
                && this.labelPositions.getPriceRange(this.chartHeight, this.priceMin, this.priceMax)) {
            this.chartHeightReady = true;
        } else {
            if (!this.loadChartHeight() || this.chartHeight <= 1) {
                this.chartHeightReady = false;

                return false;
            }

            if (!DrawChartViewCache::getDouble(0, CHART_PRICE_MIN, 0, this.priceMin)
                    || !DrawChartViewCache::getDouble(0, CHART_PRICE_MAX, 0, this.priceMax)
                    || this.priceMax <= this.priceMin) {
                return false;
            }
        }

        this.pricePerPixel = (this.priceMax - this.priceMin) / ((double)this.chartHeight - 1.0);
        this.priceRangeReady = true;

        return true;
    }

    /**
     * 親情報の表示判定と上下位置の計算に同じ波動点の座標を使う。
     * 失敗した座標は保持せず、次の呼び出しで再取得する。
     */
    bool loadPoint(const datetime fromTime, const double fromPrice, int &fromX, int &fromY) {
        if (!this.pointReady || this.pointTime != fromTime || this.pointPrice != fromPrice) {
            if (this.labelPositions != NULL) {
                this.pointReady = this.labelPositions.project(fromTime, fromPrice,
                    this.pointX, this.pointY, this.pointIndex, this.labelTimeFrame);
            } else {
                this.pointReady = DrawSyncTiming::project(0, 0, fromTime, fromPrice, this.pointX, this.pointY);
            }

            if (!this.pointReady) {
                return false;
            }

            this.pointTime = fromTime;
            this.pointPrice = fromPrice;
        }

        fromX = this.pointX;
        fromY = this.pointY;

        return true;
    }

    /**
     * 直前に取得した波動点を上下に移動し、端の補正前の価格を返す。
     */
    bool loadOffsetPrice(const int fromDistance, double &fromPrice) {
        if (!this.pointReady) {
            return false;
        }

        if (this.labelPositions != NULL) {
            return this.labelPositions.offsetPrice(this.pointIndex, this.pointX, this.pointY, fromDistance, fromPrice);
        }

        int window = 0;
        datetime time = 0;

        return DrawSyncTiming::inverse(0, this.pointX, this.pointY + fromDistance, window, time, fromPrice);
    }

    /**
     * 上下位置の補正で価格が変わっても同じ時刻のX座標は変わらない。
     * 波動点の取得失敗時やEMAラベルでは表示価格から座標を取得する。
     */
    bool loadAnchorX(const datetime fromTime, const double fromPrice, int &fromX) {
        if (this.pointReady && this.pointTime == fromTime) {
            fromX = this.pointX;

            return true;
        }

        int ignoredY = 0;

        return DrawSyncTiming::project(0, 0, fromTime, fromPrice, fromX, ignoredY);
    }

    /**
     * 同じ計測用フォントの設定を省略する。設定に失敗した場合は再試行する。
     *
     * @param fromFont フォント名。
     * @param fromFontSize 文字サイズ。
     */
    bool prepareFont(const string fromFont, const int fromFontSize) {
        if (this.fontReady && this.font == fromFont && this.fontSize == fromFontSize) {
            return true;
        }

        this.fontReady = false;
        if (!TextSetFont(fromFont, -fromFontSize * 10)) {
            return false;
        }

        this.font = fromFont;
        this.fontSize = fromFontSize;
        this.fontReady = true;

        return true;
    }

private:
    /** チャート幅の取得済みフラグ。 */
    bool chartWidthReady;

    /** メインチャート高さの取得済みフラグ。 */
    bool chartHeightReady;

    /** 有効な表示価格範囲の取得済みフラグ。 */
    bool priceRangeReady;

    /** 同一描画内の直前の波動点を座標変換できた場合true。 */
    bool pointReady;

    /** 描画間で座標を照合する添字。未使用の場合は-1。 */
    int pointIndex;

    /** 波動点の時刻。 */
    datetime pointTime;

    /** 上下位置の補正前の価格。 */
    double pointPrice;

    /** 波動点の横位置。 */
    int pointX;

    /** 波動点の縦位置。 */
    int pointY;

    /** 計測用フォントの設定済みフラグ。 */
    bool fontReady;

    /** 設定済みの計測用フォント名。 */
    string font;

    /** 設定済みの計測用文字サイズ。 */
    int fontSize;
};

/**
 * 価格を変えず、チャート文字の表示時刻だけを右側の予約領域から左へ寄せる。
 */
class DrawChartTextBounds {
public:
    /**
     * 最新足が横方向の画面内にある場合だけ、右側情報欄を避ける補正を使用する。
     * 表示価格範囲の中間値で横位置を調べ、取得失敗時は従来の補正を維持する。
     *
     * @param fromSymbolName チャートの銘柄。
     * @param fromTimeFrame チャートの時間足。
     * @param fromPositions 波動描画時の表示条件。取得できない場合は結果を持ち越さない。
     * @return 最新表示、または表示状態を判定できない場合true。
     */
    static bool shouldAdjustRightBoundary(
        const string fromSymbolName,
        const ENUM_TIMEFRAMES fromTimeFrame,
        ElliotLabelPositionCache *fromPositions = NULL
    ) {
        // 上位足を含む全ラベルに共通の右端判定。スクロール・履歴更新時は再投影する。
        static string previousView = "";
        static long previousRevision = -1;
        static bool previousResult = true;
        string view = "";
        if (fromPositions != NULL && fromSymbolName == _Symbol && fromTimeFrame == _Period) {
            view = fromPositions.getFrameView();
        }

        long revision = DrawChartViewCache::getRangeRevision();
        if (view != "" && view == previousView && revision == previousRevision) {
            return previousResult;
        }

        previousView = "";
        datetime latestBarTime = DrawChartViewCache::barTime(fromSymbolName, fromTimeFrame, 0);
        DrawChartTextContext drawContext;
        if (latestBarTime <= 0 || !drawContext.loadChartWidth() || drawContext.chartWidth <= 0
                || !drawContext.loadPriceRange()) {
            return true;
        }

        double middlePrice = drawContext.priceMin + (drawContext.priceMax - drawContext.priceMin) / 2.0;
        int latestBarX = 0;
        int latestBarY = 0;
        if (!DrawSyncTiming::project(0, 0, latestBarTime, middlePrice, latestBarX, latestBarY)) {
            return true;
        }

        previousView = view;
        previousRevision = revision;
        previousResult = latestBarX >= 0 && latestBarX < drawContext.chartWidth;

        return previousResult;
    }

    /**
     * 文字の右端が予約領域へ入る場合だけ表示時刻を左へ補正する。
     * 座標の丸め後も境界内にあることを確認し、成功時だけ時刻を更新する。
     *
     * @param fromTime 元の表示時刻。成功時は補正後の表示時刻。
     * @param fromPrice 変更しない表示価格。
     * @param fromText 表示文字。
     * @param fromFont フォント名。
     * @param fromFontSize 文字サイズ。
     * @param fromReservedRightWidth チャート右端から確保する幅。0は補正しない。
     * @param fromCenterAnchor 中央アンカーの場合true、左アンカーの場合false。
     * @return 補正不要、または境界内の表示時刻を取得できた場合true。
     */
    static bool fitTime(
        datetime &fromTime,
        const double fromPrice,
        const string fromText,
        const string fromFont,
        const int fromFontSize,
        const int fromReservedRightWidth,
        const bool fromCenterAnchor
    ) {
        DrawChartTextContext drawContext;

        return fitTime(fromTime, fromPrice, fromText, fromFont, fromFontSize,
            fromReservedRightWidth, fromCenterAnchor, drawContext);
    }

    /**
     * 同じ描画内の画面情報と計測用フォントを共用し、表示時刻を補正する。
     *
     * @param fromTime 元の表示時刻。成功時は補正後の表示時刻。
     * @param fromPrice 変更しない表示価格。
     * @param fromText 表示文字。
     * @param fromFont フォント名。
     * @param fromFontSize 文字サイズ。
     * @param fromReservedRightWidth チャート右端から確保する幅。0は補正しない。
     * @param fromCenterAnchor 中央アンカーの場合true、左アンカーの場合false。
     * @param fromContext 呼び出し間で別の計測用フォントを設定しない描画用情報。
     * @param fromHideRightOutsideAnchor 右端補正時、元の基準位置が画面右端以上なら非表示にする。
     * @param fromAdjustRightBoundary falseの場合、右画面外の除外だけ行い、表示時刻を補正しない。
     * @param fromTiming エリオットラベルの文字計測を右端補正から分ける場合の計測先。
     * @return 補正不要、または境界内の表示時刻を取得できた場合true。
     */
    static bool fitTime(
        datetime &fromTime,
        const double fromPrice,
        const string fromText,
        const string fromFont,
        const int fromFontSize,
        const int fromReservedRightWidth,
        const bool fromCenterAnchor,
        DrawChartTextContext &fromContext,
        const bool fromHideRightOutsideAnchor = false,
        const bool fromAdjustRightBoundary = true,
        WaveDrawTiming *fromTiming = NULL
    ) {
        fromContext.measuredRightWidth = 0;
        if (fromReservedRightWidth <= 0 || fromText == "") {
            return true;
        }

        int originalX = 0;
        if (!fromContext.loadChartWidth() || !fromContext.loadAnchorX(fromTime, fromPrice, originalX)) {
            return false;
        }

        if (fromHideRightOutsideAnchor && originalX >= fromContext.chartWidth) {
            return false;
        }

        if (!fromAdjustRightBoundary) {
            return true;
        }

        WaveDrawTiming::markLabel(fromTiming, waveLabelRight);
        uint textWidth = 0;
        uint textHeight = 0;
        bool measured = fromContext.prepareFont(fromFont, fromFontSize)
            && TextGetSize(fromText, textWidth, textHeight) && textWidth > 0;
        WaveDrawTiming::markLabel(fromTiming, waveLabelMeasure);
        if (!measured) {
            return false;
        }

        // フォントの描画端とピクセル変換の丸めに余裕を持たせる。
        int rightWidth = (int)textWidth + 2;
        int leftWidth = 0;
        if (fromCenterAnchor) {
            rightWidth = ((int)textWidth + 1) / 2 + 2;
            leftWidth = (int)textWidth / 2 + 2;
        }

        fromContext.measuredRightWidth = rightWidth;
        int maximumX = (int)fromContext.chartWidth - fromReservedRightWidth - rightWidth;
        if (originalX <= maximumX) {
            return true;
        }

        // 逆変換では時刻だけを使い、画面外の価格でもメイン画面内のY座標を参照する。
        if (!fromContext.loadChartHeight()) {
            return false;
        }

        int conversionY = (int)fromContext.chartHeight / 2;
        int targetX = maximumX;
        for (int i = 0; i < 8 && targetX >= leftWidth; i++) {
            int subwindow = 0;
            datetime adjustedTime = 0;
            double ignoredPrice = 0.0;
            int adjustedX = 0;
            int ignoredY = 0;
            if (fromContext.labelPositions != NULL) {
                if (!fromContext.labelPositions.resolveRightPosition(targetX, conversionY, fromPrice, adjustedTime, adjustedX)) {
                    return false;
                }
            } else if (!DrawSyncTiming::inverse(0, targetX, conversionY, subwindow, adjustedTime, ignoredPrice)
                    || subwindow != 0 || adjustedTime <= 0
                    || !DrawSyncTiming::project(0, 0, adjustedTime, fromPrice, adjustedX, ignoredY)) {
                return false;
            }

            if (adjustedX <= maximumX && adjustedX >= leftWidth) {
                fromTime = adjustedTime;

                return true;
            }

            if (adjustedX < leftWidth) {
                return false;
            }

            targetX -= (int)MathMax(2, 2 * (adjustedX - targetX) + 2);
        }

        return false;
    }
};

#endif
