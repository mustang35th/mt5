//+------------------------------------------------------------------+
//|                           CurrencyStrengthUpdatedAtMigration.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_CURRENCY_STRENGTH_UPDATED_AT_MIGRATION_MQH
#define MSTNG_CURRENCY_STRENGTH_UPDATED_AT_MIGRATION_MQH

#include <Mstng\Database\Core\SqliteTableColumns.mqh>
#include <Mstng\Log\Logger.mqh>

/**
 * 通貨強弱の3テーブルで共通の更新日時列と表示用の日時文字列を整備する。
 */
class CurrencyStrengthUpdatedAtMigration {
public:
    /**
     * 既存データの補完前に更新日時列を順に追加する。
     */
    static bool addColumns(const int fromDatabase, const string fromTableName,
            const string fromLabel, Logger &fromLogger) {
        string names[];
        string definitions[];

        return addColumns(fromDatabase, fromTableName, fromLabel, fromLogger, names, definitions);
    }

    /**
     * 既存の移行列と更新日時2列をまとめて照合する。
     */
    static bool addColumns(const int fromDatabase, const string fromTableName, const string fromLabel,
            Logger &fromLogger, const string &fromNames[], const string &fromDefinitions[]) {
        int count = ArraySize(fromNames);
        string names[];
        string definitions[];
        if (count != ArraySize(fromDefinitions) || ArrayResize(names, count + 2) != count + 2
                || ArrayResize(definitions, count + 2) != count + 2) {
            fromLogger.error(__FUNCTION__, fromLabel + " invalid column definitions.");

            return false;
        }

        for (int i = 0; i < count; i++) {
            names[i] = fromNames[i];
            definitions[i] = fromDefinitions[i];
        }

        names[count] = "updated_at";
        definitions[count] = "INTEGER NOT NULL DEFAULT 0";
        names[count + 1] = "updated_at_text";
        definitions[count + 1] = "TEXT NOT NULL DEFAULT ''";

        return SqliteTableColumns::addMissingColumns(fromDatabase, fromTableName, names, definitions,
            fromLabel, fromLogger);
    }

    /**
     * 各DAOで補完した更新時刻を使い、空欄だけをローカル日時に変換する。
     */
    static string buildTextUpdate(const string fromTableName) {
        string sql = "UPDATE " + fromTableName + " ";
        sql += "SET updated_at_text = ";
        sql += "strftime('%Y.%m.%d %H:%M:%S', updated_at, 'unixepoch', 'localtime') ";
        sql += "WHERE updated_at_text = ''";

        return sql;
    }
};

#endif // MSTNG_CURRENCY_STRENGTH_UPDATED_AT_MIGRATION_MQH
