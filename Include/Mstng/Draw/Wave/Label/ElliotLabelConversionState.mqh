//+------------------------------------------------------------------+
//|                                   ElliotLabelConversionState.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ELLIOT_LABEL_CONVERSION_STATE_MQH
#define MSTNG_ELLIOT_LABEL_CONVERSION_STATE_MQH

/**
 * 描画全体の逆変換再試行回数と、時間足ごとの変換失敗を別々に管理する。
 */
class ElliotLabelConversionState {
public:
    /**
     * 描画開始時またはキャッシュ破棄時に再試行を許可する。
     */
    void reset(const bool fromFailed) {
        this.failedAttempts = 0;
        this.conversionFailed = fromFailed;
    }

    /**
     * 時間足を切り替えても同一座標の失敗回数は保持する。
     */
    void beginFrame(const bool fromInvalidView) {
        this.conversionFailed = fromInvalidView;
    }

    /**
     * 現在の時間足で変換に失敗したことを記録する。
     */
    void markFailure() {
        this.conversionFailed = true;
    }

    /**
     * 描画結果を再利用できない場合にtrueを返す。
     */
    bool hasFailure() const { return this.conversionFailed; }

    /**
     * 同一座標の連続失敗後は次の描画まで逆変換を省略する。
     */
    bool shouldSkip(const int fromX, const int fromTargetY) {
        if (this.failedAttempts >= 2 && this.failedX == fromX && this.failedY == fromTargetY) {
            this.markFailure();

            return true;
        }

        return false;
    }

    /**
     * 逆変換自体の成否を記録する。サブウィンドウでの成功も連続失敗を解除する。
     */
    void recordInverse(const bool fromConverted, const int fromX, const int fromTargetY) {
        if (fromConverted) {
            this.failedAttempts = 0;

            return;
        }

        if (this.failedAttempts == 0 || this.failedX != fromX || this.failedY != fromTargetY) {
            this.failedAttempts = 0;
            this.failedX = fromX;
            this.failedY = fromTargetY;
        }

        this.failedAttempts++;
    }

private:
    /** 今回の描画中に座標を確定できなかった場合true。 */
    bool conversionFailed;

    /** 同一描画内で逆変換に失敗したX座標。 */
    int failedX;

    /** 同一描画内で逆変換に失敗したY座標。 */
    int failedY;

    /** 同一座標での連続失敗回数。次の描画では再試行する。 */
    int failedAttempts;
};

#endif // MSTNG_ELLIOT_LABEL_CONVERSION_STATE_MQH
