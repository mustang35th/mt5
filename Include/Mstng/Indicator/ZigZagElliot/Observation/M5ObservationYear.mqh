//+------------------------------------------------------------------+
//|                                            M5ObservationYear.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_M5_OBSERVATION_YEAR_MQH
#define MSTNG_M5_OBSERVATION_YEAR_MQH

/**
 * M5観測・補正・保存パネルで共用するサーバー暦年。0は従来の保存先。
 */
class M5ObservationYear {
public:
    /**
     * 有効な開始年を確認する。
     */
    static bool validStart(const int fromYear) {
        return fromYear >= 1970 && fromYear <= 3000;
    }

    /**
     * 端末時計やJSTへ変換せず、対象足の開始時刻から保存先を決定する。
     */
    static int resolve(const datetime fromBar, const int fromStart) {
        if (fromStart == 0) {
            return 0;
        }

        MqlDateTime parts = {};
        if (fromBar <= 0 || !TimeToStruct(fromBar, parts)) {
            return -1;
        }

        if (parts.year < fromStart) {
            return 0;
        }

        return parts.year;
    }

    /**
     * 既存の相対パスを維持し、年別のときだけ先頭にフォルダーを付ける。
     */
    static string path(const string fromFile, const int fromYear) {
        if (fromYear <= 0 || fromFile == "") {
            return fromFile;
        }

        return IntegerToString(fromYear) + "\\" + fromFile;
    }

    /**
     * 読込終了時刻（対象外）を翌年の開始までに制限する。
     */
    static datetime endOfRange(const int fromYear, const int fromStart, const datetime fromEnd) {
        if (fromStart == 0 || fromYear >= 3000) {
            return fromEnd;
        }

        MqlDateTime next = {};
        next.year = fromStart;
        if (fromYear > 0) {
            next.year = fromYear + 1;
        }

        next.mon = 1;
        next.day = 1;

        return MathMin(StructToTime(next), fromEnd);
    }
};

#endif // MSTNG_M5_OBSERVATION_YEAR_MQH
