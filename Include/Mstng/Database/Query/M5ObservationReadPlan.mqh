//+------------------------------------------------------------------+
//|                                        M5ObservationReadPlan.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_M5_OBSERVATION_READ_PLAN_MQH
#define MSTNG_M5_OBSERVATION_READ_PLAN_MQH

#include <Mstng\Database\Query\M5ObservationReadData.mqh>

/**
 * 保存M5観測のSQLに渡す半開区間。
 */
struct M5ObservationReadInterval {
    /** 先頭時刻。 */
    datetime startTime;

    /** 終了時刻（含まない）。 */
    datetime endTime;
};

/**
 * 保存M5観測の読込範囲を決める。DB更新番号の取得とSQLの実行は読取側で行う。
 */
struct M5ObservationReadPlan {
    /** 全件または末尾差分の開始時刻。範囲再利用時も表示開始を維持する。 */
    datetime readStartTime;

    /** 重複区間を既存配列から復元する場合true。 */
    bool reusedRange;

    /** SQLで取得する区間数。 */
    int count;

    /** 再利用区間を除いた前後最大2区間。 */
    M5ObservationReadInterval ranges[2];

    /**
     * Run・列・分析設定・ID上限が連続する時だけ差分を許可し、遅れて追加された時刻も含める。
     */
    void prepare(const M5ObservationReadRequest &fromRequest, const long fromRunId, const long fromMaxId,
            const bool fromSameSignature, const datetime fromInsertedStart) {
        this.readStartTime = fromRequest.startTime;
        this.reusedRange = false;
        this.count = 0;
        if (fromRequest.cachedRunId == fromRunId && fromRequest.previousMaxId > 0
                && fromMaxId >= fromRequest.previousMaxId && fromSameSignature
                && fromRequest.incrementalStart > fromRequest.startTime
                && fromRequest.incrementalStart < fromRequest.endTime) {
            this.readStartTime = fromRequest.incrementalStart;
            if (fromInsertedStart > 0 && fromInsertedStart >= fromRequest.startTime
                    && fromInsertedStart < this.readStartTime) {
                this.readStartTime = fromInsertedStart;
            }
        }

        // 先頭の時間内で代表が削除・交替しても、次候補の波動を必ず取得する。
        if (fromRequest.allowLiveH1Read && this.readStartTime > fromRequest.startTime) {
            this.readStartTime = (datetime)MathMax(fromRequest.startTime, this.readStartTime / 3600 * 3600);
        }

        this.addRange(this.readStartTime, fromRequest.endTime);
    }

    /**
     * 前後の時間境界がそろい、表示範囲全体を取得する時だけH1用の列選択を使う。
     */
    bool canUseHourlyProjection(const M5ObservationReadRequest &fromRequest) const {
        return fromRequest.allowLiveH1Read && fromRequest.markersOnly && !this.reusedRange
            && this.readStartTime == fromRequest.startTime && fromRequest.startTime % 3600 == 0
            && fromRequest.endTime % 3600 == 0;
    }

    /**
     * 一覧の範囲再利用を検討できる場合だけ、呼出側でDB更新番号を照合する。
     */
    bool canReuseRange(const M5ObservationReadRequest &fromRequest, const long fromRunId,
            const long fromMaxId, const bool fromSameSignature) const {
        return fromRequest.markersOnly && fromRequest.incrementalStart == 0
            && fromRequest.reuseRange.startTime >= fromRequest.startTime
            && fromRequest.reuseRange.startTime < fromRequest.reuseRange.endTime
            && fromRequest.reuseRange.endTime <= fromRequest.endTime
            && fromRequest.cachedRunId == fromRunId && fromSameSignature
            && fromRequest.previousMaxId > 0 && fromMaxId == fromRequest.previousMaxId
            && fromRequest.reuseVersion > 0;
    }

    /**
     * 更新番号の一致を確認した重複区間を除外し、時刻順に不足分だけを残す。
     */
    void reuse(const M5ObservationReadRequest &fromRequest) {
        this.reusedRange = true;
        this.count = 0;
        this.addRange(fromRequest.startTime, fromRequest.reuseRange.startTime);
        this.addRange(fromRequest.reuseRange.endTime, fromRequest.endTime);
    }

private:
    /**
     * 空区間ではSQLを実行しない。
     */
    void addRange(const datetime fromStart, const datetime fromEnd) {
        if (fromStart < fromEnd) {
            this.ranges[this.count].startTime = fromStart;
            this.ranges[this.count].endTime = fromEnd;
            this.count++;
        }
    }
};

#endif // MSTNG_M5_OBSERVATION_READ_PLAN_MQH
