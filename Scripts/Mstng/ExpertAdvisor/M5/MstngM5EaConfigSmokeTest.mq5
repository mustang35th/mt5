//+------------------------------------------------------------------+
//|                                     MstngM5EaConfigSmokeTest.mq5 |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#property strict

#include <Mstng\Indicator\ZigZagElliot\ZigZagElliotConfig.mqh>
#include <MstngM5Ea\Config\M5EaConfig.mqh>

/** Number of failed checks. */
int failureCount = 0;

/**
 * Record validation results without an account connection or order request.
 */
void verify(const bool fromPassed, const string fromName) {
    if (!fromPassed) {
        failureCount++;
        Print("ERROR MstngM5EaConfigSmokeTest ", fromName);
    }
}

/**
 * Every configurable behavior must affect the persisted configuration hash.
 */
void verifyHashCoverage() {
    M5EaConfig baseline;
    string originalHash = EaTextUtil::hash(baseline.createCanonicalText());
    for (int i = 0; i < 13; i++) {
        M5EaConfig changed;
        switch (i) {
            case 0: changed.lotSize = 0.02; break;
            case 1: changed.maxInitialStopLossPips = 99.0; break;
            case 2: changed.initialStopLossBufferPips = 0.0; break;
            case 3: changed.trailStopLossBufferPips = 20.0; break;
            case 4: changed.testerTradeStartTime = D'2026.01.01'; break;
            case 5: changed.currencyStrengthEnabled = false; break;
            case 6: changed.currencyStrengthMinimumRankDifference = 3; break;
            case 7: changed.longMediumGapDirectionEnabled = true; break;
            case 8: changed.currencyStrengthDatabaseFileName = "smoke-alternative.sqlite"; break;
            case 9: changed.currencyStrengthDatabaseSplitByYear = false; break;
            case 10: changed.currencyStrengthDatabaseUseCommonFolder = false; break;
            case 11: changed.currencyStrengthDatabaseProfile = CURRENCY_STRENGTH_RANK_DATABASE_PROFILE_TESTER; break;
            case 12: changed.currencyStrengthVoteWeightMode = CURRENCY_STRENGTH_VOTE_WEIGHT_UNIFORM; break;
        }

        if (i == 6 || i == 7) {
            verify(EaTextUtil::hash(changed.createCanonicalText()) == originalHash,
                "obsolete strength settings do not alter effective policy hash");
        } else {
            verify(EaTextUtil::hash(changed.createCanonicalText()) != originalHash,
                "setting changes hash " + IntegerToString(i));
        }
    }
}

/**
 * Invalid inputs fail before reaching account or symbol APIs on the M5 chart.
 */
void verifyInputGuards() {
    M5EaConfig config;
    M5EaSettings settings;
    settings.initialStopLossBufferPips = -0.1;
    verify(!config.initialize("EURUSD", settings) && config.lastError == "INVALID_SL_BUFFER_PIPS",
        "negative initial buffer rejected before account access");
    settings.initialStopLossBufferPips = 10.0;
    settings.trailStopLossBufferPips = 0.01;
    verify(!config.initialize("EURUSD", settings) && config.lastError == "INVALID_SL_BUFFER_PIPS",
        "fractional trail buffer rejected before account access");
    settings.trailStopLossBufferPips = 10.0;
    settings.maxInitialStopLossPips = 0.0;
    verify(!config.initialize("EURUSD", settings) && config.lastError == "MAX_INITIAL_SL_UNSET",
        "zero maximum initial risk rejected");
    settings.maxInitialStopLossPips = 100.0;
    settings.currencyStrengthMinimumRankDifference = 8;
    settings.longMediumGapDirectionEnabled = true;
    settings.currencyStrengthDatabaseFileName = "";
    verify(!config.initialize("EURUSD", settings)
        && config.lastError == "INVALID_CURRENCY_STRENGTH_SOURCE"
        && config.currencyStrengthMinimumRankDifference == 1 && !config.longMediumGapDirectionEnabled,
        "obsolete strength settings normalized before validation");
    verify(!config.initialize("EURUSD", settings) && config.lastError == "INVALID_CURRENCY_STRENGTH_SOURCE",
        "enabled strength requires a database name");
}

/**
 * Check M5 identity, canonical settings, boundary validation and tester timing.
 */
