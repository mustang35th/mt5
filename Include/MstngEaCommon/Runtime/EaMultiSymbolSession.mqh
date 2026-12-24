//+------------------------------------------------------------------+
//|                                         EaMultiSymbolSession.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_EA_MULTI_SYMBOL_SESSION_MQH
#define MSTNG_EA_MULTI_SYMBOL_SESSION_MQH

#include <MstngEaCommon\Runtime\EaTextUtil.mqh>

/**
 * 親の起動を識別する全通貨共通のセッションIDを生成する。
 * 通貨別のRun識別子と排他範囲は各Configで管理する。
 */
class EaMultiSymbolSession {
public:
    /**
     * 時間足の識別子と実行モードに続けて、口座・チャート・起動時計を記録する。
     */
    static string create(const string fromTimeFrameLabel, const string fromSourceMode) {
        return EaTextUtil::hash(fromTimeFrameLabel + "_EA_SESSION_V1|" + fromSourceMode + "|"
            + AccountInfoString(ACCOUNT_SERVER) + "|" + IntegerToString(AccountInfoInteger(ACCOUNT_LOGIN))
            + "|" + IntegerToString(ChartID()) + "|" + IntegerToString(TimeLocal())
            + "|" + EaTextUtil::ticket(GetTickCount64()) + "|" + EaTextUtil::ticket(GetMicrosecondCount()));
    }
};

#endif // MSTNG_EA_MULTI_SYMBOL_SESSION_MQH
