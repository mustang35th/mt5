//+------------------------------------------------------------------+
//|                                      ElliotUpdateDetailScope.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ELLIOT_UPDATE_DETAIL_SCOPE_MQH
#define MSTNG_ELLIOT_UPDATE_DETAIL_SCOPE_MQH

#include <Mstng\Indicator\ZigZagElliot\Timing\ElliotUpdateDetail.mqh>

/**
 * 区間を抜けるときにタイマー内の経過時間を確定する。早期終了時も同じ区間に加算する。
 */
class ElliotUpdateDetailScope {
public:
    /**
     * 復元を伴う場合だけ計測するなど、任意の条件で開始する。
     */
    ElliotUpdateDetailScope(const ElliotUpdatePart fromPart, const bool fromEnabled = true) {
        this.part = fromPart;
        this.started = 0;
        if (fromEnabled) {
            this.started = ElliotUpdateDetail::start();
        }
    }

    /**
     * 開始しなかった区間は集計しない。
     */
    ~ElliotUpdateDetailScope() {
        ElliotUpdateDetail::finish(this.part, this.started);
    }

private:
    /** 集計先。 */
    ElliotUpdatePart part;

    /** 開始時刻（マイクロ秒）。 */
    ulong started;
};

#endif // MSTNG_ELLIOT_UPDATE_DETAIL_SCOPE_MQH
