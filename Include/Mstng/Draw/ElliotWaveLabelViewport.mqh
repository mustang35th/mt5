//+------------------------------------------------------------------+
//|                                      ElliotWaveLabelViewport.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DRAW_ELLIOT_WAVE_LABEL_VIEWPORT_MQH
#define MSTNG_DRAW_ELLIOT_WAVE_LABEL_VIEWPORT_MQH

/**
 * 1回の描画で実測した画面外の波動点を、同じチャートの全時間足で共有する。
 * 時刻順にX座標が増えることだけを利用し、休場や欠測をまたぐ時間差から距離を推定しない。
 */
class ElliotWaveLabelViewport {
public:
    /**
     * スクロール・拡大縮小前の座標を次の描画に持ち越さない。
     */
    void reset() {
        this.leftTime = 0;
        this.leftX = 0;
        this.rightTime = 0;
    }

    /**
     * 右画面外と確認した最も早い時刻を記録する。
     */
    void rememberRight(const datetime fromTime) {
        if (fromTime > 0 && (this.rightTime == 0 || fromTime < this.rightTime)) {
            this.rightTime = fromTime;
        }
    }

    /**
     * 右画面外の基準点と同時刻以降なら文字列生成も省略できる。
     */
    bool isOutsideRight(const datetime fromTime) const {
        return this.rightTime > 0 && fromTime >= this.rightTime;
    }

    /**
     * 左側で文字全体が隠れた実測点のうち、最も新しい時刻を保持する。
     */
    void rememberLeft(const datetime fromTime, const int fromX) {
        if (fromTime > this.leftTime && fromX < 0) {
            this.leftTime = fromTime;
            this.leftX = fromX;
        }
    }

    /**
     * 実測点以前のX座標の上限を返す。0なら個別の座標変換が必要。
     * 上限は文字幅の照合専用とし、描画位置には使用しない。
     */
    int getLeftLimitX(const datetime fromTime) const {
        if (fromTime > 0 && fromTime <= this.leftTime) {
            return this.leftX;
        }

        return 0;
    }

private:
    /** 左画面外の実測時刻。 */
    datetime leftTime;

    /** 左画面外の実測X座標。 */
    int leftX;

    /** 右画面外の実測時刻。 */
    datetime rightTime;
};

#endif
