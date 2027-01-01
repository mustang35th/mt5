//+------------------------------------------------------------------+
//|                                                 FileNameUtil.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_COMMON_FILE_FILE_NAME_UTIL_MQH
#define MSTNG_COMMON_FILE_FILE_NAME_UTIL_MQH

/**
 * 検証メールとアラートCSVのファイル名に使う文字列を整える。
 */
class FileNameUtil {
public:
    /**
     * ファイル名に使用できない文字をアンダースコアへ置換する。
     *
     * @param fromText 変換対象文字列
     * @return ファイル名へ使用可能な文字列
     */
    static string sanitizeFileNamePart(const string fromText) {
        string text = fromText;

        StringReplace(text, "\\", "_");
        StringReplace(text, "/", "_");
        StringReplace(text, ":", "_");
        StringReplace(text, "*", "_");
        StringReplace(text, "?", "_");
        StringReplace(text, "\"", "_");
        StringReplace(text, "<", "_");
        StringReplace(text, ">", "_");
        StringReplace(text, "|", "_");

        if (text == "") {
            return "UNKNOWN";
        }

        return text;
    }
};

#endif // MSTNG_COMMON_FILE_FILE_NAME_UTIL_MQH
