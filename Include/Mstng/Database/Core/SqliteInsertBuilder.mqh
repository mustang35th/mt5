//+------------------------------------------------------------------+
//|                                          SqliteInsertBuilder.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DATABASE_SQLITE_INSERT_BUILDER_MQH
#define MSTNG_DATABASE_SQLITE_INSERT_BUILDER_MQH

/**
 * DAOの固定テーブル名・列名から、列順に番号を付けたSQLiteのINSERT文を組み立てる。
 */
class SqliteInsertBuilder {
public:
    /**
     * 値はDAOでバインドし、競合時の処理は呼び出し元で末尾に追加する。
     *
     * @param fromTableName DAOが選択したテーブル名。
     * @param fromColumns カンマ区切りの列名。式や値は受け付けない。
     * @param fromNullColumns SQL NULLにする列名を列順にカンマで区切った文字列。
     */
    static string build(const string fromTableName, const string fromColumns, const string fromNullColumns = "") {
        if (fromTableName == "" || fromColumns == "") {
            return "";
        }

        string values;
        if (fromNullColumns == "") {
            int count = 1;
            int position = StringFind(fromColumns, ",");
            while (position >= 0) {
                count++;
                position = StringFind(fromColumns, ",", position + 1);
            }

            values = parameters(count);
        } else {
            values = parametersWithNulls(fromColumns, fromNullColumns);
        }

        if (values == "") {
            return "";
        }

        return "INSERT INTO " + fromTableName + " (" + fromColumns + ") VALUES (" + values + ")";
    }

private:
    /**
     * 最大列数までの連番と切り出し位置だけを保持し、行ごとの番号変換を避ける。
     */
    static string parameters(const int fromCount) {
        static string sequence = "";
        static int ends[];
        int previous = ArraySize(ends);
        if (previous < fromCount) {
            if (ArrayResize(ends, fromCount) != fromCount) {
                return "";
            }

            for (int i = previous; i < fromCount; i++) {
                if (i > 0) {
                    sequence += ", ";
                }

                sequence += "?" + IntegerToString(i + 1);
                ends[i] = StringLen(sequence);
            }
        }

        return StringSubstr(sequence, 0, ends[fromCount - 1]);
    }

    /**
     * NULL列にはバインド番号を割り当てない。指定に漏れや順序違いがあれば空文字を返す。
     */
    static string parametersWithNulls(const string fromColumns, const string fromNullColumns) {
        string columns[];
        string nullColumns[];
        int count = StringSplit(fromColumns, ',', columns);
        int nullCount = StringSplit(fromNullColumns, ',', nullColumns);
        if (count <= 0 || nullCount <= 0) {
            return "";
        }

        string values = "";
        int nextNull = 0;
        for (int i = 0; i < count; i++) {
            if (i > 0) {
                values += ", ";
            }

            StringTrimLeft(columns[i]);
            StringTrimRight(columns[i]);
            if (nextNull < nullCount && columns[i] == nullColumns[nextNull]) {
                values += "NULL";
                nextNull++;
            } else {
                values += "?" + IntegerToString(i + 1 - nextNull);
            }
        }

        if (nextNull != nullCount) {
            return "";
        }

        return values;
    }
};

#endif // MSTNG_DATABASE_SQLITE_INSERT_BUILDER_MQH
