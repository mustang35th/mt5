//+------------------------------------------------------------------+
//|                                       M5ObservationReadState.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_M5_OBSERVATION_READ_STATE_MQH
#define MSTNG_M5_OBSERVATION_READ_STATE_MQH

#include <Mstng\Indicator\ZigZagElliot\Observation\M5BarTime.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\Update\M5ObservationRefreshInterval.mqh>

/**
 * 保存M5観測の読込対象・試行時刻・正常反映済みDB情報を保持する。
 * DB接続や表示配列は所有せず、差分読込と再利用の条件を管理する。
 */
class M5ObservationReadState {
public:
    /**
     * 未接続・未取得の状態で初期化する。
     */
    M5ObservationReadState() {
        this.connected = false;
        this.resolvedRunId = 0;
        this.loadedStart = 0;
        this.loadedEnd = 0;
        this.lastKnownTime = 0;
        this.lastChartBarTime = 0;
        this.lastAttemptTick = 0;
        this.lastCheckTick = 0;
        this.observationDataVersion = 0;
        this.observationMaxId = 0;
        this.lastObservationFullRefreshTick = 0;
        this.rangeReusable = false;
        this.fullSnapshotM5 = -1;
        this.lastCorrectionCheckTick = 0;
    }

    /**
     * DB接続の結果を記録する。接続の開閉は呼出側が行う。
     */
    void setConnected(const bool fromConnected) { this.connected = fromConnected; }

    /**
     * 指定Runへの初期化、または読込で解決したRunを記録する。
     */
    void setRunId(const long fromRunId) { this.resolvedRunId = fromRunId; }

    /**
     * 可視範囲の確認時刻を記録する。
     */
    void markChecked(const ulong fromNowTick) { this.lastCheckTick = fromNowTick; }

    /**
     * 履歴準備待ちの範囲を解除し、次のイベントで範囲変更を検出できるようにする。
     */
    void resetRange() {
        this.loadedStart = 0;
        this.loadedEnd = 0;
    }

    /**
     * 読込前に試行時刻・既知時刻・対象範囲を一緒に記録する。
     */
    void beginAttempt(const ulong fromNowTick, const datetime fromChartBarTime,
            const datetime fromKnownTime, const datetime fromStart, const datetime fromEnd) {
        this.lastAttemptTick = fromNowTick;
        this.lastChartBarTime = fromChartBarTime;
        this.lastKnownTime = fromKnownTime;
        this.loadedStart = fromStart;
        this.loadedEnd = fromEnd;
    }

    /**
     * 接続変更・読込失敗時に差分再利用を解除する。試行時刻と全範囲照合時刻は保持する。
     */
    void invalidate() {
        this.rangeReusable = false;
        this.observationDataVersion = 0;
        this.observationMaxId = 0;
    }

    /**
     * 表示配列への反映が完了したRunと差分取得位置を同時に確定する。
     * 表示足取得や配列確保が失敗したときは呼び出さず、前回の確定Runを維持する。
     */
    void acceptSnapshot(const long fromRunId, const long fromDataVersion, const long fromMaxId,
            const datetime fromReadStart, const datetime fromStart, const ulong fromNowTick,
            const bool fromReusedRange) {
        this.resolvedRunId = fromRunId;
        this.accept(fromDataVersion, fromMaxId, fromReadStart, fromStart, fromNowTick, fromReusedRange);
    }

    /**
     * 表示配列への正常反映後に、読込前の更新番号とSnapshotのID上限を確定する。
     * 全範囲照合時刻は全体読込の場合だけ更新する。
     */
    void accept(const long fromDataVersion, const long fromMaxId, const datetime fromReadStart,
            const datetime fromStart, const ulong fromNowTick, const bool fromReusedRange = false) {
        this.observationDataVersion = fromDataVersion;
        this.observationMaxId = fromMaxId;
        if (fromReusedRange) {
            // スクロールの再照合は60秒。更新番号を再確認した定期読込は元の照合期限を維持する。
            if (fromNowTick >= this.lastObservationFullRefreshTick
                    && fromNowTick - this.lastObservationFullRefreshTick >= M5_OBSERVATION_FULL_REFRESH_MS) {
                this.fullSnapshotM5 = M5BarTime::getSlot(this.lastKnownTime);
            } else {
                this.fullSnapshotM5 = -1;
            }
            this.lastCorrectionCheckTick = fromNowTick;

            return;
        }

        this.rangeReusable = fromReadStart == fromStart;
        if (this.rangeReusable) {
            this.lastObservationFullRefreshTick = fromNowTick;
            this.fullSnapshotM5 = M5BarTime::getSlot(this.lastKnownTime);
            this.lastCorrectionCheckTick = fromNowTick;
        } else {
            // 差分対象より前の修正・削除を拾うため、次の全範囲照合を延長しない。
            this.fullSnapshotM5 = -1;
        }
    }

