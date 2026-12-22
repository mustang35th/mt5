//+------------------------------------------------------------------+
//|                                             M5EaInstanceLock.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNGM5EA_RUNTIME_INSTANCELOCK_MQH
#define MSTNGM5EA_RUNTIME_INSTANCELOCK_MQH

#include <MstngEaCommon\Runtime\EaInstanceLock.mqh>

/**
 * M5専用の排他ファイルを従来のCommonフォルダーに作成する。
 */
class M5EaInstanceLock : public EaInstanceLock {
public:
    /**
     * 同一口座・シンボル・Magicの管理権を取得する。
     */
    bool acquire(const string fromScope) {
        return this.acquireFor("MstngM5Ea", fromScope);
    }
};

#endif
