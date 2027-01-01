//+------------------------------------------------------------------+
//|                                   CurrencyStrengthRankLayout.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_CURRENCY_STRENGTH_RANK_LAYOUT_MQH
#define MSTNG_CURRENCY_STRENGTH_RANK_LAYOUT_MQH

#include <Mstng\Constant\ConstantCurrency.mqh>
#include <Mstng\Draw\Cache\DrawChartViewCache.mqh>
#include <Mstng\Draw\Info\DrawZigZagElliotInfoLayout.mqh>
#include <Mstng\Strength\Rank\CurrencyStrengthRankValidator.mqh>

/**
 * 順位表示の座標、予約領域と配置結果を各描画部品で共有する。
 */
class CurrencyStrengthRankLayout {
public:
    /** 描画対象チャートID。 */
    long chartId;

    /** 順位パネル専用オブジェクト名プレフィックス。 */
    string objectPrefix;

    /** パネル全体の位置設定を受け付け、同じ基準位置の再配置を省略できる場合true。 */
    bool positionsReady;

    /** 最後に全体を配置したチャート右端からの距離。 */
    int lastPositionXDistance;

    /** 最後に全体を配置したチャート上端からの距離。 */
    int lastPositionYDistance;

    /** パネル配置基準の角。 */
    ENUM_BASE_CORNER corner;

    /** チャート右端からの距離。 */
    int xDistance;

    /** 他の表示用に予約した領域が有効な場合true。 */
    bool reservedAreaEnabled;

    /** チャート左端からの予約領域左辺。 */
    int reservedLeft;

    /** チャート上端からの予約領域上辺。 */
    int reservedTop;

    /** チャート左端からの予約領域右辺。 */
    int reservedRight;

    /** チャート上端からの予約領域下辺。 */
    int reservedBottom;

    /** チャート上端からの距離。 */
    int yDistance;

    /** パネル幅。 */
    int panelWidth;

    /** パネル高さ。 */
    int panelHeight;

    /** 1位を表示するパネル上端からの位置。 */
    int rankTopOffset;

    /** 順位1段分の高さ。 */
    int rankRowHeight;

    /**
     * 表示幅と右端からの距離を初期化する。
     */
    void initialize(const int fromXDistance) {
        this.positionsReady = false;
        this.lastPositionXDistance = 0;
        this.lastPositionYDistance = 0;
        this.corner = CORNER_RIGHT_UPPER;
        this.xDistance = fromXDistance;
        if (this.xDistance < DrawZigZagElliotInfoLayout::getMinimumRightDistance()) {
            this.xDistance = DrawZigZagElliotInfoLayout::getMinimumRightDistance();
        }

        this.reservedAreaEnabled = false;
        this.reservedLeft = 0;
        this.reservedTop = 0;
        this.reservedRight = 0;
        this.reservedBottom = 0;
        this.yDistance = 0;
        this.panelWidth = DrawZigZagElliotInfoLayout::getWidth();
        this.panelHeight = 272;
        this.rankTopOffset = 69;
        this.rankRowHeight = 19;
    }

    /**
     * 他の情報欄が使用する領域を更新する。
     */
    void reserve(const int fromLeft, const int fromTop, const int fromRight, const int fromBottom) {
        this.reservedLeft = fromLeft;
        this.reservedTop = fromTop;
        this.reservedRight = fromRight;
        this.reservedBottom = fromBottom;
        this.reservedAreaEnabled = fromRight > fromLeft && fromBottom > fromTop;
    }

    /**
     * 共通情報欄の処理時間表示の下へ配置し、予約領域と重なる場合だけ下へ移す。
     * 明示された予約領域には従来の下部余白条件を適用する。
     */
    void calculateYDistance() {
        this.yDistance = DrawZigZagElliotInfoLayout::getStrengthTop();
        if (!this.reservedAreaEnabled) {
            return;
        }

        int chartHeight = (int)DrawChartViewCache::getInteger(
            this.chartId,
            CHART_HEIGHT_IN_PIXELS,
            0
        );
        if (this.reservedTop >= chartHeight
                || this.reservedBottom <= 0
                || this.yDistance >= this.reservedBottom
                || this.yDistance + this.panelHeight <= this.reservedTop) {
            return;
        }

        int chartWidth = (int)DrawChartViewCache::getInteger(this.chartId, CHART_WIDTH_IN_PIXELS, 0);
        if (chartWidth <= 0 || this.reservedLeft >= chartWidth || this.reservedRight <= 0) {
            return;
        }

        int panelLeft = chartWidth - this.xDistance - this.panelWidth;
        int panelRight = chartWidth - this.xDistance;
        if (panelLeft >= this.reservedRight || panelRight <= this.reservedLeft) {
            return;
        }

        int nextYDistance = this.reservedBottom + 8;
        // 最も上にある下部操作ボタンまでの75pxを確保する。
        int bottomControlHeight = 75;
        if (nextYDistance + this.panelHeight <= chartHeight - bottomControlHeight) {
            this.yDistance = nextYDistance;
        }
    }

    /**
     * 順位領域の上端位置を取得する。
     *
     * @return パネル上端からのY位置。
     */
    int getRankGridTopOffset() {
        return this.rankTopOffset - 3;
    }

    /**
     * 期間列の中心位置を取得する。
     *
     * @param fromLongMedium 長中期列の場合true。
     * @return パネル左端からの中心X位置。
     */
    int getColumnCenter(const bool fromLongMedium) {
        if (fromLongMedium) {
            return this.panelWidth / 4;
        }

        return this.panelWidth * 3 / 4;
    }

    /**
     * 指定順位のパネル上端からの位置を取得する。
     *
     * @param fromRank 1位から8位。
     * @return 順位に対応するY位置。
     */
    int getRankTopOffset(const int fromRank) {
        return this.rankTopOffset + (fromRank - 1) * this.rankRowHeight;
    }

    /**
     * M5時刻のパネル上端からの位置を取得する。
     *
     * @return M5時刻のY位置。
     */
    int getM5BarTimeTopOffset() {
        return this.rankTopOffset + 8 * this.rankRowHeight + 3;
    }

    /**
     * M5時刻の値を時計と同じ左位置へ揃える。
     *
     * @return M5時刻のX位置。
     */
    int getM5BarTimeLeftOffset() {
        return DrawZigZagElliotInfoLayout::getTimeValueLeftOffset();
    }

    /**
     * 投票ウェイト方式の値を時計と同じ左位置へ揃える。
     *
     * @return 投票ウェイト方式のX位置。
     */
    int getModeBadgeLeftOffset() {
        return DrawZigZagElliotInfoLayout::getTimeValueLeftOffset();
    }

    /**
     * 投票ウェイト方式をM5時刻の次の行へ配置する。
     *
     * @return 投票ウェイト方式のY位置。
     */
    int getModeBadgeTopOffset() {
        return this.getM5BarTimeTopOffset() + 24;
    }

    /**
     * 表示可能な通貨順位か判定する。
     *
     * @param fromRank 通貨順位。
     * @return 1位から8位の場合true。
     */
    bool isValidRank(const int fromRank) {
        return CurrencyStrengthRankValidator::isValidRank(fromRank);
    }
};

#endif // MSTNG_CURRENCY_STRENGTH_RANK_LAYOUT_MQH
