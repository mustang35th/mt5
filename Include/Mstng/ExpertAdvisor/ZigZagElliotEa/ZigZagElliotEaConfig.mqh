//+------------------------------------------------------------------+
//|                                         ZigZagElliotEaConfig.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZIG_ZAG_ELLIOT_EA_CONFIG_MQH
#define MSTNG_ZIG_ZAG_ELLIOT_EA_CONFIG_MQH

#include <MstngEaCommon\Config\EaConfigInitializer.mqh>
#include <MstngEaCommon\Config\EaIndicatorSettings.mqh>
#include <MstngM15Ea\Config\M15EaConfig.mqh>
#include <MstngM5Ea\Config\M5EaConfig.mqh>

/** 引継ぎ配列とController生成で共有する時間足の順序。 */
enum ZigZagElliotEaFrameIndex {
    zigZagEaM5,
    zigZagEaM15,
    zigZagEaH1,
    zigZagEaFrameCount
};

/**
 * 対応時間足と引継ぎ配列の位置を相互に変換する。
 */
class ZigZagElliotEaPeriods {
public:
    /**
     * 未対応の添字では対象足を選択しない。
     */
    static ENUM_TIMEFRAMES periodAt(const int fromIndex) {
        switch (fromIndex) {
            case zigZagEaM5:
                return PERIOD_M5;
            case zigZagEaM15:
                return PERIOD_M15;
            case zigZagEaH1:
                return PERIOD_H1;
        }

        return PERIOD_CURRENT;
    }

    /**
     * 対応しない時間足は-1を返す。
     */
    static int indexOf(const ENUM_TIMEFRAMES fromPeriod) {
        for (int i = 0; i < zigZagEaFrameCount; i++) {
            if (periodAt(i) == fromPeriod) {
                return i;
            }
        }

        return -1;
    }
};

/**
 * 対象銘柄の範囲。全通貨の起動は明示的に選択する。
 */
enum ZigZagElliotEaScope {
    ZIGZAG_ELLIOT_CHART_SYMBOL = 0, // チャート通貨
    ZIGZAG_ELLIOT_ALL_SYMBOLS = 1   // 全28通貨
};

/**
 * すべての時間足に同じ値を渡す取引設定。
 */
struct ZigZagElliotEaTradeSettings {
    /** 固定ロット。 */
    double lotSize;

    /** 許容する最大初期SL幅。 */
    double maxInitialStopLossPips;

    /** Testerだけで使用する売買開始日時。0は日時制限なし。 */
    datetime testerTradeStartTime;
};

/**
 * M5のSLの入力。
 */
struct ZigZagElliotEaM5Settings {
    /** 初期SLのZigZag基準点からの余白。 */
    double initialStopLossBufferPips;

    /** トレイルSLの確定ZigZagからの余白。 */
    double trailStopLossBufferPips;
};

/**
 * 統合EAの入力を戦略別に保持する。
 */
struct ZigZagElliotEaConfig {
    /** 共通取引設定。 */
    ZigZagElliotEaTradeSettings trade;

    /** 通常版のエントリー条件と順位DBの参照先。 */
    EaIndicatorSettings indicator;

    /** M5専用の入力。 */
    ZigZagElliotEaM5Settings m5;

    /**
     * 入力にない順位差条件はM5EaSettingsの既定値を維持する。
     */
    void configureM5(M5EaSettings &fromSettings, const bool fromProtectionOnly) const {
        fromSettings.lotSize = this.trade.lotSize;
        fromSettings.maxInitialStopLossPips = this.trade.maxInitialStopLossPips;
        fromSettings.testerTradeStartTime = this.trade.testerTradeStartTime;
        fromSettings.initialStopLossBufferPips = this.m5.initialStopLossBufferPips;
        fromSettings.trailStopLossBufferPips = this.m5.trailStopLossBufferPips;
        fromSettings.currencyStrengthEnabled = this.indicator.currencyStrengthEnabled;
        fromSettings.currencyStrengthDatabaseFileName = this.indicator.currencyStrengthDatabaseFileName;
        fromSettings.currencyStrengthDatabaseSplitByYear = this.indicator.currencyStrengthDatabaseSplitByYear;
        fromSettings.currencyStrengthDatabaseUseCommonFolder = this.indicator.currencyStrengthDatabaseUseCommonFolder;
        fromSettings.currencyStrengthDatabaseProfile = this.indicator.currencyStrengthDatabaseProfile;
        fromSettings.currencyStrengthVoteWeightMode = this.indicator.currencyStrengthVoteWeightMode;
        if (fromProtectionOnly) {
            fromSettings.currencyStrengthEnabled = false;
        }
    }

    /**
     * 単一通貨では空のセッション、全通貨では親のセッションを設定する。
     */
    void configureIntraday(EaConfigInitializer &fromTarget, const string fromSession,
            const bool fromProtectionOnly) const {
        fromTarget.parentSessionUid = fromSession;
        fromTarget.protectionOnly = fromProtectionOnly;
    }

    /**
     * M15の保護専用起動ではエントリー設定を引き継がない。
     */
    void configureM15(M15EaConfig &fromTarget, const string fromSession, const bool fromProtectionOnly) const {
        this.configureIntraday(fromTarget, fromSession, fromProtectionOnly);
        if (!fromProtectionOnly) {
            fromTarget.indicator = this.indicator;
        }
    }

    /**
     * H1はControllerの設定と戦略の双方に判定設定を渡す。
     */
    template<typename Controller>
    void configureH1(Controller *fromTarget, const bool fromProtectionOnly) const {
        if (!fromProtectionOnly) {
            fromTarget.setIndicatorSettings(this.indicator);
        }
    }
};

#endif // MSTNG_ZIG_ZAG_ELLIOT_EA_CONFIG_MQH
