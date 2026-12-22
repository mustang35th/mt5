//+------------------------------------------------------------------+
//|                                         EaTransactionManager.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNGEACOMMON_PERSISTENCE_EATRANSACTIONMANAGER_MQH
#define MSTNGEACOMMON_PERSISTENCE_EATRANSACTIONMANAGER_MQH

#include <MstngEaCommon\Persistence\EaSql.mqh>

/**
 * EAの書込トランザクションを制御する。接続とエラーの記録は呼出側が管理する。
 */
class EaTransactionManager {
public:
    /**
     * 所有権の確認より先に書込トランザクションを開始する。
     */
    static bool begin(const int fromHandle, string &fromFailure) {
        if (!EaSql::execute(fromHandle, "BEGIN IMMEDIATE")) {
            fromFailure = "TRANSACTION_BEGIN_FAILED";
            return false;
        }

        return true;
    }

    /**
     * 所有権喪失など、理由コードをそのまま返す場合も必ず取り消す。
     */
    static void rollback(const int fromHandle) {
        EaSql::execute(fromHandle, "ROLLBACK");
    }

    /**
     * commit失敗を含む途中失敗を取り消し、取消前のエラー番号を残す。
     */
    static bool complete(const int fromHandle, const bool fromSuccess, const string fromReason, string &fromFailure) {
        if (fromSuccess && EaSql::execute(fromHandle, "COMMIT")) {
            return true;
        }

        int errorCode = GetLastError();
        EaTransactionManager::rollback(fromHandle);
        fromFailure = fromReason + " error=" + IntegerToString(errorCode);

        return false;
    }
};

#endif
