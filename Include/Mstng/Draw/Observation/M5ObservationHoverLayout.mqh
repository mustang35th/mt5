//+------------------------------------------------------------------+
//|                                     M5ObservationHoverLayout.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_M5_OBSERVATION_HOVER_LAYOUT_MQH
#define MSTNG_M5_OBSERVATION_HOVER_LAYOUT_MQH

/**
 * 保存マーカーを覆わずに表示できるホバーの位置と大きさを求める。
 */
class M5ObservationHoverLayout {
public:
    /** パネルの幅。 */
    int panelWidth;

    /** 表示内容に応じた高さ。 */
    int panelHeight;

    /** 左端座標。 */
    int left;

    /** 上端座標。 */
    int top;

    /** 表示できる文字数の目安。 */
    int textLimit;

    /**
     * 右、左、下、上の順で配置を試し、必要なら左右の空き幅に合わせる。
     * @return 最小サイズで表示できる場合true。
     */
    bool prepare(const bool fromHasRecord, const int fromX, const int fromY,
            const int fromChartWidth, const int fromChartHeight) {
        this.panelWidth = MathMin(460, fromChartWidth - 16);
        this.panelHeight = 310;
        if (fromChartHeight < this.panelHeight + 16) {
            this.panelHeight = 220;
        }
        if (!fromHasRecord || fromChartHeight < this.panelHeight + 16) {
            this.panelHeight = 100;
        }
        if (this.panelWidth < 180 || fromChartHeight < this.panelHeight + 16) {
            return false;
        }

        this.left = fromX + 16;
        this.top = MathMax(8, MathMin(fromChartHeight - this.panelHeight - 8, fromY - 12));
        if (this.left + this.panelWidth > fromChartWidth - 8) {
            if (fromX - this.panelWidth - 16 >= 8) {
                this.left = fromX - this.panelWidth - 16;
            } else if (fromY + this.panelHeight + 16 <= fromChartHeight - 8) {
                this.left = MathMax(8, MathMin(fromChartWidth - this.panelWidth - 8, fromX - this.panelWidth / 2));
                this.top = fromY + 16;
            } else if (fromY - this.panelHeight - 16 >= 8) {
                this.left = MathMax(8, MathMin(fromChartWidth - this.panelWidth - 8, fromX - this.panelWidth / 2));
                this.top = fromY - this.panelHeight - 16;
            } else {
                int rightSpace = fromChartWidth - fromX - 24;
                int leftSpace = fromX - 24;
                this.panelWidth = MathMax(rightSpace, leftSpace);
                if (this.panelWidth < 180) {
                    return false;
                }

                if (leftSpace > rightSpace) {
                    this.left = 8;
                }
            }
        }

        this.textLimit = MathMax(8, (this.panelWidth - 20) / 12);

        return true;
    }
};

#endif // MSTNG_M5_OBSERVATION_HOVER_LAYOUT_MQH
