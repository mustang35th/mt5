//+------------------------------------------------------------------+
//|                                     ElliotPanelCheckSchedule.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ELLIOT_PANEL_CHECK_SCHEDULE_MQH
#define MSTNG_ELLIOT_PANEL_CHECK_SCHEDULE_MQH

/**
 * 波動パネルの配置と経過時間から、次に照合する背景と行を決定する。
 */
class ElliotPanelCheckSchedule {
public:
    /**
     * 全行照合から開始する。
     */
    void initialize() {
        this.distributed = false;
        this.auditRow = 0;
        this.invalidate();
    }

    /**
     * 通常版で同じ配置を再描画する場合だけ巡回を許可する。
     */
    void setDistributed(const bool fromEnabled) {
        this.distributed = fromEnabled;
        this.invalidate();
    }

    /**
     * 表示モード・配置の切替後は固定背景と行の全件確認から再開する。
     */
    void invalidate() {
        this.quiet = false;
        this.auditRows = "";
        this.fixedTick = 0;
        this.rowTick = 0;
        this.statisticsTick = 0;
        this.checkHeader = false;
    }

    /**
     * 前回と同じ配置のときだけ巡回を許可する。
     */
    bool begin(const string fromRows, const bool fromStable, const bool fromQuiet = false) {
        bool distribute = this.distributed && fromStable && fromRows == this.auditRows;
        this.quiet = distribute && fromQuiet;
        this.auditRows = fromRows;
        this.now = GetTickCount64();

        return distribute;
    }

    /**
     * 枠と見出しは交互に確認する。削除通知のある静止中は15秒間隔とする。
     */
    bool fixedDue(const bool fromDistributed) {
        if (fromDistributed && !this.due(this.now, this.fixedTick, 500, 15000)) {
            return false;
        }

        this.fixedTick = this.now;

        return true;
    }

    /**
     * 今回確認する固定背景が見出しかを返す。
     */
    bool isHeader() { return this.checkHeader; }

    /**
     * 固定背景の確認成功後に次の対象へ進む。
     */
    void advanceFixed(const bool fromDistributed) {
        this.checkHeader = fromDistributed && !this.checkHeader;
    }

    /**
     * 行は通常1秒、静止中20秒ごとに2行ずつ、全件確認では先頭から調べる。
     */
    int rowLimit(const int fromCount, const bool fromDistributed) {
        if (fromDistributed && !this.due(this.now, this.rowTick, 1000, 20000)) {
            return 0;
        }

        this.rowTick = this.now;
        if (fromDistributed) {
            return MathMin(2, fromCount);
        }

        this.auditRow = 0;

        return fromCount;
    }

    /**
     * 確認対象の行を返し、次回の位置へ進める。
     */
    int nextRow(const int fromCount) {
        if (this.auditRow >= fromCount) {
            this.auditRow = 0;
        }

        int index = this.auditRow;
        this.auditRow++;

        return index;
    }

    /**
     * 展開した統計表の確認は通常2秒、静止中30秒間隔に抑える。
     */
    bool statisticsDue(const bool fromDistributed) {
        if (fromDistributed && !this.due(this.now, this.statisticsTick, 2000, 30000)) {
            return false;
        }

        this.statisticsTick = this.now;

        return true;
    }

private:
    /** 同じ描画内で使う確認時刻。 */
    ulong now;

    /** 巡回を許可する場合true。 */
    bool distributed;

    /** 表示が安定し、削除通知による復旧を利用できる場合true。 */
    bool quiet;

    /** 安定した次回描画で枠の代わりに見出しを確認する場合true。 */
    bool checkHeader;

    /** 次回照合する時間足行。 */
    int auditRow;

    /** 前回照合した時間足の並び。 */
    string auditRows;

    /** 背景と見出しの最終確認時刻。 */
    ulong fixedTick;

    /** 行の最終確認時刻。 */
    ulong rowTick;

    /** 統計表の最終確認時刻。 */
    ulong statisticsTick;

    /**
     * 描画が集中する間だけ照合を抑え、時刻が戻ったら直ちに確認する。
     */
    bool due(const ulong fromNow, const ulong fromLast, const ulong fromInterval, const ulong fromQuietInterval) {
        if (fromNow < fromLast) {
            return true;
        }

        if (this.quiet) {
            return fromNow - fromLast >= fromQuietInterval;
        }

        return fromNow - fromLast >= fromInterval;
    }
};

#endif // MSTNG_ELLIOT_PANEL_CHECK_SCHEDULE_MQH
