//+------------------------------------------------------------------+
//|                                                 DatabaseYear.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DATABASE_YEAR_MQH
#define MSTNG_DATABASE_YEAR_MQH

/**
 * 通貨強弱・観測・補正・アラートと各履歴画面で共用するサーバー暦年。0は従来の保存先。
 */
class DatabaseYear {
public:
    /**
     * 有効な開始年を確認する。
     */
    static bool validStart(const int fromYear) {
        return fromYear >= 1970 && fromYear <= 3000;
    }

    /**
     * 年別切替を使用しない場合は従来の保存先（0）を選択する。
     */
    static bool configure(const bool fromEnabled, const int fromFirst, int &fromResolved) {
        fromResolved = 0;
        if (!fromEnabled) {
            return true;
        }

        if (!validStart(fromFirst)) {
            return false;
        }

        fromResolved = fromFirst;

        return true;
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
     * 検索終端の属する保存年を取得する。排他終端は直前の1秒で判定する。
     * 日付が未指定の場合の代替時刻は呼出元で決める。
     */
    static int resolveEnd(const datetime fromEnd, const int fromStart, const bool fromExclusive) {
        if (fromExclusive && fromEnd > 0) {
            return DatabaseYear::resolve(fromEnd - 1, fromStart);
        }

        return DatabaseYear::resolve(fromEnd, fromStart);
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

    /**
     * 書込時に年別フォルダーを用意する。作成済みの場合も後続のDB接続で利用可否を判定する。
     */
    static void prepareFolder(const int fromYear, const bool fromCommon, const string fromBaseFile = "") {
        if (fromYear <= 0) {
            return;
        }

        int flags = 0;
        if (fromCommon) {
            flags = FILE_COMMON;
        }

        string folder = IntegerToString(fromYear);
        FolderCreate(folder, flags);

        // 独自名の相対フォルダも年別フォルダ内に上から順に用意する。
        string file = fromBaseFile;
        StringReplace(file, "/", "\\");
        int separator = StringFind(file, "\\");
        while (separator > 0) {
            FolderCreate(folder + "\\" + StringSubstr(file, 0, separator), flags);
            separator = StringFind(file, "\\", separator + 1);
        }
    }

    /**
     * Common区分を含めて読込対象の存在を確認する。
     */
    static bool exists(const string fromFile, const bool fromCommon) {
        int flags = 0;
        if (fromCommon) {
            flags = FILE_COMMON;
        }

        return FileIsExist(fromFile, flags);
    }
};

#endif // MSTNG_DATABASE_YEAR_MQH
