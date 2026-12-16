//+------------------------------------------------------------------+
//|                                     M5ObservationRefreshPlan.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_INDICATOR_M5_OBSERVATION_REFRESH_PLAN_MQH
#define MSTNG_INDICATOR_M5_OBSERVATION_REFRESH_PLAN_MQH

#include <Mstng\Indicator\ZigZagElliot\Observation\Read\M5ObservationReadState.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\Update\M5ObservationRefreshPolicy.mqh>

/**
 * 保存M5観測の更新1回分の読込判断を保持する。
 * 参照元のリセット前に方針を決め、リセット後の状態から差分開始位置を求める。
 */
class M5ObservationRefreshPlan {
public:
    /** 表示側で実行する処理。 */
    ENUM_M5_OBSERVATION_READ_ACTION action;

    /** 前回読み込んだ表示範囲から変わった場合true。 */
    bool rangeChanged;

    /**
     * 可視範囲の取得前に、足の更新と時刻の巻戻りを判定する。
     */
    bool prepare(M5ObservationReadState &fromState, M5ObservationRefresh &fromRefresh,
            const datetime fromChartBarTime, const bool fromViewChanged) {
        this.chartBarTime = fromChartBarTime;
        this.viewChanged = fromViewChanged;

        return M5ObservationRefreshPolicy::prepareCheck(fromState, fromRefresh, this.chartBarTime, this.viewChanged);
    }

    /**
     * 可視範囲と参照元の変更を反映し、再描画・延期・再接続を含む処理を決める。
     */
    void resolve(M5ObservationReadState &fromState, const M5ObservationRefresh &fromRefresh,
            const bool fromSourceChanged) {
        this.rangeChanged = fromRefresh.startTime != fromState.getLoadedStart()
            || fromRefresh.endTime != fromState.getLoadedEnd();
        this.action = M5ObservationRefreshPolicy::resolveAction(fromState, fromRefresh, this.viewChanged,
            this.rangeChanged, fromSourceChanged, fromRefresh.clockRewound);
    }

    /**
     * 読込に進む場合のみ、前回の範囲を上書きする前に差分と再利用の範囲を確定する。
     */
    void beginAttempt(M5ObservationReadState &fromState, M5ObservationRefresh &fromRefresh,
            const int fromRecordCount) const {
        M5ObservationRefreshPolicy::prepareReadRange(fromState, fromRefresh, this.action, this.rangeChanged,
            this.viewChanged, fromRecordCount);
        fromState.beginAttempt(fromRefresh.nowTick, this.chartBarTime, fromRefresh.knownTime,
            fromRefresh.startTime, fromRefresh.endTime);
    }

private:
    /** 確認開始時のチャートの現在足。 */
    datetime chartBarTime;

    /** チャートの表示操作による更新の場合true。 */
    bool viewChanged;
};

#endif // MSTNG_INDICATOR_M5_OBSERVATION_REFRESH_PLAN_MQH
