//+------------------------------------------------------------------+
//|                              M5ObservationCorrectionSettings.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_M5_OBSERVATION_CORRECTION_SETTINGS_MQH
#define MSTNG_M5_OBSERVATION_CORRECTION_SETTINGS_MQH

/**
 * 常時M5補正収集の保存先をLIVE・TESTERで分け、通常観測DBとの誤共用を防ぐ。
 */
class M5ObservationCorrectionSettings {
public:
    /**
     * 比較用に相対パスを正規化する。親参照・絶対パス・空文字は拒否する。
     */
    static string normalize(const string fromFile) {
        string file = fromFile;
        StringTrimLeft(file);
        StringTrimRight(file);
        StringReplace(file, "/", "\\");
        StringToLower(file);
        if (file == "" || StringFind(file, ":") >= 0 || StringFind(file, "\\") == 0) {
            return "";
        }

        string parts[];
        int count = StringSplit(file, '\\', parts);
        string result = "";
        for (int i = 0; i < count; i++) {
            if (parts[i] == "..") {
                return "";
            }

            if (parts[i] == "" || parts[i] == ".") {
                continue;
            }

            if (StringSubstr(parts[i], StringLen(parts[i]) - 1) == "."
                    || StringSubstr(parts[i], StringLen(parts[i]) - 1) == " ") {
                return "";
            }

            if (result != "") {
                result += "\\";
            }

            result += parts[i];
        }

        return result;
    }

    /**
     * 有効な異なる保存先か判定する。大文字小文字・区切り文字の違いを同一視する。
     */
    static bool isSeparate(const string fromFirst, const string fromSecond) {
        string first = normalize(fromFirst);
        string second = normalize(fromSecond);

        return first != "" && second != "" && first != second;
    }

    /**
     * 通常観測・LIVE補正・TESTER補正の保存先を確認し、実行モードの保存先を返す。
     */
    static bool selectDatabase(const string fromObservation, const string fromLive,
            const string fromTester, const bool fromTesterMode, string &fromSelected) {
        fromSelected = "";
        if (!isSeparate(fromObservation, fromLive) || !isSeparate(fromObservation, fromTester)
                || !isSeparate(fromLive, fromTester)) {
            return false;
        }

        fromSelected = fromLive;
        if (fromTesterMode) {
            fromSelected = fromTester;
        }

        StringTrimLeft(fromSelected);
        StringTrimRight(fromSelected);

        return true;
    }
};

#endif // MSTNG_M5_OBSERVATION_CORRECTION_SETTINGS_MQH
