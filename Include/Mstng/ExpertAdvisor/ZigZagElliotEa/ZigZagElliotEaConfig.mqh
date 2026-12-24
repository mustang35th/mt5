//+------------------------------------------------------------------+
//|                                         ZigZagElliotEaConfig.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZIG_ZAG_ELLIOT_EA_CONFIG_MQH
#define MSTNG_ZIG_ZAG_ELLIOT_EA_CONFIG_MQH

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
 * M5のSLと通貨強弱の入力。
 */
struct ZigZagElliotEaM5Settings {
    /** 初期SLのZigZag基準点からの余白。 */
    double initialStopLossBufferPips;

    /** トレイルSLの確定ZigZagからの余白。 */
    double trailStopLossBufferPips;

    /** 通貨強弱をエントリー条件として使用する場合true。 */
    bool currencyStrengthEnabled;

    /** 通貨強弱順位を参照するDB名。 */
    string currencyStrengthDatabaseFileName;

    /** 年別の通貨強弱DBを参照する場合true。 */
    bool currencyStrengthDatabaseSplitByYear;

    /** 通貨強弱DBをCommonから読む場合true。 */
    bool currencyStrengthDatabaseUseCommonFolder;

    /** 通貨強弱のLIVE・TESTER参照元。 */
    CurrencyStrengthRankDatabaseProfile currencyStrengthDatabaseProfile;

    /** 通貨強弱の票重み付け方式。 */
    CurrencyStrengthVoteWeightMode currencyStrengthVoteWeightMode;
};

/**
 * M15の方向補正とFE上限の入力。
 */
struct ZigZagElliotEaM15Settings {
    /** M15の上位足補正。 */
    bool directionCorrectionEnabled;

    /** M15判定時のH4 FE上限。 */
    double h4Limit;

    /** M15判定時のH1 FE上限。 */
    double h1Limit;
};

/**
 * 統合EAの入力を戦略別に保持する。
 */
struct ZigZagElliotEaConfig {
    /** 共通取引設定。 */
    ZigZagElliotEaTradeSettings trade;

    /** M5専用の入力。 */
    ZigZagElliotEaM5Settings m5;

    /** M15専用の入力。 */
    ZigZagElliotEaM15Settings m15;

    /**
     * 入力にない順位差条件はM5EaSettingsの既定値を維持する。
     */
    void configureM5(M5EaSettings &fromSettings, const bool fromProtectionOnly) const {
        fromSettings.lotSize = this.trade.lotSize;
        fromSettings.maxInitialStopLossPips = this.trade.maxInitialStopLossPips;
        fromSettings.testerTradeStartTime = this.trade.testerTradeStartTime;
        fromSettings.initialStopLossBufferPips = this.m5.initialStopLossBufferPips;
        fromSettings.trailStopLossBufferPips = this.m5.trailStopLossBufferPips;
        fromSettings.currencyStrengthEnabled = this.m5.currencyStrengthEnabled;
        fromSettings.currencyStrengthDatabaseFileName = this.m5.currencyStrengthDatabaseFileName;
        fromSettings.currencyStrengthDatabaseSplitByYear = this.m5.currencyStrengthDatabaseSplitByYear;
        fromSettings.currencyStrengthDatabaseUseCommonFolder = this.m5.currencyStrengthDatabaseUseCommonFolder;
        fromSettings.currencyStrengthDatabaseProfile = this.m5.currencyStrengthDatabaseProfile;
        fromSettings.currencyStrengthVoteWeightMode = this.m5.currencyStrengthVoteWeightMode;
        if (fromProtectionOnly) {
            fromSettings.currencyStrengthEnabled = false;
        }
    }
};

#endif // MSTNG_ZIG_ZAG_ELLIOT_EA_CONFIG_MQH