    /**
     * 操作時に再利用できる過去区間の終端を返す。通常の末尾差分後は過去の修正を見落とさないよう全件読む。
     */
    datetime getReusableEnd(const ulong fromNowTick) {
        if (!this.rangeReusable || this.observationDataVersion <= 0 || !this.canReuseSnapshot(fromNowTick)) {
            return 0;
        }

        // 直前と形成中のM5は保存時刻の進行に備えて再取得する。
        datetime tailStart = M5BarTime::getPreviousBarTime(M5BarTime::getBarTime(this.lastKnownTime));

        return (datetime)MathMin(this.loadedEnd, tailStart);
    }

    /**
     * 未変更の全件キャッシュでM5が進んだときだけ、直前・形成中の足を除く再照合候補を返す。
     * 読込前とDB内で更新番号が一致し、Run・最大ID・署名・表示足の連続性も一致した場合だけ採用する。
     */
    datetime getStablePrefixEnd(const ulong fromNowTick, const datetime fromKnownTime) {
        if (!this.rangeReusable || !this.connected || this.resolvedRunId <= 0 || this.observationMaxId <= 0
                || this.observationDataVersion <= 0 || this.lastObservationFullRefreshTick == 0
                || fromNowTick < this.lastObservationFullRefreshTick || this.lastKnownTime <= 0
                || this.fullSnapshotM5 != M5BarTime::getSlot(this.lastKnownTime)
                || M5BarTime::getSlot(fromKnownTime) <= this.fullSnapshotM5) {
            return 0;
        }

        ulong age = fromNowTick - this.lastObservationFullRefreshTick;
        if (age < M5_OBSERVATION_FULL_REFRESH_MS || age >= M5_OBSERVATION_UNCHANGED_REFRESH_MS) {
            return 0;
        }

        datetime tail = M5BarTime::getPreviousBarTime(M5BarTime::getBarTime(this.lastKnownTime));

        return (datetime)MathMin(this.loadedEnd, tail);
    }

    /**
     * 同じ範囲または重なる前進範囲で、末尾M5と直前M5を再取得する。
     * 無効化・未接続・範囲後退・60秒経過・テスターでは全体取得を示す0を返す。
     */
    datetime getIncrementalStart(const ulong fromNowTick, const datetime fromStart,
            const datetime fromEnd, const bool fromInvalidated, const bool fromTester, const int fromRecordCount) {
        if (fromTester || fromInvalidated || fromRecordCount == 0 || !this.canReuseSnapshot(fromNowTick)
                || fromStart < this.loadedStart || fromStart >= this.loadedEnd || fromEnd < this.loadedEnd) {
            return 0;
        }

        datetime tailStart = M5BarTime::getPreviousBarTime(M5BarTime::getBarTime(this.lastKnownTime));
        tailStart = (datetime)MathMin(tailStart, M5BarTime::getPreviousBarTime(this.loadedEnd));
        if (tailStart <= fromStart || tailStart >= fromEnd) {
            return 0;
        }

        return tailStart;
    }

    /**
     * 同じ表示範囲・接続・更新番号の観測だけを、全範囲再照合まで再利用する。
     */
    bool canReuseObservations(const ulong fromNowTick, const long fromDataVersion,
            const bool fromInvalidated, const bool fromTester) {
        ulong interval = M5_OBSERVATION_FULL_REFRESH_MS;
        if (this.lastKnownTime > 0 && this.fullSnapshotM5 == M5BarTime::getSlot(this.lastKnownTime)) {
            interval = M5_OBSERVATION_UNCHANGED_REFRESH_MS;
        }

        return !fromTester && !fromInvalidated && this.connected
            && fromDataVersion > 0 && fromDataVersion == this.observationDataVersion
            && this.lastObservationFullRefreshTick > 0
            && fromNowTick >= this.lastObservationFullRefreshTick
            && fromNowTick - this.lastObservationFullRefreshTick < interval;
    }

