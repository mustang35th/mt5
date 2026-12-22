//+------------------------------------------------------------------+
//|                                          H1EaOperationLogger.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNGH1EA_RUNTIME_OPERATIONLOGGER_MQH
#define MSTNGH1EA_RUNTIME_OPERATIONLOGGER_MQH

#include <MstngEaCommon\Runtime\EaOperationLogger.mqh>

/**
 * H1の時間足と既存の運用ログ出力先を指定する。
 */
class H1EaOperationLogger : public EaOperationLogger {
public:
    /**
     * 実行単位の識別情報と追記先を設定する。
     */
    void initialize(const string fromSymbol, const ulong fromMagic, const string fromRunUid) {
        this.initializeFor("H1Ea", PERIOD_H1, fromSymbol, fromMagic, fromRunUid);
    }
};

#endif
