//+------------------------------------------------------------------+
//|                                             H1EaInstanceLock.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNGH1EA_RUNTIME_INSTANCELOCK_MQH
#define MSTNGH1EA_RUNTIME_INSTANCELOCK_MQH

#include <MstngEaCommon\Runtime\EaInstanceLock.mqh>

/**
 * H1専用の排他ファイルを従来のCommonフォルダーに作成する。
 */
class H1EaInstanceLock : public EaInstanceLock {
public:
    /**
     * 同一口座・シンボル・Magicの管理権を取得する。
     */
    bool acquire(const string fromScope) {
        return this.acquireFor("MstngH1Ea", fromScope);
    }
};

#endif
