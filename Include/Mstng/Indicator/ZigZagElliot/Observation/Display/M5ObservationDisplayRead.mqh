//+------------------------------------------------------------------+
//|                                     M5ObservationDisplayRead.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZZE_M5_OBSERVATION_DISPLAY_READ_MQH
#define MSTNG_ZZE_M5_OBSERVATION_DISPLAY_READ_MQH

#include <Mstng\Common\MarketContext.mqh>
#include <Mstng\Database\Query\M5ObservationCorrectionMarkerReader.mqh>
#include <Mstng\Database\Query\ZigZagElliotM5ObservationHistoryData.mqh>
#include <Mstng\Database\Query\ZigZagElliotM5ObservationHistoryReader.mqh>
#include <Mstng\Draw\Cache\DrawChartViewCache.mqh>
#include <Mstng\Draw\Chart\ChartMouseMoveSubscription.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\Display\M5ObservationDisplayRange.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\Display\M5ObservationVisibleRangeCache.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\Read\M5ObservationDataLoader.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\Read\M5ObservationReadSource.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\Read\M5ObservationReadState.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\Read\M5ObservationRefreshPlan.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\Update\M5ObservationRefreshPolicy.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\Update\M5ObservationUpdateTiming.mqh>
#include <Mstng\Indicator\ZigZagElliot\ZigZagElliotConfig.mqh>
#include <Mstng\Util\Util.mqh>

/**
 * 保存観測の読込状態を保持し、更新確認と可視範囲の取得、履歴読込を行う。
 */
class M5ObservationDisplayRead {
protected:
    /** 表示対象の銘柄とチャート時間足。 */
    MarketContext marketContext;

    /** 起動時に固定する表示設定。 */
    ZigZagElliotConfig config;

    /** 保存観測更新1回の区間別所要時間。 */
    M5ObservationUpdateTiming updateTiming;

    /** 順位帯などと共同管理する、ホバー用のマウス移動通知。 */
    ChartMouseMoveSubscription mouseMoveSubscription;

    /** 読み取り専用の観測DB接続。 */
    ZigZagElliotM5ObservationHistoryReader reader;

    /** 表示配列と同じ期間の補正マーカーを照合する読取接続。 */
    M5ObservationCorrectionMarkerReader correctionMarkers;

    /** Run・取得範囲・試行時刻・正常反映済みDB情報。 */
    M5ObservationReadState readState;

    /** 表示操作・足・履歴本数が変わらない間の可視範囲。 */
    M5ObservationVisibleRangeCache visibleRangeCache;

    /**
     * 端末とチャートごとの巡回位相、指定Runを読込状態に設定する。
     */
    void initializeRefreshState() {
        this.pollPhase = M5ObservationRefreshPolicy::resolvePollPhase(TerminalInfoString(TERMINAL_DATA_PATH), ChartID());
        this.readState.setRunId(this.config.m5ObservationDisplayRunId);
    }

    /**
     * 同じ入口時刻で足・サーバー時刻・巡回位相を取得し、範囲確認が必要か判定する。
     */
    bool prepareObservationCheck(const bool fromViewChanged, M5ObservationRefresh &fromRefresh,
            M5ObservationRefreshPlan &fromPlan, datetime &fromChartBarTime) {
        ulong nowTick = GetTickCount64();
        this.updateTiming.enter(observationSeries, GetMicrosecondCount());
        fromChartBarTime = DrawChartViewCache::barTime(this.marketContext.symbolName, this.marketContext.timeFrame, 0);
        this.updateTiming.enter(observationPrepare, GetMicrosecondCount());
        fromRefresh.knownTime = TimeCurrent();
        fromRefresh.nowTick = nowTick;
        fromRefresh.pollPhase = this.pollPhase;

        return fromPlan.prepare(this.readState, fromRefresh, fromChartBarTime, fromViewChanged);
    }

    /**
     * マウス移動の購読を確認し、今回の表示範囲を取得する。履歴不足なら呼び出し側へ失敗を返す。
     */
    bool prepareObservationRange(M5ObservationRefresh &fromRefresh, const datetime fromChartBarTime,
            const bool fromForce) {
        this.readState.markChecked(fromRefresh.nowTick);
        this.updateTiming.setPath(M5_OBSERVATION_PATH_RANGE);
        this.updateTiming.enter(observationMouseSubscription, GetMicrosecondCount());
        this.mouseMoveSubscription.acquire(ChartID());
        this.updateTiming.enter(observationPrepare, GetMicrosecondCount());
        datetime startTime = 0;
        datetime endTime = 0;
        bool limited = false;
        if (fromRefresh.knownTime <= 0 || !this.getVisibleRange(fromRefresh.nowTick, fromChartBarTime,
                fromForce || Util::isStrategyTester(), startTime, endTime, limited)) {
            return false;
        }

        fromRefresh.startTime = startTime;
        fromRefresh.endTime = endTime;
        fromRefresh.limited = limited;

        return true;
    }

    /**
     * 設定Runと差分読込状態を分けて渡し、観測の取得または再利用を行う。
     */
    bool readObservations(const M5ObservationReadSource &fromSource, M5ObservationRefresh &fromRefresh,
            M5ObservationHistoryRecord &fromSaved[], string &fromError) {
        return M5ObservationDataLoader::read(fromSource, this.reader, this.correctionMarkers, this.readState,
            this.updateTiming, fromRefresh, fromSaved, fromError);
    }

private:
    /** 初期化時に決めた定期読込の担当時刻（ミリ秒）。 */
    ulong pollPhase;

    /**
     * 可視チャート足を上限内のM5枠へ対応付ける。H1は1時間を分断しない。
     * 通常更新は最大15秒再利用し、表示変更・新足・履歴変化では取り直す。
     */
    bool getVisibleRange(const ulong fromNowTick, const datetime fromBarTime, const bool fromForce,
            datetime &fromStart, datetime &fromEnd, bool &fromLimited) {
        this.updateTiming.enter(observationSeries, GetMicrosecondCount());
        int barCount = DrawChartViewCache::barCount(this.marketContext.symbolName, this.marketContext.timeFrame);
        this.updateTiming.enter(observationPrepare, GetMicrosecondCount());
        if (this.visibleRangeCache.tryGet(fromNowTick, fromBarTime, barCount, fromForce,
                fromStart, fromEnd, fromLimited)) {
            return true;
        }

        this.visibleRangeCache.invalidate();
        if (!M5ObservationDisplayRange::getVisibleRange(this.marketContext, fromStart, fromEnd, fromLimited,
                GetPointer(this.updateTiming))) {
            return false;
        }

        this.visibleRangeCache.store(fromNowTick, fromBarTime, barCount, fromStart, fromEnd, fromLimited);

        return true;
    }
};

#endif // MSTNG_ZZE_M5_OBSERVATION_DISPLAY_READ_MQH
