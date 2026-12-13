//+------------------------------------------------------------------+
//|                                                      EaClock.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNGEACOMMON_RUNTIME_EACLOCK_MQH
#define MSTNGEACOMMON_RUNTIME_EACLOCK_MQH

#include <Mstng\Util\Util.mqh>

/**
 * LIVEの単調経過時間とTesterの再現可能な経過時間を提供する。
 */
class EaClock {
public:
    /**
     * 再試行間隔専用のミリ秒値。DBへ日時として保存しない。
     * Testerではテスト実行速度で再試行回数が変わらないようserver時刻を使う。
     */
    static ulong milliseconds() {
        if (Util::isStrategyTester()) {
            return (ulong)TimeCurrent() * 1000;
        }

        return GetTickCount64();
    }
};

#endif
