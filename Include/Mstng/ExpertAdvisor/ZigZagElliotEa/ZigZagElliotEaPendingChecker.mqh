//+------------------------------------------------------------------+
//|                                 ZigZagElliotEaPendingChecker.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZIG_ZAG_ELLIOT_EA_PENDING_CHECKER_MQH
#define MSTNG_ZIG_ZAG_ELLIOT_EA_PENDING_CHECKER_MQH

#include <MstngEaCommon\Config\EaConfigInitializer.mqh>
#include <MstngEaCommon\Persistence\EaSql.mqh>
#include <MstngEaCommon\Persistence\EaTradeQuery.mqh>

/**
 * 旧時間足の照合結果。照合不能と取引なしを区別する。
 */
enum ZigZagElliotEaPendingState {
    eaPendingError,
    eaPendingNone,
    eaPendingPosition,
    eaPendingOrder,
    eaPendingDatabase
};

/**
 * 単体EAの識別情報を使い、口座と読取専用の取引DBを順に照合する。
 */
class ZigZagElliotEaPendingChecker {
public:
    /**
     * 起動時と引継ぎ中で同じ銘柄・Magic・復元キーを使用する。
     */
    void configure(const EaConfigInitializer &fromIdentity, const string fromTable) {
        this.symbol = fromIdentity.symbolName;
        this.magic = fromIdentity.magicNumber;
        this.context = fromIdentity.contextKey;
        this.database = fromIdentity.databaseFileName;
        this.table = fromTable;
    }

    /**
     * 照合不能時は完了扱いにしない。初回起動で存在しないDBは作成しない。
     */
    ZigZagElliotEaPendingState findPending() {
        for (int i = PositionsTotal() - 1; i >= 0; i--) {
            if (PositionGetTicket(i) == 0) {
                return eaPendingError;
            }

            if (PositionGetString(POSITION_SYMBOL) == this.symbol
                    && (ulong)PositionGetInteger(POSITION_MAGIC) == this.magic) {
                return eaPendingPosition;
            }
        }

        for (int i = OrdersTotal() - 1; i >= 0; i--) {
            if (OrderGetTicket(i) == 0) {
                return eaPendingError;
            }

            if (OrderGetString(ORDER_SYMBOL) == this.symbol
                    && (ulong)OrderGetInteger(ORDER_MAGIC) == this.magic) {
                return eaPendingOrder;
            }
        }

        if (!FileIsExist(this.database, FILE_COMMON)) {
            return eaPendingNone;
        }

        int handle = DatabaseOpen(this.database, DATABASE_OPEN_READONLY | DATABASE_OPEN_COMMON);
        if (handle == INVALID_HANDLE) {
            return eaPendingError;
        }

        long count = 0;
        bool success = EaSql::scalar(handle, "SELECT COUNT(*) FROM " + this.table
            + " WHERE " + EaTradeQuery::active(this.context), count);
        DatabaseClose(handle);

        if (!success) {
            return eaPendingError;
        }

        if (count > 0) {
            return eaPendingDatabase;
        }

        return eaPendingNone;
    }

private:
    /** 復元対象銘柄。 */
    string symbol;

    /** 単体EAと共通のMagic。 */
    ulong magic;

    /** 口座・銘柄・時間足別の復元キー。 */
    string context;

    /** LIVE用のCommon DB名。 */
    string database;

    /** 時間足別の取引テーブル。 */
    string table;
};

#endif // MSTNG_ZIG_ZAG_ELLIOT_EA_PENDING_CHECKER_MQH
