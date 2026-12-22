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
     * 検出済みの監査欠落があるコンテキストでは初回回数を推測復元しない。
     */
    static bool hasAuditGap(const int fromHandle, const string fromRuns, const string fromContext, bool &fromFound) {
        long count = 0;
        bool success = EaSql::scalar(fromHandle,
            "SELECT COUNT(*) FROM " + fromRuns + " WHERE context_key=" + EaSql::text(fromContext)
            + " AND error_text LIKE '%AUDIT_STATE_LOST%'", count);

        if (success) {
            fromFound = count > 0;
        }

        return success;
    }

    /**
     * Judge OFFを挟んでも同じシグナルの最終回数を復元する。
     */
    static bool loadSignalCount(const int fromHandle, const string fromDecisions,
            const string fromContext, const long fromReferenceTime, const string fromSide, int &fromCount) {
        long count = 0;
        bool success = EaSql::scalar(fromHandle,
            "SELECT COALESCE(MAX(signal_count),0) FROM " + fromDecisions + " WHERE context_key="
            + EaSql::text(fromContext) + " AND signal_reference_time="
            + IntegerToString(fromReferenceTime) + " AND signal_side=" + EaSql::text(fromSide)
            + " AND is_judge_matched=1", count);

        if (success && count >= 0 && count <= INT_MAX) {
            fromCount = (int)count;
            return true;
        }

        return false;
    }

    /**
     * 候補跨ぎ決済を要求した最後の対象バーを復元する。
     */
    static bool loadCrossBlockedBar(const int fromHandle, const string fromEvents, const string fromTrades,
            const string fromSeconds, const string fromContext, datetime &fromBar) {
        long bar = 0;
        bool success = EaSql::scalar(fromHandle,
            "SELECT COALESCE(MAX((e.server_time/" + fromSeconds + ")*" + fromSeconds + "),0)"
            + " FROM " + fromEvents + " e JOIN " + fromTrades + " t ON t.id=e.trade_id"
            + " WHERE t.context_key=" + EaSql::text(fromContext)
            + " AND e.event_type='EXIT_REQUEST' AND e.exit_intent_reason IS NOT NULL", bar);

        if (success) {
            fromBar = (datetime)bar;
        }

        return success;
    }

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
