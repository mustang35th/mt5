//+------------------------------------------------------------------+
//|                           ZigZagElliotAlertHistoryConditions.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZIGZAG_ELLIOT_ALERT_HISTORY_CONDITIONS_MQH
#define MSTNG_ZIGZAG_ELLIOT_ALERT_HISTORY_CONDITIONS_MQH

/**
 * M5 Runの保存設定だけを表示文へ変換する。
 * 現行の初期値・バージョン名から欠損した条件を推定しない。
 */
class ZigZagElliotAlertHistoryConditions {
public:
    /**
     * 保存されたkey=valueを完全一致で取得する。重複キーは不正として扱う。
     */
    static string getValue(const string fromInputText, const string fromKey) {
        string parts[];
        int count = StringSplit(fromInputText, '|', parts);
        string prefix = fromKey + "=";
        string value = "未記録";
        bool found = false;
        for (int i = 0; i < count; i++) {
            if (StringFind(parts[i], prefix) != 0) {
                continue;
            }

            if (found) {
                return "保存値不正（重複）";
            }

            found = true;
            value = StringSubstr(parts[i], StringLen(prefix));
            if (value == "") {
                value = "未記録";
            }
        }

        return value;
    }

    /**
     * 保存済み真偽値をON/OFFへ変換し、未知値は原文を残す。
     */
    static string flag(const string fromInputText, const string fromKey) {
        string value = getValue(fromInputText, fromKey);
        if (value == "true" || value == "1") {
            return "ON";
        }

        if (value == "false" || value == "0") {
            return "OFF";
        }

        return describe(value);
    }

    /**
     * 保存設定の各項目を一行ずつ返す。適用ON/OFFと条件内容を分けて表示する。
     */
    static string formatM5(const string fromInputText) {
        string text = "波動：" + describe(getValue(fromInputText, "m5MainWaveCondition"));
        text += "\nD1波動方向：" + describe(getValue(fromInputText, "m5D1WaveDirectionCondition"));
        text += "\n上位足補正：" + describe(getValue(fromInputText, "m5DirectionCorrectionCondition"));
        text += "\nEMA200方向：" + describe(getValue(fromInputText, "m5Ema200ConfirmationMode"));
        text += "\n通貨強弱利用：" + flag(fromInputText, "currencyStrengthEnabled")
            + " / ENTRY条件：" + flag(fromInputText, "currencyStrengthEntryFilterEnabled");
        text += "\n長中期：" + describe(getValue(fromInputText, "m5LongMediumStrengthCondition"));
        text += "\n中短期：" + describe(getValue(fromInputText, "m5MediumShortStrengthCondition"));
        text += "\n順位差の増減条件：" + flag(fromInputText, "m5StrengthGapDirectionRequired");
        text += "\nM5第3波FE上限制限：" + flag(fromInputText, "m5Wave3FibonacciExpansionLimitEnabled");
        text += "\nH1表示波の回数制限：" + flag(fromInputText, "h1DisplayWaveEntryLimitEnabled");
        text += "\nGMMA条件：" + describe(getValue(fromInputText, "m5GmmaCondition"));

        string rangeFilter = flag(fromInputText, "m5H1RangeFilterEnabled");
        if (rangeFilter != "未記録") {
            text += "\nH1親波の値幅制限：" + rangeFilter + " / " + describe(getValue(fromInputText, "m5H1RangeFilterMode"));
        }

        return text;
    }

private:
    /**
     * 意味が確定している保存値だけを日本語化する。
     */
    static string describe(const string fromValue) {
        if (fromValue == "未記録" || fromValue == "保存値不正（重複）") {
            return fromValue;
        }

        if (fromValue == "H1_H4") {
            return "H1・H4とも一致必須";
        }

        if (fromValue == "H1_RANGE_WARNING_P50" || fromValue == "H1_RANGE_WARNING_P75"
                || fromValue == "H1_RANGE_WARNING_P90") {
            return StringSubstr(fromValue, StringLen("H1_RANGE_WARNING_"));
        }

        if (fromValue == "H1_ONLY") {
            return "H1のみ一致必須";
        }

        if (fromValue == "ADOPTED_WAVE_MATCH_ENTRY") {
            return "採用波動が買い▲・売り▼";
        }

        if (fromValue == "NONE") {
            return "条件に使用しない";
        }

        if (fromValue == "DIRECTION_ONLY") {
            return "売買方向の一致のみ";
        }

        if (fromValue == "M15_1_OR_3_OR_5_AND_M5_1_OR_3_OR_5") {
            return "M15・M5が各第1・3・5波";
        }

        if (fromValue == "D1_OR_H4_OR_H1_OR_M15_MAX2_H4_H1_EMA200") {
            return "H4・H1のEMA200一致時、D1・H4・H1・M15の逆方向2足まで";
        }

        if (fromValue == "D1_OR_H4_OR_H1_OR_M15_ONE") {
            return "D1・H4・H1・M15の逆方向1足まで";
        }

        return "未対応（" + fromValue + "）";
    }
};

#endif
