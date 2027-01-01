//+------------------------------------------------------------------+
//|                              CurrencyStrengthDisplaySettings.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_CURRENCY_STRENGTH_DISPLAY_SETTINGS_MQH
#define MSTNG_CURRENCY_STRENGTH_DISPLAY_SETTINGS_MQH

#include <Mstng\Log\Logger.mqh>

/**
 * 通貨強弱パネルの表示設定をチャートと集計方式ごとに保存する。
 */
class CurrencyStrengthDisplaySettings {
public:
    /**
     * 従来の設定名とバージョンを維持する。
     */
    static string key(const string fromPrefix, const int fromWeightMode) {
        return fromPrefix + IntegerToString(ChartID()) + "." + IntegerToString(fromWeightMode);
    }

    /**
     * 保存済みの有限な範囲内の整数だけを復元する。
     */
    static bool load(const string fromKey, const int fromMin, const int fromMax, int &toSettings) {
        double savedValue = 0;
        if (!GlobalVariableGet(fromKey, savedValue) || !MathIsValidNumber(savedValue)
                || savedValue < fromMin || savedValue > fromMax || savedValue != MathFloor(savedValue)) {
            return false;
        }

        toSettings = (int)savedValue;

        return true;
    }

    /**
     * 変更時だけ保存し、失敗時は呼び出し元の名前で記録する。
     */
    static void save(const string fromKey, const int fromSettings, Logger &fromLogger,
            const string fromMethod, const string fromMessage) {
        double previousValue = 0;
        if (GlobalVariableGet(fromKey, previousValue) && previousValue == fromSettings) {
            return;
        }

        if (GlobalVariableSet(fromKey, fromSettings) == 0) {
            fromLogger.error(fromMethod, StringFormat(fromMessage, GetLastError()));

            return;
        }

        GlobalVariablesFlush();
    }
};

#endif // MSTNG_CURRENCY_STRENGTH_DISPLAY_SETTINGS_MQH