    /**
     * 通常観測を再利用する場合も、補正DBだけの追加・修正・削除を独立して確認する。
     */
    bool beginCorrectionCheck(const ulong fromNowTick) {
        if (fromNowTick >= this.lastCorrectionCheckTick
                && fromNowTick - this.lastCorrectionCheckTick < M5_OBSERVATION_CORRECTION_CHECK_MS) {
            return false;
        }

        this.lastCorrectionCheckTick = fromNowTick;

        return true;
    }

    /**
     * DB接続が有効な場合true。
     */
    bool getConnected() { return this.connected; }

    /**
     * 最後の読込で解決した一つのRun ID。
     */
    long getResolvedRunId() { return this.resolvedRunId; }

    /**
     * 最後の読込開始時刻。
     */
    datetime getLoadedStart() { return this.loadedStart; }

    /**
     * 最後の読込終了時刻。含まない。
     */
    datetime getLoadedEnd() { return this.loadedEnd; }

    /**
     * 最後の取得時点で知り得た市場時刻。
     */
    datetime getLastKnownTime() { return this.lastKnownTime; }

    /**
     * 最後に確認した表示時間足の現在バー。
     */
    datetime getLastChartBarTime() { return this.lastChartBarTime; }

    /**
     * DB読込を最後に試みた単調時計。
     */
    ulong getLastAttemptTick() { return this.lastAttemptTick; }

    /**
     * 可視範囲を最後に確認した単調時計。
     */
    ulong getLastCheckTick() { return this.lastCheckTick; }

    /**
     * 同じ読取接続で正常取得した保存観測の更新番号。0は再利用不可。
     */
    long getObservationDataVersion() { return this.observationDataVersion; }

    /**
     * 正常読込Snapshotの観測ID上限。接続変更・失敗時は0へ戻す。
     */
    long getObservationMaxId() { return this.observationMaxId; }

    /**
     * 保存観測を全範囲取得した単調時計。
     */
    ulong getLastObservationFullRefreshTick() { return this.lastObservationFullRefreshTick; }

private:
    /** DB接続が有効な場合true。 */
    bool connected;

    /** 最後の読込で解決した一つのRun ID。 */
    long resolvedRunId;

    /** 最後の読込開始時刻。 */
    datetime loadedStart;

    /** 最後の読込終了時刻。含まない。 */
    datetime loadedEnd;

    /** 最後の取得時点で知り得た市場時刻。 */
    datetime lastKnownTime;

    /** 最後に確認した表示時間足の現在バー。 */
    datetime lastChartBarTime;

    /** DB読込を最後に試みた単調時計。 */
    ulong lastAttemptTick;

    /** 可視範囲を最後に確認した単調時計。 */
    ulong lastCheckTick;

    /** 同じ読取接続で正常取得した保存観測の更新番号。0は再利用不可。 */
    long observationDataVersion;

    /** 正常読込Snapshotの観測ID上限。接続変更・失敗時は0へ戻す。 */
    long observationMaxId;

    /** 保存観測を全範囲取得した単調時計。 */
    ulong lastObservationFullRefreshTick;

    /** 全範囲取得後に通常の末尾差分を挟んでいない場合true。 */
    bool rangeReusable;

    /** 全範囲照合または更新番号の再確認で内容を確認したM5枠。通常の末尾差分後は無効。 */
    long fullSnapshotM5;

    /** 補正マーカーを全範囲で確認した単調時計。 */
    ulong lastCorrectionCheckTick;

    /**
     * 範囲再利用と末尾差分に共通する接続・確定Run・観測ID・全範囲照合期限を確認する。
     * 同一範囲で更新番号に変化がない場合の延長判定は含めない。
     */
    bool canReuseSnapshot(const ulong fromNowTick) {
        return this.connected && this.resolvedRunId > 0 && this.observationMaxId > 0
            && this.lastObservationFullRefreshTick > 0 && fromNowTick >= this.lastObservationFullRefreshTick
            && fromNowTick - this.lastObservationFullRefreshTick < M5_OBSERVATION_FULL_REFRESH_MS;
    }
};

#endif // MSTNG_M5_OBSERVATION_READ_STATE_MQH
