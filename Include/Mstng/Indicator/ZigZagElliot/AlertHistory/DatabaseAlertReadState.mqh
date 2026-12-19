//+------------------------------------------------------------------+
//|                                       DatabaseAlertReadState.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DATABASE_ALERT_READ_STATE_MQH
#define MSTNG_DATABASE_ALERT_READ_STATE_MQH

/**
 * 保存アラートの読込前に必要な処理。
 */
enum ENUM_DATABASE_ALERT_READ_ACTION {
    DATABASE_ALERT_READ_WAIT,
    DATABASE_ALERT_READ_SKIP,
    DATABASE_ALERT_READ_RESET,
    DATABASE_ALERT_READ_UPDATE
};

/**
 * 保存アラートの読込条件と、正常反映済みのSnapshot情報を保持する。
 * 同一足の再試行を防ぐため、読込を試みた時刻は成功時の情報と区別する。
 */
class DatabaseAlertReadState {
public:
    /**
     * 一覧を未取得の状態にする。
     */
    DatabaseAlertReadState() {
        this.lastBarTime = 0;
        this.lastKnownTime = 0;
        this.resolvedRunId = 0;
        this.sourceServer = "";
        this.cacheValid = false;
        this.maxId = 0;
        this.schemaVersion = -1;
        this.fullReadTick = 0;
        this.lastUnavailableCount = -1;
    }

    /**
     * 参照元の変化を同一足判定より優先し、必要なら自動選択Runを解除する。
     */
    ENUM_DATABASE_ALERT_READ_ACTION prepare(const datetime fromBarTime, const datetime fromKnownTime,
            const string fromSourceServer) {
        if (fromBarTime <= 0 || fromKnownTime <= 0 || fromSourceServer == "") {
            this.resolvedRunId = 0;
            this.lastBarTime = 0;
            this.sourceServer = "";
            this.invalidate();

            return DATABASE_ALERT_READ_WAIT;
        }

        if (this.sourceServer != fromSourceServer || fromKnownTime < this.lastKnownTime
                || fromBarTime < this.lastBarTime) {
            this.resolvedRunId = 0;
            this.lastUnavailableCount = -1;
            this.invalidate();

            return DATABASE_ALERT_READ_RESET;
        }

        if (this.lastBarTime == fromBarTime) {
            return DATABASE_ALERT_READ_SKIP;
        }

        return DATABASE_ALERT_READ_UPDATE;
    }

    /**
     * 読込範囲の決定後に今回の試行を記録し、差分検索用の前回既知時刻を返す。
     */
    datetime beginRead(const datetime fromBarTime, const datetime fromKnownTime, const string fromSourceServer) {
        datetime previousKnownTime = this.lastKnownTime;
        this.sourceServer = fromSourceServer;
        this.lastBarTime = fromBarTime;
        this.lastKnownTime = fromKnownTime;

        return previousKnownTime;
    }

    /**
     * 全Run・指定Runの設定を優先し、自動選択時だけ前回のRunを引き継ぐ。
     */
    long getReadRunId(const bool fromAllRuns, const long fromConfiguredRunId) {
        if (!fromAllRuns && fromConfiguredRunId == 0 && this.resolvedRunId > 0) {
            return this.resolvedRunId;
        }

        return fromConfiguredRunId;
    }

    /**
     * 検索対象のサーバーを返す。
     */
    string getSourceServer() {
        return this.sourceServer;
    }

    /**
     * 今回の検索に使う既知時刻を返す。
     */
    datetime getKnownTime() {
        return this.lastKnownTime;
    }

    /**
     * 前回反映したRunを返す。
     */
    long getResolvedRunId() {
        return this.resolvedRunId;
    }

    /**
     * 読込結果を反映したRunを次回の検索用に記録する。
     */
    void setResolvedRunId(const long fromRunId) {
        this.resolvedRunId = fromRunId;
    }

    /**
     * 失敗・参照条件変更時に差分再利用を無効にし、次回を全体読込にする。
     * 最後に正常反映したSnapshot情報と、全体照合時刻は維持する。
     */
    void invalidate() {
        this.cacheValid = false;
    }

    /**
     * 読込結果の確定前に、エラー復帰・Run変更・表示値不足件数の変化を判定する。
     */
    bool shouldLogRead(const long fromResolvedRunId, const int fromUnavailableCount, const bool fromHadError) {
        return fromHadError || this.resolvedRunId != fromResolvedRunId
            || this.lastUnavailableCount != fromUnavailableCount;
    }

    /**
     * DB読込とマーカー反映の両方が成功した後に、選択Runと差分読込位置をまとめて確定する。
     * 全体照合時刻は全体読込（開始時刻0）の場合だけ更新する。
     */
    void accept(const long fromResolvedRunId, const long fromMaxId, const long fromSchemaVersion,
            const datetime fromReadStart, const ulong fromNowTick, const int fromUnavailableCount = -1) {
        this.setResolvedRunId(fromResolvedRunId);
        this.maxId = fromMaxId;
        this.schemaVersion = fromSchemaVersion;
        if (fromReadStart == 0) {
            this.fullReadTick = fromNowTick;
        }

        this.lastUnavailableCount = fromUnavailableCount;
        this.cacheValid = true;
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
    datetime getRefreshTime(const ulong fromNowTick, const string fromSourceMode,
            const bool fromAllRuns, const ENUM_TIMEFRAMES fromTimeFrame) {
        if (!this.cacheValid || fromSourceMode == "TESTER" || this.lastBarTime <= 0
                || (!fromAllRuns && this.resolvedRunId <= 0)
                || fromNowTick < this.fullReadTick
                || fromNowTick - this.fullReadTick >= 600000) {
            return 0;
        }

        int seconds = PeriodSeconds(fromTimeFrame);
        if (seconds <= 0 || this.lastBarTime <= seconds) {
            return 0;
        }

        return this.lastBarTime - seconds;
    }

private:
    /** 最後にDB読込を試みた表示足バー。 */
    datetime lastBarTime;

    /** 最後にDB検索へ渡した既知時刻。 */
    datetime lastKnownTime;

    /** 自動選択後に保持するRun。 */
    long resolvedRunId;

    /** 検索対象サーバー。 */
    string sourceServer;

    /** 前回の一覧取得とキャッシュ反映が成功した場合true。 */
    bool cacheValid;

    /** 前回の読取Snapshotで確認した全アラートの最大ID。 */
    long maxId;

    /** 前回の読取Snapshotのスキーマ番号。 */
    long schemaVersion;

    /** 一覧全体を最後に照合した単調増加ミリ秒。差分読込では延長しない。 */
    ulong fullReadTick;

    /** 直前の表示値不足件数。 */
    int lastUnavailableCount;
};

#endif // MSTNG_DATABASE_ALERT_READ_STATE_MQH
