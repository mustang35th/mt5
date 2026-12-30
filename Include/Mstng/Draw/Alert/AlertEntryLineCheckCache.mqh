//+------------------------------------------------------------------+
//|                                     AlertEntryLineCheckCache.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ALERT_ENTRY_LINE_CHECK_CACHE_MQH
#define MSTNG_ALERT_ENTRY_LINE_CHECK_CACHE_MQH

#include <Mstng\Draw\Cache\DrawObjectAuditSchedule.mqh>
#include <Mstng\Draw\Cache\DrawObjectAuditSettings.mqh>

/**
 * 保存ENTRY線の同一配列について、通常線がないことを確認した時刻を保持する。
 * 所有名の一致は描画側で確認し、形成中の足では結果を再利用しない。
 */
class AlertEntryLineCheckCache {
public:
    /**
     * 初回描画、全消去、通常線の追加時に再照合を要求する。
     */
    void invalidate() {
        this.checkedAt = 0;
        this.reusable = false;
    }

    /**
     * 時刻の逆行・期限切れ・配列更新の場合は今回の巡回から確認し直す。
     */
    void begin(const bool fromSameMarkers, const ulong fromNow) {
        ulong interval = drawAuditEntryReuseMs;
        if (DrawObjectAuditSchedule::hasDeleteEvents() && (DrawChartActivity::behind() || DrawChartActivity::minimized())) {
            interval = drawAuditEntryBackgroundMs;
        }

        this.reusable = fromSameMarkers && this.checkedAt > 0 && fromNow >= this.checkedAt
            && fromNow - this.checkedAt < interval;
        if (!this.reusable) {
            if (!fromSameMarkers || this.checkedAt == 0 || fromNow < this.checkedAt) {
                DrawWorkload::recordCheck(entryCheckRefresh);
            } else {
                DrawWorkload::recordCheck(entryCheckExpired);
            }

            this.checkedAt = fromNow;
        }
    }

    /**
     * 判定可能時刻までに確定した足だけを再利用する。
     */
    bool canReuse(const datetime fromBarTime, const ENUM_TIMEFRAMES fromPeriod, const datetime fromKnownTime) {
        if (!this.reusable) {
            return false;
        }

        int seconds = PeriodSeconds(fromPeriod);

        if (seconds <= 0 || fromBarTime + seconds > fromKnownTime) {
            DrawWorkload::recordCheck(entryCheckForming);

            return false;
        }

        DrawWorkload::recordCheck(entryCheckReuse);

        return true;
    }

private:
    /** 通常線を確認した巡回の開始時刻（ミリ秒）。 */
    ulong checkedAt;

    /** 今回の巡回で確定足の照合を省略できる場合true。 */
    bool reusable;
};

#endif // MSTNG_ALERT_ENTRY_LINE_CHECK_CACHE_MQH
