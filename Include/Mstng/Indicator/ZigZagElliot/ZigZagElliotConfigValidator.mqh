//+------------------------------------------------------------------+
//|                                  ZigZagElliotConfigValidator.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZIGZAG_ELLIOT_CONFIG_VALIDATOR_MQH
#define MSTNG_ZIGZAG_ELLIOT_CONFIG_VALIDATOR_MQH

#include <Mstng\Indicator\ZigZagElliot\ZigZagElliotConfig.mqh>

/**
 * 通常版の起動時に入力値と適用後の設定を検証する。
 * 最初のエラーの文言を返し、ログ出力と初期化の中止は呼び出し側に任せる。
 */
class ZigZagElliotConfigValidator {
public:
    /**
     * 設定の組み立て前に、H1値幅注意と対象時間足の入力を検証する。
     */
    static string validateInputs(const ENUM_TIMEFRAMES fromTimeFrame, const H1RangeWarningMode fromWarningMode,
            const double fromJpyPips, const M1CurrencyStrengthGapDirectionMode fromGapMode,
            const double fromH1MaxFe) {
        if (fromWarningMode < H1_RANGE_WARNING_FIXED_JPY || fromWarningMode > H1_RANGE_WARNING_P90
                || (fromWarningMode == H1_RANGE_WARNING_FIXED_JPY
                    && (!MathIsValidNumber(fromJpyPips) || fromJpyPips <= 0 || fromJpyPips == EMPTY_VALUE))) {
            return "H1 range warning threshold must be finite and positive";
        }

        if (fromTimeFrame == PERIOD_M1
                && (fromGapMode < M1_CURRENCY_STRENGTH_GAP_OFF || fromGapMode > M1_CURRENCY_STRENGTH_GAP_BOTH)) {
            return "invalid M1 currency strength gap direction mode";
        }

        if (fromTimeFrame == PERIOD_M15 && (!MathIsValidNumber(fromH1MaxFe)
                || fromH1MaxFe == EMPTY_VALUE || fromH1MaxFe < 0.0
                || (fromH1MaxFe > 0.0 && NormalizeDouble(fromH1MaxFe, 1) <= 0.0))) {
            return "invalid M15 H1 FE limit: use 0 (disabled) or a finite positive value rounded to at least 0.1";
        }

        return "";
    }

    /**
     * 時間足別設定を適用した後で表示・通貨強弱・DBの制約を確認する。
     */
    static string validateSettings(const ZigZagElliotConfig &fromConfig, const bool fromTester,
            const bool fromOptimization) {
        string error = validatePanelSettings(fromConfig);
        if (error != "") {
            return error;
        }

        error = validateH1Settings(fromConfig);
        if (error != "") {
            return error;
        }

        error = validateWaveDisplaySettings(fromConfig);
        if (error != "") {
            return error;
        }

        error = validateStrengthSettings(fromConfig);
        if (error != "") {
            return error;
        }

        return validateDatabaseSettings(fromConfig, fromTester, fromOptimization);
    }

private:
    /**
     * 保存パネルの自動復帰秒数を確認する。
     */
    static string validatePanelSettings(const ZigZagElliotConfig &fromConfig) {
        if (fromConfig.savedPanelAutoReturnSeconds < 0) {
            return "保存表示の自動復帰秒数は0以上で指定してください。";
        }

        return "";
    }

    /**
     * H1の週足確認・方向一致・EMA200確認モードを確認する。
     */
    static string validateH1Settings(const ZigZagElliotConfig &fromConfig) {
        if (!isH1W1ConfirmationModeValid(fromConfig.h1W1ConfirmationMode)) {
            return "H1 W1 confirmation mode is invalid.";
        }

        if (!isH1DirectionAlignmentModeValid(fromConfig.h1DirectionAlignmentMode)) {
            return "H1 direction alignment mode is invalid.";
        }

        if (!isH1Ema200ConfirmationModeValid(fromConfig.h1Ema200ConfirmationMode)) {
            return "H1 EMA200 confirmation mode is invalid.";
        }

        return "";
    }

    /**
     * 親情報と上位足ラベルの表示範囲を確認する。
     */
    static string validateWaveDisplaySettings(const ZigZagElliotConfig &fromConfig) {
        if (!isElliotParentDisplayRangeValid(fromConfig.elliotParentDisplayRange)) {
            return "Elliott parent display range is invalid.";
        }

        if (!isElliotHigherTimeFrameDisplayCountValid(fromConfig.elliotHigherTimeFrameDisplayCount)) {
            return "Elliott higher timeframe display count is invalid.";
        }

        return "";
    }

    /**
     * 通貨強弱の使用時に投票方式を確認する。
     */
    static string validateStrengthSettings(const ZigZagElliotConfig &fromConfig) {
        if (fromConfig.currencyStrengthEnabled
                && !CurrencyStrengthCalculationProfile::isVoteWeightModeValid(fromConfig.currencyStrengthVoteWeightMode)) {
            return "currency strength vote weight mode is invalid.";
        }

        return "";
    }

    /**
     * DB有効時に保存先とテスター用の制約を確認する。
     */
    static string validateDatabaseSettings(const ZigZagElliotConfig &fromConfig, const bool fromTester,
            const bool fromOptimization) {
        if (fromConfig.mtf3In3AlertDatabaseEnabled
                && fromConfig.mtf3In3AlertDatabaseFileName == "") {
            return "ZigZagElliot database file name is empty.";
        }

        if (fromTester
                && fromConfig.mtf3In3AlertDatabaseEnabled
                && fromConfig.mtf3In3AlertTesterSaveStartTime < 0) {
            return "ZigZagElliot tester database save start time is invalid.";
        }

        if (fromTester
                && fromConfig.mtf3In3AlertDatabaseEnabled
                && !fromOptimization
                && !fromConfig.mtf3In3AlertDatabaseUseCommonFolder) {
            return "ZigZagElliot database requires Common folder in Strategy Tester.";
        }

        return "";
    }
};

#endif // MSTNG_ZIGZAG_ELLIOT_CONFIG_VALIDATOR_MQH
