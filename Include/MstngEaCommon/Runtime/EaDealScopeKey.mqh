//+------------------------------------------------------------------+
//|                                               EaDealScopeKey.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_EA_DEAL_SCOPE_KEY_MQH
#define MSTNG_EA_DEAL_SCOPE_KEY_MQH

/**
 * 実口座はサーバーと口座番号、テスターはRun単位で約定番号を識別する。
 * 呼び出し側が指定した識別情報のみを使い、対象口座の切替を混同しない。
 */
class EaDealScopeKey {
public:
    /**
     * イベント作成と保存前の照合で同じ識別キーを生成する。
     */
    static string build(const bool fromTester, const string fromServer, const long fromLogin,
            const string fromRunUid, const string fromTicket) {
        if (fromTester) {
            return "TESTER|" + fromRunUid + "|" + fromTicket;
        }

        return "LIVE|" + fromServer + "|" + IntegerToString(fromLogin) + "|" + fromTicket;
    }
};

#endif // MSTNG_EA_DEAL_SCOPE_KEY_MQH
