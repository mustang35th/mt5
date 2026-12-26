//+------------------------------------------------------------------+
//|                                    M5ObservationUpdateTiming.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_M5_OBSERVATION_UPDATE_TIMING_MQH
#define MSTNG_M5_OBSERVATION_UPDATE_TIMING_MQH

#include <Mstng\Draw\Observation\M5ObservationDrawTiming.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\Update\M5ObservationPeakTiming.mqh>

/**
 * 保存観測更新の重ならない計測区間を表す。
 */
enum M5ObservationTimingPhase {
    observationPrepare,
    observationDatabase,
    observationRecords,
    observationStrength,
    observationDraw,
    observationSeries,
    observationChartRange,
    observationMouseSubscription,
    observationDbOpen,
    observationDbCorrection,
    observationSourceCheck,
    observationMarkerCheck,
    observationVisibleBars,
    observationSelection,
    observationPhaseCount
};

/** 保存観測の更新で最後に到達した読込経路。 */
enum ENUM_M5_OBSERVATION_READ_PATH {
    M5_OBSERVATION_PATH_SKIP,
    M5_OBSERVATION_PATH_RANGE,
    M5_OBSERVATION_PATH_CACHE,
    M5_OBSERVATION_PATH_FULL,
    M5_OBSERVATION_PATH_INCREMENTAL,
    M5_OBSERVATION_PATH_RANGE_DELTA,
    M5_OBSERVATION_PATH_READ_FAILED
};

/**
 * 1回のログ出力に使用する計測区間の合計。単位はマイクロ秒。
 */
struct M5ObservationTimingTotals {
    /** 更新全体。 */
    ulong total;

    /** 準備処理全体。 */
    ulong prepare;

    /** 価格系列・表示範囲・マウス購読を除いた準備時間。 */
    ulong prepareOther;

    /** 先頭足と可視本数の取得時間。 */
    ulong chartRange;

    /** 接続と補正照合を含むDB処理全体。 */
    ulong database;

    /** 観測DB読込のうちRun検索・SQL・復元以外の時間。 */
    ulong databaseOther;
};

/**
 * 保存観測更新1回の内訳を保持し、100ms以上の更新のうち最長の1回を60秒ごとに報告する。
 * prepareMsはseriesMs・chartRangeMs・mouseMs・prepareOtherMsの合計。内訳は総時間へ二重加算しない。
 * 参照元と非描画時のマーカー確認はprepareOtherMs、先頭足と可視本数はchartRangeMsの内数。
 * 描画は要求を送るまでの時間。呼出元で後から実行するパネル描画・再描画は含めない。
 */
class M5ObservationUpdateTiming {
public:
    /**
     * 未計測・未出力の状態で初期化する。
     */
    M5ObservationUpdateTiming() {
        this.active = false;
    }

    /**
     * 新しい更新の計測を開始し、前回の内訳を消去する。
     */
    void begin(const ulong fromMicroseconds, const bool fromViewChanged) {
        ArrayInitialize(this.elapsed, 0);
        this.drawTiming.reset();
        this.setQueryTimes(0, 0, 0);
        this.started = fromMicroseconds;
        this.phaseStarted = fromMicroseconds;
        this.phase = observationPrepare;
        this.path = M5_OBSERVATION_PATH_SKIP;
        this.fullReason = "";
        this.viewChanged = fromViewChanged;
        this.active = true;
    }

    /**
     * 更新中だけ直前区間を集計し、次の区間へ切り替える。
     */
    void enter(const M5ObservationTimingPhase fromPhase, const ulong fromMicroseconds) {
        if (!this.active) {
            return;
        }

        if (fromMicroseconds >= this.phaseStarted) {
            this.elapsed[this.phase] += fromMicroseconds - this.phaseStarted;
        }

        this.phase = fromPhase;
        this.phaseStarted = fromMicroseconds;
    }

    /**
     * 観測DBの読込区間に含まれるRun選択・観測SQL・保存値復元の内訳を保持する。
     */
    void setQueryTimes(const ulong fromRun, const ulong fromSql, const ulong fromRestore) {
        this.runMicroseconds = fromRun;
        this.sqlMicroseconds = fromSql;
        this.restoreMicroseconds = fromRestore;
    }

    /**
     * 再利用・全体読込・差分読込・失敗の経路を記録する。
     */
    void setPath(const ENUM_M5_OBSERVATION_READ_PATH fromPath) { this.path = fromPath; }

