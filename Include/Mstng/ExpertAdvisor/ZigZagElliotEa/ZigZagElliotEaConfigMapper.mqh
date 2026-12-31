//+------------------------------------------------------------------+
//|                                   ZigZagElliotEaConfigMapper.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZIG_ZAG_ELLIOT_EA_CONFIG_MAPPER_MQH
#define MSTNG_ZIG_ZAG_ELLIOT_EA_CONFIG_MAPPER_MQH

#include <Mstng\ExpertAdvisor\ZigZagElliotEa\ZigZagElliotEaConfig.mqh>
#include <MstngEaCommon\Config\EaConfigInitializer.mqh>
#include <MstngM15Ea\Config\M15EaConfig.mqh>
#include <MstngM5Ea\Config\M5EaConfig.mqh>

/**
 * 統合EAの入力を各時間足の起動設定へ変換する。保護専用では新規判定を有効にしない。
 */
class ZigZagElliotEaConfigMapper {
public:
    /**
     * 入力にない順位差条件はM5EaSettingsの既定値を維持する。
     */
    static void configureM5(const ZigZagElliotEaConfig &fromConfig,
            M5EaConfig &fromTarget, M5EaSettings &fromSettings, const string fromSession, const bool fromProtectionOnly) {
        configureIntraday(fromTarget, fromSession, fromProtectionOnly);
        fromTarget.useIndicatorDirectionCorrection = !fromProtectionOnly && fromConfig.indicator.enabled;

        configureM5Trade(fromSettings, fromConfig);
        fromSettings.testerTradeStartTime = fromConfig.trade.testerTradeStartTime;
        fromSettings.initialStopLossBufferPips = fromConfig.m5.initialStopLossBufferPips;
        fromSettings.trailStopLossBufferPips = fromConfig.m5.trailStopLossBufferPips;
        fromSettings.currencyStrengthEnabled = fromConfig.indicator.currencyStrengthEnabled;
        fromSettings.currencyStrengthDatabaseFileName = fromConfig.indicator.currencyStrengthDatabaseFileName;
        fromSettings.currencyStrengthDatabaseSplitByYear = fromConfig.indicator.currencyStrengthDatabaseSplitByYear;
        fromSettings.currencyStrengthDatabaseUseCommonFolder = fromConfig.indicator.currencyStrengthDatabaseUseCommonFolder;
        fromSettings.currencyStrengthDatabaseProfile = fromConfig.indicator.currencyStrengthDatabaseProfile;
        fromSettings.currencyStrengthVoteWeightMode = fromConfig.indicator.currencyStrengthVoteWeightMode;
        if (fromProtectionOnly) {
            fromSettings.currencyStrengthEnabled = false;
        }
    }

    /**
     * 単一通貨では空のセッション、全通貨では親のセッションを設定する。
     */
    static void configureIntraday(EaConfigInitializer &fromTarget, const string fromSession,
            const bool fromProtectionOnly) {
        fromTarget.parentSessionUid = fromSession;
        fromTarget.protectionOnly = fromProtectionOnly;
    }

    /**
     * M15の保護専用起動ではエントリー設定を引き継がない。
     */
    static void configureM15(const ZigZagElliotEaConfig &fromConfig,
            M15EaConfig &fromTarget, const string fromSession, const bool fromProtectionOnly) {
        configureIntraday(fromTarget, fromSession, fromProtectionOnly);
        if (!fromProtectionOnly) {
            fromTarget.indicator = fromConfig.indicator;
        }
    }

    /**
     * H1はControllerの設定と戦略の双方に判定設定を渡す。
     */
    template<typename Controller>
    static void configureH1(const ZigZagElliotEaConfig &fromConfig,
            Controller *fromTarget, const bool fromProtectionOnly) {
        if (!fromProtectionOnly) {
            fromTarget.setIndicatorSettings(fromConfig.indicator);
        }
    }
    /**
     * 旧M5の識別にはロットと最大初期SLだけを反映し、他の設定は既定値を使う。
     */
    static bool initializeM5Protection(M5EaConfig &fromIdentity, const string fromSymbol,
            const ZigZagElliotEaConfig &fromConfig) {
        fromIdentity.protectionOnly = true;
        M5EaSettings settings;
        configureM5Trade(settings, fromConfig);

        return fromIdentity.initialize(fromSymbol, settings);
    }

    /**
     * 旧M15・H1の取引を照合するための保護専用設定を初期化する。
     */
    template<typename Identity>
    static bool initializeProtection(Identity &fromIdentity, const string fromSymbol,
            const ZigZagElliotEaConfig &fromConfig) {
        fromIdentity.protectionOnly = true;

        return fromIdentity.initialize(fromSymbol, fromConfig.trade.lotSize, fromConfig.trade.maxInitialStopLossPips);
    }

private:
    /**
     * M5の通常起動と旧取引照合に共通する取引設定を反映する。
     */
    static void configureM5Trade(M5EaSettings &fromSettings, const ZigZagElliotEaConfig &fromConfig) {
        fromSettings.lotSize = fromConfig.trade.lotSize;
        fromSettings.maxInitialStopLossPips = fromConfig.trade.maxInitialStopLossPips;
    }
};

#endif // MSTNG_ZIG_ZAG_ELLIOT_EA_CONFIG_MAPPER_MQH
