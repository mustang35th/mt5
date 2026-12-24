//+------------------------------------------------------------------+
//|                                                        EaSql.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNGEACOMMON_PERSISTENCE_EASQL_MQH
#define MSTNGEACOMMON_PERSISTENCE_EASQL_MQH

#include <MstngEaCommon\Runtime\EaTextUtil.mqh>

/**
 * M5・M15・H1のEAでSQLの値表現と読み取りを統一する。
 */
class EaSql {
public:
    /**
     * SQLite文字列リテラルを生成する。
     */
    static string text(const string fromText) {
        string escaped = fromText;
        StringReplace(escaped, "'", "''");

        return "'" + escaped + "'";
    }

    /**
     * 未取得の文字列をNULLとして保存する。
     */
    static string optionalText(const string fromText) {
        if (fromText == "") {
            return "NULL";
        }

        return EaSql::text(fromText);
    }

    /**
     * 未取得の正整数をNULLとして保存する。
     */
    static string optionalLong(const long fromNumber, const long fromNull = 0) {
        if (fromNumber == fromNull) {
            return "NULL";
        }

        return IntegerToString(fromNumber);
    }

    /**
     * doubleの有効な0と未取得値を分離する。
     */
    static string real(const double fromNumber, const double fromNull = EMPTY_VALUE) {
        if (fromNumber == fromNull || !MathIsValidNumber(fromNumber)) {
            return "NULL";
        }

        return StringFormat("%.17g", fromNumber);
    }

    /**
     * 一行一列の整数を取得する。
     */
    static bool scalar(const int fromHandle, const string fromSql, long &fromResult) {
        int request = DatabasePrepare(fromHandle, fromSql);
        if (request == INVALID_HANDLE) {
            return false;
        }

        bool success = DatabaseRead(request) && DatabaseColumnLong(request, 0, fromResult);
        DatabaseFinalize(request);

        return success;
    }

    /**
     * 一件の文字列を取得する。
     */
    static bool readText(const int fromHandle, const string fromSql, string &fromText) {
        int request = DatabasePrepare(fromHandle, fromSql);
        if (request == INVALID_HANDLE) {
            return false;
        }

        bool success = DatabaseRead(request) && DatabaseColumnText(request, 0, fromText);
        DatabaseFinalize(request);

        return success;
    }

    /**
     * 任意件数のSQLを実行する。
     */
    static bool execute(const int fromHandle, const string fromSql) {
        ResetLastError();

        return DatabaseExecute(fromHandle, fromSql);
    }

    /**
     * 呼び出し元のトランザクションでテーブルと全索引を順番に作成する。
     */
    static bool createTableWithIndexes(const int fromHandle, const string fromTable, const string &fromIndexes[]) {
        if (!execute(fromHandle, fromTable)) {
            return false;
        }

        for (int i = 0; i < ArraySize(fromIndexes); i++) {
            if (!execute(fromHandle, fromIndexes[i])) {
                return false;
            }
        }

        return true;
    }

    /**
     * 採番後の回復snapshotをUTF-8 SHA-256へ変換する。
     */
    static string hash(const string fromText) {
        return EaTextUtil::hash(fromText);
    }

    /**
     * SHA-256の小文字64桁表現を検証する。
     */
    static bool isHash(const string fromHash) {
        if (StringLen(fromHash) != 64) {
            return false;
        }

        for (int i = 0; i < StringLen(fromHash); i++) {
            ushort character = StringGetCharacter(fromHash, i);
            if ((character < '0' || character > '9')
                    && (character < 'a' || character > 'f')) {
                return false;
            }
        }

        return true;
    }
};

#endif