    /**
     * 全件読込時の優先理由を遅延ログに残す。
     */
    void setFullReason(const string fromReason) {
        this.fullReason = fromReason;
    }

    /**
     * 更新計測中だけ描画の集計先を渡す。単独のクリック再描画は混入させない。
     */
    M5ObservationDrawTiming *getDrawTiming() {
        if (!this.active) {
            return NULL;
        }

        return GetPointer(this.drawTiming);
    }

    /**
     * クリックの成否と内訳をその場で返す。タイマーの最長更新・集計期間には含めない。
     * selectMsは選択位置の検索・詳細の照合・パネルデータ組立を含む。
     */
    string finishClick(const ulong fromMicroseconds, const int fromRecordCount, const string fromBar, const int fromSelected) {
        if (!this.active) {
            return "";
        }

        this.enter(this.phase, fromMicroseconds);
        this.active = false;
        M5ObservationTimingTotals totals;
        this.calculateTotals(fromMicroseconds, totals);

        return StringFormat("M5_OBS_CLICK bar=%s selected=%d path=%s records=%d totalMs=%.1f prepareMs=%.1f dbMs=%.1f recordsMs=%.1f strengthMs=%.1f selectMs=%.1f drawMs=%.1f",
            fromBar, fromSelected, this.formatPath(), fromRecordCount, (double)totals.total / 1000.0,
            (double)totals.prepare / 1000.0, (double)totals.database / 1000.0,
            (double)this.elapsed[observationRecords] / 1000.0, (double)this.elapsed[observationStrength] / 1000.0,
            (double)this.elapsed[observationSelection] / 1000.0, (double)this.elapsed[observationDraw] / 1000.0)
            + this.formatDatabase(totals);
    }

    /**
     * 早期終了も含めて更新を閉じる。60秒経過後の最初の更新までを対象とし、
     * 最長回の内訳とその終了からの経過時間を返す。該当なしなら出力しない。
     */
    string finish(const ulong fromMicroseconds, const ulong fromTick, const int fromRecordCount) {
        if (!this.active) {
            return "";
        }

        this.enter(this.phase, fromMicroseconds);
        this.active = false;

        ulong duration = 0;
        if (fromMicroseconds >= this.started) {
            duration = fromMicroseconds - this.started;
        }

        if (this.peak.shouldReplace(fromTick, duration)) {
            string detail = this.formatUpdate(fromMicroseconds, fromRecordCount);
            if (this.path == M5_OBSERVATION_PATH_FULL && this.fullReason != "") {
                detail += " fullReason=" + this.fullReason;
            }

            this.peak.replacePeak(duration, detail);
        }

        return this.peak.takeLog(fromTick);
    }

private:
    /** 遅延した全件読込の理由。 */
    string fullReason;

    /** 更新1回の描画内訳。drawMsの内数として報告する。 */
    M5ObservationDrawTiming drawTiming;

    /** 更新の計測中の場合true。 */
    bool active;

    /** 最長更新とログの集計期間。 */
    M5ObservationPeakTiming peak;

    /** 更新開始の単調増加マイクロ秒。 */
    ulong started;

    /** 現区間開始の単調増加マイクロ秒。 */
    ulong phaseStarted;

    /** 現在の計測区間。 */
    M5ObservationTimingPhase phase;

    /** 各区間の合計マイクロ秒。 */
    ulong elapsed[observationPhaseCount];

    /** 観測DB区間のうちRun選択に要したマイクロ秒。 */
    ulong runMicroseconds;

    /** 観測DB区間のうち観測SQLに要したマイクロ秒。 */
    ulong sqlMicroseconds;

    /** 観測DB区間のうち保存値の復元に要したマイクロ秒。 */
    ulong restoreMicroseconds;

    /** 更新経路。 */
    ENUM_M5_OBSERVATION_READ_PATH path;

    /** 画面変更による更新の場合true。 */
    bool viewChanged;

    /**
     * 最長時間が更新されたときだけ、次の計測で上書きされる前に内訳をまとめる。
     */
    string formatUpdate(const ulong fromMicroseconds, const int fromRecordCount) {
        M5ObservationTimingTotals totals;
        this.calculateTotals(fromMicroseconds, totals);

        return this.formatSummary(totals, fromRecordCount)
            + this.formatPreparation()
            + this.formatDatabase(totals)
            + this.drawTiming.format(this.elapsed[observationDraw]);
    }

