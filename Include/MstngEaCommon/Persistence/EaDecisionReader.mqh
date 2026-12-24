//+------------------------------------------------------------------+
//|                                             EaDecisionReader.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNGEACOMMON_PERSISTENCE_EADECISIONREADER_MQH
#define MSTNGEACOMMON_PERSISTENCE_EADECISIONREADER_MQH

/**
 * M5・M15・H1の判定を1件検索し、読取要求の解放と取得有無の設定を担当する。
 * 列順と保存値の検証は各時間足のDecisionDaoに委ねる。
 */
template<typename Profile, typename DecisionEntity, typename DecisionDao>
class EaDecisionReader {
public:
    /**
     * 一件を読み取る。0件とDB障害を区別して返す。
     */
    static bool load(const int fromHandle, const string fromWhere, DecisionEntity &fromEntity, bool &fromFound) {
        fromFound = false;

        int request = DatabasePrepare(fromHandle, "SELECT " + DecisionDao::selectColumns()
            + " FROM " + Profile::decisions() + " WHERE " + fromWhere + " LIMIT 1");
        if (request == INVALID_HANDLE) {
            return false;
        }

        ResetLastError();
        if (!DatabaseRead(request)) {
            int errorCode = GetLastError();
            DatabaseFinalize(request);

            return errorCode == ERR_DATABASE_NO_MORE_DATA;
        }

        bool success = DecisionDao::read(request, fromEntity);
        DatabaseFinalize(request);
        fromFound = success;

        return success;
    }
};

#endif // MSTNGEACOMMON_PERSISTENCE_EADECISIONREADER_MQH
