//+------------------------------------------------------------------+
//|                                          M5EaOperationLogger.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNGM5EA_RUNTIME_OPERATIONLOGGER_MQH
#define MSTNGM5EA_RUNTIME_OPERATIONLOGGER_MQH

#include <MstngEaCommon\Runtime\EaOperationLogger.mqh>

/**
 * M5の時間足と既存の運用ログ出力先を指定する。
 */
class M5EaOperationLogger : public EaOperationLogger {
public:
    /**
     * 実行単位の識別情報と追記先を設定する。
     */
    void initialize(const string fromSymbol, const ulong fromMagic, const string fromRunUid) {
        this.initializeFor("M5Ea", PERIOD_M5, fromSymbol, fromMagic, fromRunUid);
    }
};

#endif