    /**
     * 出力対象になった更新だけを集計する。DB内訳が区間を超えても残り時間は負にしない。
     */
    void calculateTotals(const ulong fromMicroseconds, M5ObservationTimingTotals &fromTotals) {
        fromTotals.total = fromMicroseconds - this.started;
        fromTotals.prepareOther = this.elapsed[observationPrepare] + this.elapsed[observationSourceCheck]
            + this.elapsed[observationMarkerCheck];
        fromTotals.chartRange = this.elapsed[observationChartRange] + this.elapsed[observationVisibleBars];
        fromTotals.prepare = fromTotals.prepareOther + this.elapsed[observationSeries]
            + fromTotals.chartRange + this.elapsed[observationMouseSubscription];

        fromTotals.database = this.elapsed[observationDatabase] + this.elapsed[observationDbOpen]
            + this.elapsed[observationDbCorrection];
        ulong query = this.runMicroseconds + this.sqlMicroseconds + this.restoreMicroseconds;
        fromTotals.databaseOther = 0;
        if (this.elapsed[observationDatabase] >= query) {
            fromTotals.databaseOther = this.elapsed[observationDatabase] - query;
        }
    }

    /**
     * 更新全体と主要区間を従来の項目順で出力する。
     */
    string formatSummary(const M5ObservationTimingTotals &fromTotals, const int fromRecordCount) {
        return StringFormat("M5_OBS_TIMING totalMs=%.1f prepareMs=%.1f dbMs=%.1f recordsMs=%.1f strengthMs=%.1f drawMs=%.1f path=%s viewChanged=%d records=%d seriesMs=%.1f chartRangeMs=%.1f mouseMs=%.1f prepareOtherMs=%.1f",
            (double)fromTotals.total / 1000.0,
            (double)fromTotals.prepare / 1000.0,
            (double)fromTotals.database / 1000.0,
            (double)this.elapsed[observationRecords] / 1000.0,
            (double)this.elapsed[observationStrength] / 1000.0,
            (double)this.elapsed[observationDraw] / 1000.0,
            this.formatPath(), (int)this.viewChanged, fromRecordCount,
            (double)this.elapsed[observationSeries] / 1000.0,
            (double)fromTotals.chartRange / 1000.0,
            (double)this.elapsed[observationMouseSubscription] / 1000.0,
            (double)fromTotals.prepareOther / 1000.0);
    }

    /**
     * 準備区間の内訳をミリ秒で出力する。
     */
    string formatPreparation() {
        return StringFormat(" sourceCheckMs=%.1f markerCheckMs=%.1f firstBarMs=%.1f visibleBarsMs=%.1f",
            (double)this.elapsed[observationSourceCheck] / 1000.0,
            (double)this.elapsed[observationMarkerCheck] / 1000.0,
            (double)this.elapsed[observationChartRange] / 1000.0,
            (double)this.elapsed[observationVisibleBars] / 1000.0);
    }

    /**
     * DB区間の内訳をミリ秒で出力する。
     */
    string formatDatabase(const M5ObservationTimingTotals &fromTotals) {
        return StringFormat(" dbOpenMs=%.1f dbRunMs=%.1f dbSqlMs=%.1f dbRestoreMs=%.1f dbCorrectionMs=%.1f dbOtherMs=%.1f",
            (double)this.elapsed[observationDbOpen] / 1000.0, (double)this.runMicroseconds / 1000.0,
            (double)this.sqlMicroseconds / 1000.0, (double)this.restoreMicroseconds / 1000.0,
            (double)this.elapsed[observationDbCorrection] / 1000.0, (double)fromTotals.databaseOther / 1000.0);
    }

    /**
     * 遅延ログの出力時だけ、従来の解析用文字列へ変換する。
     */
    string formatPath() {
        switch (this.path) {
            case M5_OBSERVATION_PATH_RANGE:
                return "range";
            case M5_OBSERVATION_PATH_CACHE:
                return "cache";
            case M5_OBSERVATION_PATH_FULL:
                return "full";
            case M5_OBSERVATION_PATH_INCREMENTAL:
                return "incremental";
            case M5_OBSERVATION_PATH_RANGE_DELTA:
                return "range-delta";
            case M5_OBSERVATION_PATH_READ_FAILED:
                return "read-failed";
            case M5_OBSERVATION_PATH_SKIP:
            default:
                return "skip";
        }
    }
};

#endif
