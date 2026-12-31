//+------------------------------------------------------------------+
//|                                     M5ObservationDisplayRead.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZZE_M5_OBSERVATION_DISPLAY_READ_MQH
#define MSTNG_ZZE_M5_OBSERVATION_DISPLAY_READ_MQH

#include <Mstng\Common\MarketContext.mqh>
#include <Mstng\Database\Query\M5ObservationCorrectionSummaryReader.mqh>
#include <Mstng\Database\Query\ZigZagElliotM5ObservationHistoryData.mqh>
#include <Mstng\Database\Query\ZigZagElliotM5ObservationHistoryReader.mqh>
#include <Mstng\Draw\Cache\DrawChartViewCache.mqh>
#include <Mstng\Indicator\ZigZagElliot\Chart\ZigZagElliotDisplaySource.mqh>
#include <Mstng\Indicator\ZigZagElliot\Correction\M5ObservationSavedCorrection.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\Display\M5ObservationDisplayRange.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\Display\M5ObservationDisplayStatus.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\Display\M5ObservationDisplayUpdate.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\Read\M5ObservationDataLoader.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\Read\M5ObservationReadSource.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\Read\M5ObservationReadState.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\Read\M5ObservationStrengthLoader.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\Update\M5ObservationRecordCounts.mqh>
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

    /** 年別参照を開始する年。0は固定DB。 */
    int firstYear;

    /** 詳細読込用に接続中の年。0は旧DB。 */
    int selectedYear;

    /** 一覧に複数の保存先が含まれる場合true。 */
    bool mixedYears;

    /** 起動時に固定する表示設定。 */
    ZigZagElliotConfig config;

    /** 保存観測更新1回の区間別所要時間。 */
    M5ObservationUpdateTiming updateTiming;

    /** 読み取り専用の観測DB接続。 */
    ZigZagElliotM5ObservationHistoryReader reader;

    /** 表示配列と同じ期間の補正情報を照合する読取接続。 */
    M5ObservationCorrectionSummaryReader correctionSummaries;

    /** Run・取得範囲・既知時刻・正常反映済みDB情報。 */
    M5ObservationReadState readState;

    /** 読取対象のLIVEまたはTESTER。 */
    string sourceMode;

    /** 保存観測の補正詳細の読取接続と直近の比較結果。 */
    M5ObservationSavedCorrection savedCorrection;

    /** 表示範囲だけの通貨強弱履歴を読む専用キャッシュ。 */
    M5ObservationStrengthLoader strengthLoader;

    /** 表示範囲のM5足。未収録足もid=0として保持する。 */
    M5ObservationSummary records[];

    /** 表示中の保存件数と過去Runからの補完件数。 */
    M5ObservationRecordCounts recordCounts;

    /** DB・Run・取得状態の表示文。 */
    string status;

    /**
     * 参照元が未確定の状態で、最初の正常読込を待つ。
     */
    M5ObservationDisplayRead() {
        this.firstYear = 0;
        this.selectedYear = 0;
        this.mixedYears = false;
        this.sourceLogin = 0;
        this.recordCounts.reset();
        this.status = M5ObservationDisplayStatus::waiting();
    }

    /**
     * 保存観測の参照モード・指定Run・口座を確定する。
     */
    void initializeReadSource(MarketContext &fromMarketContext, const ZigZagElliotConfig &fromConfig) {
        this.marketContext = fromMarketContext;
        this.config = fromConfig;
        this.sourceMode = ZigZagElliotDisplaySource::resolveMode(this.config.m5ObservationDisplayTesterData);
        this.firstYear = 0;
        if (this.config.m5ObservationYearly && !ZigZagElliotDisplaySource::isTesterMode(this.sourceMode)) {
            this.firstYear = this.config.m5ObservationFirstYear;
        }
        this.readState.setRunId(this.config.m5ObservationDisplayRunId);
        this.captureObservationAccount();
    }

    /**
     * 通常の観測読込と選択中の補正読込に、同じ銘柄・モード・接続先を設定する。
     */
    void prepareReadSource(M5ObservationReadSource &fromSource) {
        fromSource.prepare(this.config, this.marketContext.symbolName, this.sourceMode, this.sourceServer);
        fromSource.selectYear(this.selectedYear);
    }

    /**
     * 保存観測の参照先となるサーバーまたは口座が変わったか確認する。
     */
    bool hasObservationSourceChanged() {
        return this.sourceServer != AccountInfoString(ACCOUNT_SERVER)
            || this.sourceLogin != AccountInfoInteger(ACCOUNT_LOGIN);
    }

    /**
     * クリック時に取得した表示範囲と前回の読込結果を照合する。
     * 読込範囲の再利用判定が終わるまで、前回の時刻と範囲を保持する。
     */
    bool prepareObservationRead(M5ObservationRefresh &fromRefresh) {
        this.updateTiming.enter(observationSourceCheck, GetMicrosecondCount());
        bool sourceChanged = this.hasObservationSourceChanged();
        this.updateTiming.enter(observationPrepare, GetMicrosecondCount());

        fromRefresh.nowTick = GetTickCount64();
        datetime chartBarTime = this.readObservationBar(fromRefresh);
        fromRefresh.clockRewound = this.readState.getLastKnownTime() > fromRefresh.knownTime;
        fromRefresh.barChanged = this.readState.getLastChartBarTime() != chartBarTime;
        fromRefresh.h1Display = this.marketContext.timeFrame == PERIOD_H1;
        fromRefresh.displaySeconds = PeriodSeconds(this.marketContext.timeFrame);
        if (!this.prepareObservationRange(fromRefresh)) {
            return false;
        }

        int year = M5ObservationYear::resolve(fromRefresh.selectedBar, this.firstYear);
        bool mixed = M5ObservationYear::resolve(fromRefresh.startTime, this.firstYear)
            != M5ObservationYear::resolve(fromRefresh.endTime - 1, this.firstYear);
        bool reset = sourceChanged || fromRefresh.clockRewound || this.selectedYear != year
            || mixed || this.mixedYears;
        this.selectedYear = year;
        this.mixedYears = mixed;
        if (reset) {
            this.resetSource();
        }

        M5ObservationRefreshPolicy::prepareReadRange(this.readState, fromRefresh, reset, ArraySize(this.records));
        this.readState.beginAttempt(chartBarTime, fromRefresh.knownTime, fromRefresh.startTime, fromRefresh.endTime);

        return true;
    }

    /**
     * クリック位置を中心に表示範囲を取得する。取得失敗時は次のクリックで再試行する。
     */
    bool prepareObservationRange(M5ObservationRefresh &fromRefresh) {
        this.updateTiming.setPath(M5_OBSERVATION_PATH_RANGE);

        datetime startTime = 0;
        datetime endTime = 0;
        bool limited = false;
        if (fromRefresh.knownTime <= 0 || !M5ObservationDisplayRange::getVisibleRange(this.marketContext,
                startTime, endTime, limited, GetPointer(this.updateTiming), fromRefresh.selectedBar)) {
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
            M5ObservationSummary &fromSaved[], string &fromError) {
        if (!M5ObservationDataLoader::read(fromSource, this.reader, this.correctionSummaries, this.readState,
                this.updateTiming, fromRefresh, fromSaved, fromError)) {
            this.savedCorrection.close();

            return false;
        }

        return true;
    }

    /**
     * 年境界を含む表示では年ごとに全件読込し、時刻順で一覧だけを連結する。
     * 詳細・補正パネル用の接続は選択年に固定する。
     */
    bool readYearRanges(M5ObservationRefresh &fromRefresh, M5ObservationSummary &fromSaved[], string &fromError) {
        datetime start = fromRefresh.startTime;
        fromRefresh.readStartTime = start;
        fromRefresh.reused = false;
        while (start < fromRefresh.endTime && start <= fromRefresh.knownTime) {
            int year = M5ObservationYear::resolve(start, this.firstYear);
            datetime end = M5ObservationYear::endOfRange(year, this.firstYear, fromRefresh.endTime);
            if (year < 0 || end <= start) {
                return false;
            }

            M5ObservationRefresh part = fromRefresh;
            part.startTime = start;
            part.endTime = end;
            part.incrementalStart = 0;
            part.reuseRange.clear();
            part.rangeInvalidated = true;
            start = end;
            if (year == 0 && !this.config.m5ObservationReadLegacy) {
                continue;
            }

            M5ObservationReadSource source;
            source.prepare(this.config, this.marketContext.symbolName, this.sourceMode, this.sourceServer);
            source.selectYear(year);
            M5ObservationSummary rows[];
            if (year == this.selectedYear) {
                if (!this.readObservations(source, part, rows, fromError)) {
                    return false;
                }

                M5ObservationCorrectionUpdater::applyToDisplayIfDue(source, part, this.readState,
                    this.correctionSummaries, rows, this.updateTiming);
                fromRefresh.selectedRunId = part.selectedRunId;
                fromRefresh.dataVersion = part.dataVersion;
                fromRefresh.maxId = part.maxId;
            } else if (!this.readAdjacentYear(source, part, rows)) {
                continue;
            }

            int offset = ArraySize(fromSaved);
            int count = ArraySize(rows);
            if (ArrayResize(fromSaved, offset + count) != offset + count) {
                return false;
            }

            for (int i = 0; i < count; i++) {
                fromSaved[offset + i] = rows[i];
            }
        }

        return true;
    }

    /**
     * 隣接年のDBが未作成・読込不可でも選択年の表示は継続する。
     */
    bool readAdjacentYear(const M5ObservationReadSource &fromSource, M5ObservationRefresh &fromPart,
            M5ObservationSummary &fromRows[]) {
        ZigZagElliotM5ObservationHistoryReader otherReader;
        M5ObservationCorrectionSummaryReader otherCorrections;
        M5ObservationReadState otherState;
        otherReader.setNavigationSeconds(MathMax(M5_BAR_SECONDS, fromPart.displaySeconds));
        otherState.setRunId(fromSource.runId);
        string error = "";
        bool success = M5ObservationDataLoader::read(fromSource, otherReader, otherCorrections,
            otherState, this.updateTiming, fromPart, fromRows, error);
        if (success) {
            M5ObservationCorrectionUpdater::applyToDisplayIfDue(fromSource, fromPart, otherState,
                otherCorrections, fromRows, this.updateTiming);
        }

        M5ObservationDataLoader::closeConnections(otherReader, otherCorrections, otherState);

        return success;
    }

    /**
     * 参照元変更・時刻巻戻り時に接続と通貨強弱を破棄し、設定Runから読み直す。
     */
    void resetSource() {
        this.releaseSource();
        this.readState.setRunId(this.config.m5ObservationDisplayRunId);

        this.captureObservationAccount();
    }

    /**
     * 終了時と参照元の切替時に、接続と参照元に依存するキャッシュを解放する。
     */
    void releaseSource() {
        this.savedCorrection.close();
        M5ObservationDataLoader::closeConnections(this.reader, this.correctionSummaries, this.readState);
        this.strengthLoader.reset();
    }

    /**
     * 古い読込結果を破棄し、表示内容が変わる場合だけ再描画を要求する。
     */
    bool clearReadResult(const string fromStatus) {
        this.readState.invalidate();
        bool changed = this.status != fromStatus || ArraySize(this.records) > 0;
        ArrayFree(this.records);
        this.recordCounts.reset();
        this.status = fromStatus;

        return changed;
    }

    /**
     * 待機表示の反映後、範囲を取得できなかった場合だけ再取得を予約する。
     */
    void finishRecovery(const ENUM_M5_OBSERVATION_RECOVERY fromReason) {
        if (M5ObservationDisplayUpdate::shouldResetRange(fromReason)) {
            this.readState.resetRange();
        }
    }

private:
    /** 読取対象の取引サーバー。 */
    string sourceServer;

    /** 通貨強弱DBの参照口座。切替時に別口座のキャッシュを破棄する。 */
    long sourceLogin;

    /**
     * 対象銘柄の現在足を系列から取得し、取得後のサーバー時刻を読込基準にする。
     */
    datetime readObservationBar(M5ObservationRefresh &fromRefresh) {
        this.updateTiming.enter(observationSeries, GetMicrosecondCount());
        datetime currentBar = DrawChartViewCache::barTime(this.marketContext.symbolName, this.marketContext.timeFrame, 0);
        this.updateTiming.enter(observationPrepare, GetMicrosecondCount());
        fromRefresh.knownTime = TimeCurrent();

        return currentBar;
    }

    /**
     * 初期化時と参照元の再設定時に、観測と通貨強弱の参照口座を記録する。
     */
    void captureObservationAccount() {
        this.sourceServer = AccountInfoString(ACCOUNT_SERVER);
        this.sourceLogin = AccountInfoInteger(ACCOUNT_LOGIN);
    }
};

#endif // MSTNG_ZZE_M5_OBSERVATION_DISPLAY_READ_MQH
