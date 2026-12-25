//+------------------------------------------------------------------+
//|                                     M5ObservationReusePolicy.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_M5_OBSERVATION_REUSE_POLICY_MQH
#define MSTNG_M5_OBSERVATION_REUSE_POLICY_MQH

#include <Mstng\Indicator\ZigZagElliot\Observation\M5BarTime.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\Update\M5ObservationRefreshInterval.mqh>

/**
 * 保存観測の再利用に必要な読込状態と判定をまとめる。
 * 状態の変更は所有元のM5ObservationReadStateに限定し、判定は状態を変更しない。
 */
struct M5ObservationReusePolicy {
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

    /**
     * 操作時に再利用できる過去区間の終端を返す。通常の末尾差分後は過去の修正を見落とさないよう全件読む。
     */
    datetime getReusableEnd(const ulong fromNowTick, const bool fromH1 = false) const {
        if (!this.rangeReusable || this.observationDataVersion <= 0 || !this.canReuseSnapshot(fromNowTick, fromH1)) {
            return 0;
        }

        // 直前と形成中のM5は保存時刻の進行に備えて再取得する。
        return this.getPastEnd();
    }

    /**
     * 未変更の全件キャッシュでM5が進んだときだけ、直前・形成中の足を除く再照合候補を返す。
     * 読込前とDB内で更新番号が一致し、Run・最大ID・署名・表示足の連続性も一致した場合だけ採用する。
     */
    datetime getStablePrefixEnd(const ulong fromNowTick, const datetime fromKnownTime) const {
        if (!this.rangeReusable || !this.hasSnapshotIds() || this.observationDataVersion <= 0
                || !this.sameSnapshotBar() || M5BarTime::getSlot(fromKnownTime) <= this.fullSnapshotM5
                || !this.isFresh(fromNowTick, M5_OBSERVATION_UNCHANGED_REFRESH_MS)
                || this.isFresh(fromNowTick, M5_OBSERVATION_FULL_REFRESH_MS)) {
            return 0;
        }

        return this.getPastEnd();
    }

    /**
     * 同じ範囲または重なる前進範囲で、末尾M5と直前M5を再取得する。
     * 無効化・未接続・範囲後退・60秒経過・テスターでは全体取得を示す0を返す。
     */
    datetime getIncrementalStart(const ulong fromNowTick, const datetime fromStart,
            const datetime fromEnd, const bool fromInvalidated, const bool fromTester, const int fromRecordCount) const {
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
            const bool fromInvalidated, const bool fromTester, const bool fromH1 = false) const {
        return !fromTester && !fromInvalidated && this.connected
            && fromDataVersion > 0 && fromDataVersion == this.observationDataVersion
            && this.isFresh(fromNowTick, this.observationInterval(fromH1));
    }

    /**
     * 差分候補があってもRun変更・ID巻戻り・再照合不一致なら全件に戻る。
     */
    string fullReadReason(const long fromVersion, const long fromRunId, const long fromMaxId,
            const bool fromDelta, const bool fromRangeChanged) const {
        if (this.observationDataVersion <= 0 || fromVersion <= 0) {
            return "initial-or-version";
        }

        if (this.resolvedRunId != fromRunId) {
            return "run";
        }

        if (fromMaxId < this.observationMaxId) {
            return "id-rewind";
        }

        if (fromDelta) {
            return "delta-fallback";
        }

        if (fromVersion != this.observationDataVersion) {
            return "version-changed";
        }

        if (fromRangeChanged) {
            return "range";
        }

        return "reconcile";
    }

private:
    /**
     * 同じ接続でRunと観測IDを照合できる場合true。
     */
    bool hasSnapshotIds() const {
        return this.connected && this.resolvedRunId > 0 && this.observationMaxId > 0;
    }

    /**
     * 全範囲取得時のM5と対象のM5が一致する場合true。
     */
    bool sameSnapshotBar() const {
        return this.lastKnownTime > 0 && this.fullSnapshotM5 == M5BarTime::getSlot(this.lastKnownTime);
    }

    /**
     * 未取得・時計巻戻し・期限到達を除外する。再利用時に起点は更新しない。
     */
    bool isFresh(const ulong fromNowTick, const ulong fromInterval) const {
        return this.lastObservationFullRefreshTick > 0 && fromNowTick >= this.lastObservationFullRefreshTick
            && fromNowTick - this.lastObservationFullRefreshTick < fromInterval;
    }

    /**
     * 同一範囲の全体再利用にだけH1の延長を許可する。範囲変更・銘柄照合は対象外。
     */
    ulong observationInterval(const bool fromH1) const {
        if (!this.sameSnapshotBar()) {
            return M5_OBSERVATION_FULL_REFRESH_MS;
        }

        if (fromH1 && this.rangeReusable && this.hasSnapshotIds()) {
            return M5_OBSERVATION_H1_UNCHANGED_REFRESH_MS;
        }

        return M5_OBSERVATION_UNCHANGED_REFRESH_MS;
    }

    /**
     * 直前と形成中のM5を除いた共通範囲の終端を返す。
     */
    datetime getPastEnd() const {
        datetime tail = M5BarTime::getPreviousBarTime(M5BarTime::getBarTime(this.lastKnownTime));

        return (datetime)MathMin(this.loadedEnd, tail);
    }

    /**
     * 範囲再利用と末尾差分に共通する接続・確定Run・観測ID・全範囲照合期限を確認する。
     * H1の重複範囲だけは、読込時に更新番号・Run・最大IDを再確認するため未変更時の期限を使う。
     */
    bool canReuseSnapshot(const ulong fromNowTick, const bool fromH1 = false) const {
        ulong deadline = M5_OBSERVATION_FULL_REFRESH_MS;
        if (fromH1) {
            deadline = M5_OBSERVATION_UNCHANGED_REFRESH_MS;
        }

        return this.hasSnapshotIds() && this.isFresh(fromNowTick, deadline);
    }
};

#endif // MSTNG_M5_OBSERVATION_REUSE_POLICY_MQH
