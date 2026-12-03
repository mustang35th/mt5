//+------------------------------------------------------------------+
//|                                       DatabaseAlertReadState.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DATABASE_ALERT_READ_STATE_MQH
#define MSTNG_DATABASE_ALERT_READ_STATE_MQH

/**
 * 保存アラートの差分読込可否と、正常反映済みSnapshotの情報を保持する。
 * マーカー・DB接続・Run選択は所有せず、読込と反映の結果を呼出側から受け取る。
 */
class DatabaseAlertReadState {
public:
    /**
     * 一覧を未取得の状態にする。
     */
    DatabaseAlertReadState() {
        this.cacheValid = false;
        this.maxId = 0;
        this.schemaVersion = -1;
        this.fullReadTick = 0;
    }

    /**
     * 失敗・参照条件変更時に差分再利用を無効にし、次回を全体読込にする。
     * 最後に正常反映したSnapshot情報と、全体照合時刻は維持する。
     */
    void invalidate() {
        this.cacheValid = false;
    }

    /**
     * DB読込とマーカー反映の両方が成功した後にSnapshot情報を確定する。
     * 全体照合時刻は全体読込（開始時刻0）の場合だけ更新する。
     */
    void accept(const long fromMaxId, const long fromSchemaVersion,
            const datetime fromReadStart, const ulong fromNowTick) {
        this.cacheValid = true;
        this.maxId = fromMaxId;
        this.schemaVersion = fromSchemaVersion;
        if (fromReadStart == 0) {
            this.fullReadTick = fromNowTick;
        }
    }

    /**
     * 前回正常反映したSnapshotの最大アラートIDを返す。
     */
    long getMaxId() {
        return this.maxId;
    }

    /**
     * 前回正常反映したSnapshotのスキーマ番号を返す。
     */
    long getSchemaVersion() {
        return this.schemaVersion;
    }

    /**
     * 通常は前回表示足から一つ前の足まで読み直し、10分経過後は全体照合する。
     * 初回・失敗後・時計巻戻し・テスター・Run未確定では0を返して全体読込にする。
     */
    datetime getRefreshTime(const ulong fromNowTick, const datetime fromLastBarTime,
            const string fromSourceMode, const bool fromAllRuns, const long fromResolvedRunId,
            const ENUM_TIMEFRAMES fromTimeFrame) {
        if (!this.cacheValid || fromSourceMode == "TESTER" || fromLastBarTime <= 0
                || (!fromAllRuns && fromResolvedRunId <= 0)
                || fromNowTick < this.fullReadTick
                || fromNowTick - this.fullReadTick >= 600000) {
            return 0;
        }

        int seconds = PeriodSeconds(fromTimeFrame);
        if (seconds <= 0 || fromLastBarTime <= seconds) {
            return 0;
        }

        return fromLastBarTime - seconds;
    }

private:
    /** 前回の一覧取得とキャッシュ反映が成功した場合true。 */
    bool cacheValid;

    /** 前回の読取Snapshotで確認した全アラートの最大ID。 */
    long maxId;

    /** 前回の読取Snapshotのスキーマ番号。 */
    long schemaVersion;

    /** 一覧全体を最後に照合した単調増加ミリ秒。差分読込では延長しない。 */
    ulong fullReadTick;
};

#endif // MSTNG_DATABASE_ALERT_READ_STATE_MQH
