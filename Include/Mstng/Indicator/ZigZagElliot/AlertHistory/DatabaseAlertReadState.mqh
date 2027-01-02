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
        this.displaySlot = 9;
        this.pendingBar = 0;
        this.pendingTick = 0;
        this.fullReadInterval = 600000;
        this.lastUnavailableCount = -1;
    }

    /**
     * 通貨ペアと時間足から保存表示の担当位置を決定する。全体照合とタイマー更新で使う。
     */
    void configureSlot(const string fromSymbol, const int fromTimeFrame) {
        int mixed = fromTimeFrame;
        int length = StringLen(fromSymbol);
        for (int i = 0; i < length; i++) {
            mixed = (mixed * 131 + StringGetCharacter(fromSymbol, i)) % 1000003;
        }

        this.displaySlot = mixed % 30;
    }

    /**
     * 通常チャートで読込が必要な足だけ予約する。同一足の重複除去や接続待ちは即時に処理する。
     * 予約を最新の足にまとめても、最初の待機開始時刻は延長しない。
     */
    bool requestUpdate(const datetime fromBarTime, const datetime fromKnownTime, const string fromSourceServer,
            const ulong fromNow) {
        ENUM_DATABASE_ALERT_READ_ACTION action = this.resolveAction(fromBarTime, fromKnownTime, fromSourceServer);
        if (action == DATABASE_ALERT_READ_WAIT || action == DATABASE_ALERT_READ_SKIP) {
            this.pendingBar = 0;

            return false;
        }

        if (this.pendingBar == 0 || fromNow < this.pendingTick) {
            this.pendingTick = fromNow;
        }

        this.pendingBar = fromBarTime;

        return true;
    }

    /**
     * 1秒周期の通常更新を3回に分散する。混雑中も5秒経過後の分析がない回には実行する。
     * @return 今回処理する足。未予約・待機中は0。
     */
    datetime takePendingBar(const ulong fromNow, const bool fromBusy) {
        if (this.pendingBar == 0) {
            return 0;
        }

        if (fromNow >= this.pendingTick) {
            ulong elapsed = fromNow - this.pendingTick;
            ulong delay = (ulong)(100 + this.displaySlot % 3 * 1000);
            if (elapsed < delay || (fromBusy && elapsed < 5000)) {
                return 0;
            }
        }

        datetime bar = this.pendingBar;
        this.pendingBar = 0;

        return bar;
    }

    /**
     * 参照元の変化を同一足判定より優先し、必要なら自動選択Runを解除する。
     */
    ENUM_DATABASE_ALERT_READ_ACTION prepare(const datetime fromBarTime, const datetime fromKnownTime,
            const string fromSourceServer) {
        ENUM_DATABASE_ALERT_READ_ACTION action = this.resolveAction(fromBarTime, fromKnownTime, fromSourceServer);
        if (action == DATABASE_ALERT_READ_WAIT) {
            this.resolvedRunId = 0;
            this.lastBarTime = 0;
            this.sourceServer = "";
            this.invalidate();
        } else if (action == DATABASE_ALERT_READ_RESET) {
            this.resolvedRunId = 0;
            this.lastUnavailableCount = -1;
            this.invalidate();
        }

        return action;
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
     * フィルター変更時は選択Runを維持し、同じ表示足でも予約を破棄して全期間を再取得する。
     */
    void restartFilteredRead() {
        this.pendingBar = 0;
        this.lastBarTime = 0;
        this.invalidate();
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
     * 保存配列を更新しなかった場合に前回の表示値不足件数を再利用する。
     */
    int getLastUnavailableCount() {
        return this.lastUnavailableCount;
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
            // 初回・再接続後だけ次の照合を1～10分に分散し、以後は10分間隔に戻す。
            this.fullReadInterval = 600000;
            if (!this.cacheValid) {
                this.fullReadInterval = (ulong)(1 + this.displaySlot % 10) * 60000;
            }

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
     * 通常は前回表示足から一つ前の足まで読み直し、初回は1～10分、以降は10分経過後に全体照合する。
     * 初回・失敗後・時計巻戻し・テスター・Run未確定では0を返して全体読込にする。
     */
    datetime getRefreshTime(const ulong fromNowTick, const string fromSourceMode,
            const bool fromAllRuns, const ENUM_TIMEFRAMES fromTimeFrame) {
        if (!this.cacheValid || fromSourceMode == "TESTER" || this.lastBarTime <= 0
                || (!fromAllRuns && this.resolvedRunId <= 0)
                || fromNowTick < this.fullReadTick
                || fromNowTick - this.fullReadTick >= this.fullReadInterval) {
            return 0;
        }

        int seconds = PeriodSeconds(fromTimeFrame);
        if (seconds <= 0 || this.lastBarTime <= seconds) {
            return 0;
        }

        return this.lastBarTime - seconds;
    }

    /**
     * 次の通常更新にまとめられる保存アラートの読込予約がある場合true。
     */
    bool hasPendingUpdate() {
        return this.pendingBar > 0;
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

    /** 通貨ペア・時間足ごとの担当位置。 */
    int displaySlot;

    /** 分析後に読込を予約した最新の足。未予約は0。 */
    datetime pendingBar;

    /** 最初の予約時刻（ミリ秒）。 */
    ulong pendingTick;

    /** 直前の全体読込から次の全体照合までのミリ秒。 */
    ulong fullReadInterval;

    /** 直前の表示値不足件数。 */
    int lastUnavailableCount;

    /**
     * 予約と実行で同じ読込条件を使い、予約時には現在の表示やRunを変更しない。
     */
    ENUM_DATABASE_ALERT_READ_ACTION resolveAction(const datetime fromBarTime, const datetime fromKnownTime,
            const string fromSourceServer) {
        if (fromBarTime <= 0 || fromKnownTime <= 0 || fromSourceServer == "") {
            return DATABASE_ALERT_READ_WAIT;
        }

        if (this.sourceServer != fromSourceServer || fromKnownTime < this.lastKnownTime
                || fromBarTime < this.lastBarTime) {
            return DATABASE_ALERT_READ_RESET;
        }

        if (this.lastBarTime == fromBarTime) {
            return DATABASE_ALERT_READ_SKIP;
        }

        return DATABASE_ALERT_READ_UPDATE;
    }
};

#endif // MSTNG_DATABASE_ALERT_READ_STATE_MQH
