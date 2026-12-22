//+------------------------------------------------------------------+
//|                                             EaRecoveryReader.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNGEACOMMON_PERSISTENCE_EARECOVERYREADER_MQH
#define MSTNGEACOMMON_PERSISTENCE_EARECOVERYREADER_MQH

#include <MstngEaCommon\Persistence\EaSql.mqh>

/**
 * EAごとの固定テーブル・列名を使い、シグナル回数と隔離前のSL候補を読み出す。
 */
class EaRecoveryReader {
public:
    /**
     * 全保存済みシグナルの回数を復元する。
     */
    static bool loadSignalCounts(const int fromHandle, const string fromDecisions,
            const string fromContext, long &fromTimes[],
            string &fromSides[], int &fromCounts[]) {
        ArrayResize(fromTimes, 0);
        ArrayResize(fromSides, 0);
        ArrayResize(fromCounts, 0);

        int request = DatabasePrepare(fromHandle,
            "SELECT signal_reference_time,signal_side,MAX(signal_count) FROM " + fromDecisions
            + " WHERE context_key=" + EaSql::text(fromContext)
            + " AND is_judge_matched=1 GROUP BY signal_reference_time,signal_side"
            + " ORDER BY signal_reference_time,signal_side");
        if (request == INVALID_HANDLE) {
            return false;
        }

        bool success = true;
        int count = 0;
        while (true) {
            ResetLastError();
            if (!DatabaseRead(request)) {
                success = GetLastError() == ERR_DATABASE_NO_MORE_DATA;
                break;
            }

            long referenceTime = 0;
            long signalCount = 0;
            string side = "";
            if (!DatabaseColumnLong(request, 0, referenceTime)
                    || !DatabaseColumnText(request, 1, side)
                    || !DatabaseColumnLong(request, 2, signalCount)
                    || signalCount < 1 || signalCount > INT_MAX
                    || ArrayResize(fromTimes, count + 1) < 0
                    || ArrayResize(fromSides, count + 1) < 0
                    || ArrayResize(fromCounts, count + 1) < 0) {
                success = false;
                break;
            }

            fromTimes[count] = referenceTime;
            fromSides[count] = side;
            fromCounts[count] = (int)signalCount;
            count++;
        }

        DatabaseFinalize(request);

        return success;
    }

    /**
     * 型変換前のpending全7列を、SQLite実型・SQL値付きCanonical Textで取得する。
     * 列名の後の長さは型とSQLリテラルを合わせたUTF-8バイト数とする。
     */
    static bool loadPendingRaw(const int fromHandle, const string fromTrades, const string fromColumns,
            const string fromBarColumn, const string fromPrefix, const long fromTradeId,
            string &fromText, string &fromFailure) {
        fromText = "";

        if (fromTradeId <= 0) {
            fromFailure = "PENDING_RAW_TRADE_ID_INVALID";
            return false;
        }

        int request = DatabasePrepare(fromHandle,
            "SELECT " + fromColumns
            + " FROM " + fromTrades + " WHERE id=" + IntegerToString(fromTradeId));
        if (request == INVALID_HANDLE) {
            fromFailure = "PENDING_RAW_READ_FAILED";
            return false;
        }

        if (!DatabaseRead(request)) {
            DatabaseFinalize(request);
            fromFailure = "PENDING_RAW_READ_FAILED";
            return false;
        }

        string columns[] = {
            "pending_stop_loss_kind", fromBarColumn, "pending_stop_loss",
            "pending_stop_loss_pivot_time", "pending_stop_loss_pivot_rate",
            "pending_stop_loss_latest_time", "pending_stop_loss_action_uid"
        };
        string canonical = fromPrefix;
        bool success = true;
        for (int i = 0; i < ArraySize(columns); i++) {
            string actualType = "";
            string actualValue = "";
            if (!DatabaseColumnText(request, i * 2, actualType)
                    || !DatabaseColumnText(request, i * 2 + 1, actualValue)) {
                success = false;
                break;
            }

            string value = actualType + ":" + actualValue;
            uchar bytes[];
            int size = StringToCharArray(value, bytes, 0, WHOLE_ARRAY, CP_UTF8);
            if (size < 1) {
                success = false;
                break;
            }

            canonical += "|" + columns[i] + "#" + IntegerToString(size - 1) + "=" + value;
        }

        DatabaseFinalize(request);
        if (!success) {
            fromFailure = "PENDING_RAW_READ_FAILED";
            return false;
        }

        fromText = canonical;

        return true;
    }
};

#endif
