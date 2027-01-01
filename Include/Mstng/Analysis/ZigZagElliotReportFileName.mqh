//+------------------------------------------------------------------+
//|                                   ZigZagElliotReportFileName.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZIG_ZAG_ELLIOT_REPORT_FILE_NAME_MQH
#define MSTNG_ZIG_ZAG_ELLIOT_REPORT_FILE_NAME_MQH

/**
 * 研究用CSVのファイル名を検証し、自動命名に使うDB識別子を整形する。
 */
class ZigZagElliotReportFileName {
public:
    /**
     * ファイル名がCSV拡張子を持つか確認する。
     *
     * @param fromFileName 確認対象。
     * @return 末尾が.csvの場合true。
     */
    static bool isCsvFileName(const string fromFileName) {
        int fileNameLength = StringLen(fromFileName);

        if (fileNameLength < 5) {
            return false;
        }

        return StringCompare(
            StringSubstr(fromFileName, fileNameLength - 4),
            ".csv",
            false
        ) == 0;
    }

    /**
     * 個別の接頭辞と空文字の代替名を維持し、禁止文字を置換する。
     */
    static string databaseToken(const string fromFileName, const string fromPrefix, const string fromFallback) {
        string token = fromFileName;
        if (fromPrefix != "") {
            StringReplace(token, fromPrefix, "");
        }

        StringReplace(token, ".sqlite", "");
        StringReplace(token, ".db", "");
        StringReplace(token, "\\", "-");
        StringReplace(token, "/", "-");
        StringReplace(token, ":", "-");
        StringReplace(token, "*", "-");
        StringReplace(token, "?", "-");
        StringReplace(token, "\"", "-");
        StringReplace(token, "<", "-");
        StringReplace(token, ">", "-");
        StringReplace(token, "|", "-");
        StringReplace(token, ".", "-");

        if (StringLen(token) > 80) {
            token = StringSubstr(token, 0, 80);
        }

        if (token == "") {
            token = fromFallback;
        }

        return token;
    }
};

#endif // MSTNG_ZIG_ZAG_ELLIOT_REPORT_FILE_NAME_MQH
