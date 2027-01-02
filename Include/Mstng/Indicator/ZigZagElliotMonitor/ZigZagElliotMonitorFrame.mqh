//+------------------------------------------------------------------+
//|                                     ZigZagElliotMonitorFrame.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZIGZAG_ELLIOT_MONITOR_FRAME_MQH
#define MSTNG_ZIGZAG_ELLIOT_MONITOR_FRAME_MQH

#include <Mstng\Elliot\ElliotTimeFrameRange.mqh>
#include <Mstng\Indicator\ZigZagElliot\Alert\Policy\ZigZagElliotEntryPolicy.mqh>
#include <Mstng\Indicator\ZigZagElliot\Alert\Policy\ZigZagElliotEntryText.mqh>

/**
 * 監視元のチャート足に対応する表示と選定条件を返す。時間足変更時は再初期化される。
 */
class MonitorFrame {
public:
    /**
     * 専用判定を利用できる監視足だけを許可する。
     */
    static bool supported(const ENUM_TIMEFRAMES fromFrame) {
        return fromFrame == PERIOD_M1 || fromFrame == PERIOD_M5;
    }

    /**
     * 一覧、通知とシグナル識別に使う監視足名を返す。
     */
    static string label() {
        if (_Period == PERIOD_M5) {
            return "M5";
        }

        return "M1";
    }

    /**
     * 波動条件の上位足名を返す。
     */
    static string upperLabel() {
        return TimeUtil::convertTimeFrameToString(ZigZagElliotEntryText::upperFrame(_Period));
    }

    /**
     * 判定する主波の組を返す。
     */
    static string waves() {
        return ZigZagElliotEntryText::wavePair(_Period);
    }

    /**
     * 一覧に表示するD1から監視足までの方向列数を返す。
     */
    static int directionCount() {
        return ElliotTimeFrameRange::countThrough(_Period) - ElliotTimeFrameRange::indexOf(PERIOD_D1);
    }

    /**
     * 自動表示直前のスプレッド再確認に使う上限（pips）を返す。
     */
    static double spreadLimit() {
        if (_Period == PERIOD_M5) {
            return ZZE_M5_SPREAD_LIMIT_PIPS;
        }

        return ZZE_M1_SPREAD_LIMIT_PIPS;
    }

    /**
     * 通常版と同じH1値幅の閾値区分を使う。
     */
    static H1RangeWarningMode rangeMode() {
        ZigZagElliotEntryPolicy policy;
        policy.load(_Period);

        return policy.rangeMode;
    }
};

#endif // MSTNG_ZIGZAG_ELLIOT_MONITOR_FRAME_MQH
