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
        if (!SqliteTableColumns::addIfMissing(fromDatabase, fromTableName, "updated_at",
                "INTEGER NOT NULL DEFAULT 0", fromLabel + " column updated_at", fromLogger)) {
            return false;
        }

        return SqliteTableColumns::addIfMissing(fromDatabase, fromTableName, "updated_at_text",
            "TEXT NOT NULL DEFAULT ''", fromLabel + " column updated_at_text", fromLogger);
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
