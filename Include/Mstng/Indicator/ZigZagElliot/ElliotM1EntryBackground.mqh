//+------------------------------------------------------------------+
//|                                      ElliotM1EntryBackground.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_INDICATOR_ELLIOT_M1_ENTRY_BACKGROUND_MQH
#define MSTNG_INDICATOR_ELLIOT_M1_ENTRY_BACKGROUND_MQH

/**
 * 通常版M1の背景を管理し、同一足のENTRY成立後は準備色への上書きを防ぐ。
 */
class ElliotM1EntryBackground {
public:
    /**
     * 初回のチャート設定前は未反映として扱う。
     */
    ElliotM1EntryBackground() {
        this.enabled = false;
        this.barTime = 0;
        this.entryConfirmed = false;
        this.appliedColor = clrNONE;
    }

    /**
     * 背景管理が有効なチャートを黒で初期化する。
     */
    void initialize(const string fromSymbolName, const bool fromEnabled) {
        this.symbolName = fromSymbolName;
        this.enabled = fromEnabled;
        if (this.enabled) {
            this.apply(0, clrBlack);
        }
    }

    /**
     * 背景の管理が有効か返す。
     */
    bool isEnabled() const {
        return this.enabled;
    }

    /**
     * 終了時に背景を黒へ戻し、反映済みの状態を破棄する。
     */
    void destroy() {
        if (this.enabled) {
            this.apply(0, clrBlack);
        }

        this.enabled = false;
        this.appliedColor = clrNONE;
        this.entryConfirmed = false;
        this.barTime = 0;
    }

    /**
     * 現在のM1足だけに判定結果を反映する。
     */
    void update(const datetime fromBarTime, const bool fromIsBuy,
            const bool fromIsPreparing, const bool fromIsEntry) {
        if (!this.enabled) {
            return;
        }

        datetime currentBarTime = iTime(this.symbolName, PERIOD_M1, 0);
        if (fromBarTime <= 0 || fromBarTime != currentBarTime) {
            this.expire(currentBarTime);

            return;
        }

        if (this.barTime == fromBarTime && this.entryConfirmed) {
            return;
        }

        color backgroundColor = clrBlack;
        if (fromIsEntry) {
            backgroundColor = clrMaroon;
            if (fromIsBuy) {
                backgroundColor = clrMidnightBlue;
            }
        } else if (fromIsPreparing) {
            backgroundColor = C'64,0,0';
            if (fromIsBuy) {
                backgroundColor = C'12,12,56';
            }
        }

        this.apply(fromBarTime, backgroundColor, fromIsEntry);
    }

    /**
     * 新足に切り替わったら、次の判定を待つ間の背景を黒に戻す。
     */
    void expire(datetime fromCurrentBarTime = 0) {
        if (!this.enabled || this.appliedColor == clrBlack) {
            return;
        }

        if (fromCurrentBarTime == 0) {
            fromCurrentBarTime = iTime(this.symbolName, PERIOD_M1, 0);
        }

        if (this.barTime != fromCurrentBarTime || this.appliedColor == clrNONE) {
            this.apply(0, clrBlack);
        }
    }

private:
    /** 背景の管理対象銘柄。 */
    string symbolName;

    /** 通常版M1で背景を管理する場合true。 */
    bool enabled;

    /** 最後に背景を反映したM1足。 */
    datetime barTime;

    /** 対象足でENTRY背景を反映済みの場合true。 */
    bool entryConfirmed;

    /** チャートへ反映済みの色。 */
    color appliedColor;

    /**
     * 対象時刻を更新し、色が変わった場合だけチャートへ反映する。
     */
    void apply(const datetime fromBarTime, const color fromColor, const bool fromEntry = false) {
        if (this.appliedColor != fromColor) {
            if (!ChartSetInteger(0, CHART_COLOR_BACKGROUND, fromColor)) {
                return;
            }

            this.appliedColor = fromColor;
        }

        this.barTime = fromBarTime;
        this.entryConfirmed = fromEntry;
    }

};

#endif // MSTNG_INDICATOR_ELLIOT_M1_ENTRY_BACKGROUND_MQH
