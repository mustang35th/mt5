//+------------------------------------------------------------------+
//|                             ZigZagElliotAlertDecisionColumns.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZIG_ZAG_ELLIOT_ALERT_DECISION_COLUMNS_MQH
#define MSTNG_ZIG_ZAG_ELLIOT_ALERT_DECISION_COLUMNS_MQH

#include <Mstng\Database\Dao\Migration\ZigZagElliotColumnMigration.mqh>

/**
 * アラートの上位足判定列を新規作成、列追加、旧制約の置換で共有する。
 */
class ZigZagElliotAlertDecisionColumns {
public:
    /**
     * W1判定の列名と制約をテーブル作成順に返す。
     */
    static bool loadW1(string &fromNames[], string &fromDefinitions[]) {
        string columnNames[] = {
            "w1_confirmation_mode",
            "w1_confirmation_state",
            "is_w1_confirmation_available",
            "is_w1_confirmation_valid",
            "is_w1_direction_matched",
            "w1_ema200_direction",
            "is_w1_ema200_matched",
            "is_w1_confirmation_passed"
        };
        int count = ArraySize(columnNames);
        if (ArrayCopy(fromNames, columnNames) != count || ArrayResize(fromDefinitions, count) != count) {
            return false;
        }

        fromDefinitions[0] =
            "TEXT NOT NULL DEFAULT 'OFF' CHECK(w1_confirmation_mode IN ('OFF', 'OBSERVE_ONLY', "
            + "'DIRECTION_OR_EMA200', 'DIRECTION_AND_EMA200'))";
        fromDefinitions[1] =
            "TEXT NOT NULL DEFAULT 'NOT_EVALUATED' CHECK(w1_confirmation_state IN ('NOT_EVALUATED', "
            + "'NOT_APPLICABLE', 'OFF', 'UNAVAILABLE', 'INVALID', 'STRONG', 'DIRECTION_ONLY', "
            + "'EMA_CONFLICT', 'EMA_ONLY', 'REJECT_NONE', 'REJECT'))";
        fromDefinitions[2] = ZigZagElliotColumnMigration::booleanDefinition(columnNames[2], 0);
        fromDefinitions[3] = ZigZagElliotColumnMigration::booleanDefinition(columnNames[3], 0);
        fromDefinitions[4] = ZigZagElliotColumnMigration::booleanDefinition(columnNames[4], 0);
        fromDefinitions[5] = "TEXT NOT NULL DEFAULT 'NONE' CHECK(w1_ema200_direction IN ('BUY', 'SELL', 'NONE'))";
        fromDefinitions[6] = ZigZagElliotColumnMigration::booleanDefinition(columnNames[6], 0);
        fromDefinitions[7] = ZigZagElliotColumnMigration::booleanDefinition(columnNames[7], 1);

        return true;
    }

    /**
     * H1判定の列名と制約をテーブル作成順に返す。
     */
    static bool loadH1(string &fromNames[], string &fromDefinitions[]) {
        string columnNames[] = {
            "h1_direction_alignment_mode",
            "h1_direction_alignment_state",
            "is_h1_direction_alignment_available",
            "is_h1_direction_alignment_valid",
            "h1_direction_alignment_direction",
            "is_h1_mn1_direction_matched",
            "is_h1_w1_direction_matched",
            "is_h1_direction_alignment_passed"
        };
        int count = ArraySize(columnNames);
        if (ArrayCopy(fromNames, columnNames) != count || ArrayResize(fromDefinitions, count) != count) {
            return false;
        }

        fromDefinitions[0] = createModeColumnDefinition(columnNames[0]);
        fromDefinitions[1] = createStateColumnDefinition(columnNames[1]);
        fromDefinitions[2] = ZigZagElliotColumnMigration::booleanDefinition(columnNames[2], 0);
        fromDefinitions[3] = ZigZagElliotColumnMigration::booleanDefinition(columnNames[3], 0);
        fromDefinitions[4] =
            "TEXT NOT NULL DEFAULT 'NONE' CHECK(h1_direction_alignment_direction IN ('BUY', "
            + "'SELL', 'NONE'))";
        fromDefinitions[5] = ZigZagElliotColumnMigration::booleanDefinition(columnNames[5], 0);
        fromDefinitions[6] = ZigZagElliotColumnMigration::booleanDefinition(columnNames[6], 0);
        fromDefinitions[7] = ZigZagElliotColumnMigration::booleanDefinition(columnNames[7], 0);

        return true;
    }

    /**
     * H1方向一致モード列の現行定義を生成する。
     *
     * @param fromColumnName 定義へ使用する列名。
     * @return 列定義。
     */
    static string createModeColumnDefinition(const string fromColumnName) {
        string definition = "TEXT NOT NULL DEFAULT 'D1_TO_H1' CHECK(";
        definition += fromColumnName + " IN (";
        definition += "'D1_TO_H1', 'MN1_TO_H1_OBSERVE', ";
        definition += "'MN1_TO_H1_REQUIRED', ";
        definition += "'W1_TO_H1_WITH_MN1_OR_EMA200_REQUIRED', ";
        definition += "'INVALID'))";

        return definition;
    }

    /**
     * H1方向一致状態列の現行定義を生成する。
     *
     * @param fromColumnName 定義へ使用する列名。
     * @return 列定義。
     */
    static string createStateColumnDefinition(const string fromColumnName) {
        string definition = "TEXT NOT NULL DEFAULT 'NOT_EVALUATED' CHECK(";
        definition += fromColumnName + " IN (";
        definition += "'NOT_EVALUATED', 'NOT_APPLICABLE', 'D1_TO_H1', ";
        definition += "'FULL_BUY', 'FULL_SELL', 'MN1_MISMATCH', ";
        definition += "'W1_MISMATCH', 'MN1_W1_MISMATCH', ";
        definition += "'EMA200_FALLBACK_BUY', 'EMA200_FALLBACK_SELL', ";
        definition += "'MN1_EMA200_MISMATCH', 'UNAVAILABLE', 'INVALID'))";

        return definition;
    }

    /**
     * 書込ロック取得後に各列を再確認し、不足列だけを追加する。
     */
    static bool ensureColumns(const int fromDatabaseHandle, const string &fromNames[],
            const string &fromDefinitions[], const string fromLogLabel, Logger &fromLogger) {
        if (ArraySize(fromNames) != ArraySize(fromDefinitions)) {
            return false;
        }

        for (int i = 0; i < ArraySize(fromNames); i++) {
            if (!ZigZagElliotColumnMigration::ensureColumn(fromDatabaseHandle, "zigzag_elliot_alerts",
                    fromNames[i], fromDefinitions[i], fromLogLabel, fromLogger)) {
                return false;
            }
        }

        return true;
    }
};

#endif // MSTNG_ZIG_ZAG_ELLIOT_ALERT_DECISION_COLUMNS_MQH
