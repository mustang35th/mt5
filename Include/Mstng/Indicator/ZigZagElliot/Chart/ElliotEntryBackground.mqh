//+------------------------------------------------------------------+
//|                                        ElliotEntryBackground.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_INDICATOR_ELLIOT_ENTRY_BACKGROUND_MQH
#define MSTNG_INDICATOR_ELLIOT_ENTRY_BACKGROUND_MQH

#include <Mstng\ExpertAdvisor\Alert\Mtf3In3AlertResult.mqh>
#include <Mstng\ExpertAdvisor\Entry\ElliotEntryReason.mqh>

/** 買いの準備色。 */
const color ZZE_BACKGROUND_BUY_PREPARING = C'12,12,56';

/** 売りの準備色。 */
const color ZZE_BACKGROUND_SELL_PREPARING = C'64,0,0';

/** H1親波の値幅制限による見送り色。 */
const color ZZE_BACKGROUND_H1_RANGE_REJECTED = C'80,40,0';

/**
 * 今回のM1・M5アラート判定からチャート背景へ渡す表示状態。
 */
struct ElliotEntryBackgroundResult {
    /** 買い方向の場合true。 */
    bool isBuy;

    /** ZigZag確定またはGMMAの成立を待つ場合true。 */
    bool isPreparing;

    /** 今回の対象足に新規ENTRYが発生した場合true。 */
    bool isEntry;

    /** H1親波の値幅制限で今回のENTRYを見送った場合true。 */
    bool isH1RangeRejected;

    /**
     * アラート未成立時の準備方向を反映する。方向なしは背景の対象外とする。
     */
    void applyPreparation(const int fromDirection) {
        this.isPreparing = fromDirection != 0;
        this.isBuy = fromDirection > 0;
        this.isEntry = false;
        this.isH1RangeRejected = false;
    }

    /**
     * アラート時の方向とENTRY結果を反映し、準備中の表示を解除する。
     */
    void applyAlert(const Mtf3In3AlertResult &fromResult) {
        this.isPreparing = false;
        this.isBuy = fromResult.isBuy;
        this.isEntry = fromResult.isEntry;
        this.isH1RangeRejected = fromResult.isAlert && !fromResult.isEntry
            && fromResult.entryResult == ElliotEntryReason::H1_RANGE_REJECTED;
    }
};

/**
 * 通常版M1・M5の背景を管理し、同一足のENTRY成立・H1値幅見送りを保持する。
 */
class ElliotEntryBackground {
public:
    /**
     * 初回のチャート設定前は未反映として扱う。
     */
    ElliotEntryBackground() {
        this.enabled = false;
        this.barTime = 0;
        this.decisionConfirmed = false;
        this.appliedColor = clrNONE;
    }

    /**
     * 通常版のM1・M5だけを対象とし、テスターではビジュアル実行時だけ背景色を管理する。
     */
    static bool supportsChart(const ENUM_TIMEFRAMES fromTimeFrame, const bool fromTester) {
        return (fromTimeFrame == PERIOD_M1 || fromTimeFrame == PERIOD_M5)
            && MQLInfoString(MQL_PROGRAM_NAME) == "ZigZagElliot"
            && (!fromTester || MQLInfoInteger(MQL_VISUAL_MODE));
    }

    /**
     * 背景管理が有効なチャートを黒で初期化する。
     */
    void initialize(const string fromSymbolName, const bool fromEnabled, const ENUM_TIMEFRAMES fromTimeFrame) {
        this.symbolName = fromSymbolName;
        this.timeFrame = fromTimeFrame;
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
        this.decisionConfirmed = false;
        this.barTime = 0;
    }

    /**
     * 現在のチャート足だけに判定結果を反映する。
     */
    void update(const datetime fromBarTime, const ElliotEntryBackgroundResult &fromResult) {
        if (!this.enabled) {
            return;
        }

        datetime currentBarTime = iTime(this.symbolName, this.timeFrame, 0);
        if (fromBarTime <= 0 || fromBarTime != currentBarTime) {
            this.expire(currentBarTime);

            return;
        }

        if (this.barTime == fromBarTime && this.decisionConfirmed) {
            return;
        }

        this.apply(fromBarTime, this.resolveColor(fromResult), fromResult.isEntry || fromResult.isH1RangeRejected);
    }

    /**
     * 新足に切り替わったら、次の判定を待つ間の背景を黒に戻す。
     */
    void expire(datetime fromCurrentBarTime = 0) {
        if (!this.enabled || this.appliedColor == clrBlack) {
            return;
        }

        if (fromCurrentBarTime == 0) {
            fromCurrentBarTime = iTime(this.symbolName, this.timeFrame, 0);
        }

        if (this.barTime != fromCurrentBarTime || this.appliedColor == clrNONE) {
            this.apply(0, clrBlack);
        }
    }

private:
    /** 背景の管理対象銘柄。 */
    string symbolName;

    /** 新足の判定に使うチャート時間足。 */
    ENUM_TIMEFRAMES timeFrame;

    /** 通常版M1・M5で背景を管理する場合true。 */
    bool enabled;

    /** 最後に背景を反映したチャート足。 */
    datetime barTime;

    /** 対象足でENTRY成立またはH1値幅見送りを反映済みの場合true。 */
    bool decisionConfirmed;

    /** チャートへ反映済みの色。 */
    color appliedColor;

    /**
     * 準備色・ENTRY色は売買方向別、H1値幅による見送りは両方向とも暗いオレンジとする。
     */
    color resolveColor(const ElliotEntryBackgroundResult &fromResult) {
        if (fromResult.isEntry) {
            if (fromResult.isBuy) {
                return clrMidnightBlue;
            }

            return clrMaroon;
        }

        if (fromResult.isH1RangeRejected) {
            return ZZE_BACKGROUND_H1_RANGE_REJECTED;
        }

        if (fromResult.isPreparing) {
            if (fromResult.isBuy) {
                return ZZE_BACKGROUND_BUY_PREPARING;
            }

            return ZZE_BACKGROUND_SELL_PREPARING;
        }

        return clrBlack;
    }

    /**
     * 対象時刻を更新し、色が変わった場合だけチャートへ反映する。
     */
    void apply(const datetime fromBarTime, const color fromColor, const bool fromConfirmed = false) {
        if (this.appliedColor != fromColor) {
            if (!ChartSetInteger(0, CHART_COLOR_BACKGROUND, fromColor)) {
                return;
            }

            this.appliedColor = fromColor;
        }

        this.barTime = fromBarTime;
        this.decisionConfirmed = fromConfirmed;
    }

};

#endif // MSTNG_INDICATOR_ELLIOT_ENTRY_BACKGROUND_MQH
