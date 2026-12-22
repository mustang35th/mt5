//+------------------------------------------------------------------+
//|                                            M15EaInstanceLock.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNGM15EA_RUNTIME_INSTANCELOCK_MQH
#define MSTNGM15EA_RUNTIME_INSTANCELOCK_MQH

#include <MstngEaCommon\Runtime\EaInstanceLock.mqh>

/**
 * M15専用の排他ファイルを従来のCommonフォルダーに作成する。
 */
class M15EaInstanceLock : public EaInstanceLock {
public:
    /**
     * 同一口座・シンボル・Magicの管理権を取得する。
     */
    bool acquire(const string fromScope) {
        return this.acquireFor("MstngM15Ea", fromScope);
    }
};

#endif