void OnStart() {
    M5EaSettings settings;
    M5EaConfig config;
    verify(settings.currencyStrengthEnabled && !settings.longMediumGapDirectionEnabled
        && settings.currencyStrengthMinimumRankDifference == 1, "normal M5 strength defaults");
    verify(settings.initialStopLossBufferPips == 10.0 && settings.trailStopLossBufferPips == 10.0,
        "independent initial and trail buffer defaults");
    verify(settings.currencyStrengthDatabaseProfile == CURRENCY_STRENGTH_RANK_DATABASE_PROFILE_LIVE_THEN_TESTER
        && settings.currencyStrengthVoteWeightMode == CURRENCY_STRENGTH_VOTE_WEIGHT_WEIGHTED,
        "normal indicator source and weighting defaults");
    verify(config.databaseFileName == "mstng-m5-ea.sqlite", "dedicated M5 database");
    verify(M5EaConfig::getProgramVersion() == "1.06", "program version");
    MarketContext m5Context("GBPAUD", PERIOD_M5, "M5", 5);
    MarketContext m15Context("GBPAUD", PERIOD_M15, "M15", 5);
    MarketContext h1Context("GBPAUD", PERIOD_H1, "H1", 5);
    ulong magic = MagicNumberUtil::build(14, m5Context, STRATEGY_TYPE_MTF_3IN3);
    verify(magic != 0 && magic != MagicNumberUtil::build(13, m15Context, STRATEGY_TYPE_MTF_3IN3)
        && magic != MagicNumberUtil::build(12, h1Context, STRATEGY_TYPE_MTF_3IN3), "independent M5 magic");
    string canonical = config.createCanonicalText();
    verify(StringFind(canonical, "M5_EA_CONFIG_V1|") == 0, "M5 configuration identity");
    verify(StringFind(canonical, "DIRECTION_ALIGNMENT_MODE=D1_H4_H1_M15_ONE_CORRECTION") >= 0,
        "D1 correction policy identity");
    verify(M5EaConfig::getStrategyVersion() == "M5_ZIGZAG_ELLIOT_SHARED_ENTRY_ZIGZAG_SL_V6",
        "shared M5 strategy version");
    verify(StringFind(canonical, "|MAIN_WAVE_CONDITION=M15_1_OR_3_OR_5_AND_M5_1_OR_3_OR_5|") >= 0,
        "normal M5 wave contract recorded");
    verify(StringFind(canonical, "|EMA200_CONFIRMATION_MODE=H1_H4_REQUIRED|EMA200_DISTANCE_REQUIRED=0") >= 0,
        "H1 and H4 EMA direction without distance limit");
    verify(StringFind(canonical, "|D1_WAVE_DIRECTION_REQUIRED=1|") >= 0
        && StringFind(canonical, "|M5_WAVE3_MAX_FE_PERCENT=NONE|") >= 0
        && StringFind(canonical, "|H1_RANGE_FILTER_MODE=P50|") >= 0,
        "shared D1 direction, FE and H1 range settings");
    verify(M5EaConfig::isPipsSettingValid(0.0) && M5EaConfig::isPipsSettingValid(10.1),
        "zero and one-decimal buffers supported");
    verify(!M5EaConfig::isPipsSettingValid(-0.1) && !M5EaConfig::isPipsSettingValid(EMPTY_VALUE)
        && !M5EaConfig::isPipsSettingValid(0.01), "invalid pips settings rejected");
    datetime startTime = D'2026.01.01';
    config.isTester = true;
    config.testerTradeStartTime = startTime;
    verify(config.isBeforeTesterTradeStart(startTime - 1)
        && !config.isBeforeTesterTradeStart(startTime), "tester boundary inclusive");
    config.isTester = false;
    verify(!config.isBeforeTesterTradeStart(startTime - 1), "live ignores tester start");
    verify(StringFind(canonical, "CURRENCY_STRENGTH_RANK_CONDITION=BOTH_DIRECTION_ONLY") >= 0
        && StringFind(canonical, "LONG_MEDIUM_GAP_DIRECTION_ENABLED=0") >= 0,
        "normal strength direction-only condition recorded");
    ZigZagElliotConfig indicatorConfig;
    indicatorConfig.currencyStrengthEnabled = true;
    indicatorConfig.currencyStrengthEntryFilterEnabled = true;
    indicatorConfig.m5D1ToM5EntryPolicyEnabled = true;
    indicatorConfig.m5LongMediumGapDirectionEnabled = true;
    indicatorConfig.m15LongMediumGapDirectionEnabled = true;
    indicatorConfig.m1CurrencyStrengthGapDirectionMode = M1_CURRENCY_STRENGTH_GAP_BOTH;
    verify(!indicatorConfig.isGapDirectionEnabled(PERIOD_M5), "normal M5 does not wait for gap history");
    verify(indicatorConfig.isGapDirectionEnabled(PERIOD_M15)
        && indicatorConfig.isLongMediumGapDirectionEnabled(PERIOD_M1)
        && indicatorConfig.isMediumShortGapDirectionEnabled(PERIOD_M1), "M1 and M15 gap policy unchanged");
    indicatorConfig.m5D1ToM5EntryPolicyEnabled = false;
    verify(indicatorConfig.isGapDirectionEnabled(PERIOD_M5), "legacy M5 gap policy retained");
    verifyHashCoverage();
    if (_Period == PERIOD_M5) {
        verifyInputGuards();
    } else {
        verify(false, "run this fixture on M5 to validate startup guards");
    }

    Print("MstngM5EaConfigSmokeTest failures=", failureCount);
}
