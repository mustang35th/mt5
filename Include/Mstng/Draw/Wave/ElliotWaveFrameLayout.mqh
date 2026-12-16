//+------------------------------------------------------------------+
//|                                        ElliotWaveFrameLayout.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ELLIOT_WAVE_FRAME_LAYOUT_MQH
#define MSTNG_ELLIOT_WAVE_FRAME_LAYOUT_MQH

#include <Mstng\Elliot\ElliotAll.mqh>

/**
 * 基準足からの段数に応じた波動ラベルの文字サイズと上下の配置。
 */
struct ElliotWaveFrameLayout {
    /** 基準フォントに加算するサイズ。 */
    int fontSizeIncrease;

    /** 高値側の表示間隔。 */
    double upLevel;

    /** 安値側の表示間隔。 */
    double downLevel;

    /** 上下端に収めるときの表示レーン。 */
    int edgeLane;

    /**
     * 上位3足表示を指定し、かつ3足目が存在する場合だけ3段分を確保する。
     */
    static int resolveHigherCount(ElliotAll *fromAll, const int fromCount) {
        if (fromCount == 3 && fromAll.getElliot(fromAll.marketContext.timeFrame, 3) != NULL) {
            return 3;
        }

        return 2;
    }

    /**
     * 上位足の欠落でレーンが詰まらないよう、取得件数ではなく段数から算出する。
     *
     * @param fromIndex 現在足を0とした段数
     * @param fromHigherCount 今回の描画に使う上位足数
     */
    void configure(const int fromIndex, const int fromHigherCount) {
        this.fontSizeIncrease = fromIndex * 2;
        this.edgeLane = fromHigherCount - fromIndex;
        this.upLevel = 0;
        if (fromIndex > 0) {
            this.upLevel = (double)(fromIndex + 1);
        }

        this.downLevel = (double)(fromIndex + 1) * 1.5;
        if (fromIndex == 3) {
            this.upLevel += 0.5;
            this.downLevel += 1.5;
        }
    }
};

#endif // MSTNG_ELLIOT_WAVE_FRAME_LAYOUT_MQH
