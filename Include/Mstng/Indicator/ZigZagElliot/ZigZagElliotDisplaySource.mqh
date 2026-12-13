//+------------------------------------------------------------------+
//|                                    ZigZagElliotDisplaySource.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZIG_ZAG_ELLIOT_DISPLAY_SOURCE_MQH
#define MSTNG_ZIG_ZAG_ELLIOT_DISPLAY_SOURCE_MQH

#include <Mstng\Util\Util.mqh>

/**
 * 保存アラートとM5観測の表示で参照するデータのモードを決定する。
 * 通常チャートではM5観測だけが設定によりテスターの履歴を選択できる。
 */
class ZigZagElliotDisplaySource {
public:
    /**
     * テスター実行中またはテスター履歴指定時にTESTERを返す。
     */
    static string resolveMode(const bool fromUseTesterData) {
        if (Util::isStrategyTester() || fromUseTesterData) {
            return "TESTER";
        }

        return "LIVE";
    }

    /**
     * 補正DBの選択と読込条件を表示中の観測モードに合わせる。
     */
    static bool isTesterMode(const string fromSourceMode) {
        return fromSourceMode == "TESTER";
    }
};

#endif // MSTNG_ZIG_ZAG_ELLIOT_DISPLAY_SOURCE_MQH
