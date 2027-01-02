//+------------------------------------------------------------------+
//|                                          DatabaseDestination.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DATABASE_DESTINATION_MQH
#define MSTNG_DATABASE_DESTINATION_MQH

#include <Mstng\Common\File\CommonFilePaths.mqh>
#include <Mstng\Database\CurrencyStrengthDatabaseDefaults.mqh>

/**
 * 観測・アラート・補正で共有するテスターの保存先と参照先。
 */
enum TesterDatabaseTarget {
    TESTER_DB_STANDARD = 0,       // 標準
    TESTER_DB_VERIFICATION = 1    // 検証専用
};

/**
 * 通貨強弱のテスター用保存先。年は既存の年別処理で付加する。
 */
enum StrengthDatabaseTarget {
    STRENGTH_DB_STANDARD = 0,      // 標準
    STRENGTH_DB_PILOT = 1,         // Pilot（試行）
    STRENGTH_DB_BUILD = 2,         // Build（本生成用作業DB）
    STRENGTH_DB_VERIFICATION = 3   // 検証専用
};

/**
 * 標準名と用途から年別処理前のDBパスを決定する。参照時はフォルダを作成しない。
 */
class DatabaseDestination {
public:
    /**
     * LIVEは標準名、TESTERは選択したフォルダ内の同じ名前を使う。
     */
    static string resolve(const string fromStandard, const TesterDatabaseTarget fromTarget,
            const bool fromTester) {
        if (!fromTester || fromTarget == TESTER_DB_STANDARD) {
            return fromStandard;
        }

        if (fromTarget == TESTER_DB_VERIFICATION) {
            return MSTNG_VERIFICATION_DIRECTORY "\\" + fromStandard;
        }

        return "";
    }

    /**
     * テスターの検証専用DBを書き込む場合だけ親フォルダを用意する。
     */
    static void prepareWriter(const TesterDatabaseTarget fromTarget, const bool fromTester,
            const bool fromCommon) {
        if (fromTester && fromTarget == TESTER_DB_VERIFICATION) {
            CommonFilePaths::prepareVerification(fromCommon);
        }
    }

    /**
     * 通貨強弱の保存先を選ぶ。Pilot・Buildを実チャートで誤って実行した場合は拒否する。
     */
    static string strength(const StrengthDatabaseTarget fromTarget, const bool fromTester) {
        if (fromTarget == STRENGTH_DB_STANDARD) {
            return CURRENCY_STRENGTH_DATABASE_FILE;
        }

        if (fromTarget == STRENGTH_DB_VERIFICATION) {
            return resolve(CURRENCY_STRENGTH_DATABASE_FILE, TESTER_DB_VERIFICATION, fromTester);
        }

        if (fromTester && fromTarget == STRENGTH_DB_PILOT) {
            return CURRENCY_STRENGTH_DATABASE_PILOT;
        }

        if (fromTester && fromTarget == STRENGTH_DB_BUILD) {
            return CURRENCY_STRENGTH_DATABASE_BUILD;
        }

        return "";
    }
};

#endif // MSTNG_DATABASE_DESTINATION_MQH
