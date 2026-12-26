//+------------------------------------------------------------------+
//|                                     M5ObservationDisplayRead.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZZE_M5_OBSERVATION_DISPLAY_READ_MQH
#define MSTNG_ZZE_M5_OBSERVATION_DISPLAY_READ_MQH

#include <Mstng\Common\MarketContext.mqh>
#include <Mstng\Database\Query\M5ObservationCorrectionMarkerReader.mqh>
#include <Mstng\Database\Query\ZigZagElliotM5ObservationHistoryData.mqh>
#include <Mstng\Database\Query\ZigZagElliotM5ObservationHistoryReader.mqh>
#include <Mstng\Draw\Cache\DrawChartViewCache.mqh>
#include <Mstng\Draw\Chart\ChartMouseMoveSubscription.mqh>
#include <Mstng\Draw\Observation\M5ObservationMarkerSymbol.mqh>
#include <Mstng\Indicator\ZigZagElliot\Chart\ZigZagElliotDisplaySource.mqh>
#include <Mstng\Indicator\ZigZagElliot\Correction\M5ObservationSavedCorrection.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\Display\M5ObservationDisplayRange.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\Display\M5ObservationDisplayStatus.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\Display\M5ObservationDisplayUpdate.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\Display\M5ObservationVisibleRangeCache.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\Read\M5ObservationDataLoader.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\Read\M5ObservationReadSource.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\Read\M5ObservationReadState.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\Read\M5ObservationRefreshPlan.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\Read\M5ObservationStrengthLoader.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\Update\M5ObservationRecordCounts.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\Update\M5ObservationRefreshPolicy.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\Update\M5ObservationUpdateTiming.mqh>
#include <Mstng\Indicator\ZigZagElliot\ZigZagElliotConfig.mqh>
#include <Mstng\Util\Util.mqh>

/**
 * 読込計画の準備結果。更新時刻前は表示を保ち、範囲未確定時だけチャート待ちに戻す。
 */
enum ENUM_M5_OBSERVATION_PLAN_STATUS {
    M5_OBSERVATION_PLAN_SKIP,
    M5_OBSERVATION_PLAN_WAIT_CHART,
    M5_OBSERVATION_PLAN_READY
};

/**
 * 保存観測の読込状態を保持し、更新確認と可視範囲の取得、履歴読込を行う。
 */
class M5ObservationDisplayRead {
protected:
    /** 表示対象の銘柄とチャート時間足。 */
    MarketContext marketContext;

    /** 起動時に固定する表示設定。 */
    ZigZagElliotConfig config;

    /** 保存観測更新1回の区間別所要時間。 */
    M5ObservationUpdateTiming updateTiming;

    /** 順位帯などと共同管理する、ホバー用のマウス移動通知。 */
    ChartMouseMoveSubscription mouseMoveSubscription;

    /** 読み取り専用の観測DB接続。 */
    ZigZagElliotM5ObservationHistoryReader reader;

    /** 表示配列と同じ期間の補正マーカーを照合する読取接続。 */
    M5ObservationCorrectionMarkerReader correctionMarkers;

    /** Run・取得範囲・試行時刻・正常反映済みDB情報。 */
    M5ObservationReadState readState;

    /** 表示操作・足・履歴本数が変わらない間の可視範囲。 */
    M5ObservationVisibleRangeCache visibleRangeCache;

    /** 読取対象のLIVEまたはTESTER。 */
    string sourceMode;

    /** 保存観測の補正詳細の読取接続と直近の比較結果。 */
    M5ObservationSavedCorrection savedCorrection;

    /** 表示範囲だけの通貨強弱履歴を読む専用キャッシュ。 */
    M5ObservationStrengthLoader strengthLoader;

    /** 表示範囲のM5足。未収録足もid=0として保持する。 */
    M5ObservationHistoryRecord records[];

    /** 表示中の保存件数と過去Runからの補完件数。 */
    M5ObservationRecordCounts recordCounts;

    /** DB・Run・取得状態の表示文。 */
    string status;

    /**
     * 参照元が未確定の状態で、最初の正常読込を待つ。
     */
    M5ObservationDisplayRead() {
        this.sourceLogin = 0;
        this.checkedRangeRevision = -1;
        this.recordCounts.reset();
        this.status = M5ObservationDisplayStatus::waiting();
    }

    /**
     * 保存観測の参照モードと口座を確定し、以前の表示範囲を無効化する。
     */
    void initializeReadSource(MarketContext &fromMarketContext, const ZigZagElliotConfig &fromConfig) {
        this.marketContext = fromMarketContext;
        this.visibleRangeCache.invalidate();
        this.config = fromConfig;
        this.sourceMode = ZigZagElliotDisplaySource::resolveMode(this.config.m5ObservationDisplayTesterData);
        this.captureObservationAccount();
    }

    /**
     * 通常の観測読込と選択中の補正読込に、同じ銘柄・モード・接続先を設定する。
     */
    void prepareReadSource(M5ObservationReadSource &fromSource) {
        fromSource.prepare(this.config, this.marketContext.symbolName, this.sourceMode, this.sourceServer);
    }

    /**
     * 保存観測の参照先となるサーバーまたは口座が変わったか確認する。
     */
    bool hasObservationSourceChanged() {
        return this.sourceServer != AccountInfoString(ACCOUNT_SERVER)
            || this.sourceLogin != AccountInfoInteger(ACCOUNT_LOGIN);
    }

    /**
     * 端末とチャートごとの巡回位相、指定Runを読込状態に設定する。
     */
    void initializeRefreshState() {
        this.pollPhase = M5ObservationRefreshPolicy::resolvePollPhase(TerminalInfoString(TERMINAL_DATA_PATH), ChartID());
        this.readState.setRunId(this.config.m5ObservationDisplayRunId);
    }

    /**
     * 同じ確認時刻の足・表示範囲・保存元を使い、今回の読込計画を決定する。
     * 読込試行の開始は表示側が再描画・保留・リセットを処理した後に行う。
     */
    ENUM_M5_OBSERVATION_PLAN_STATUS prepareObservationPlan(const bool fromViewChanged,
            M5ObservationRefresh &fromRefresh, M5ObservationRefreshPlan &fromPlan) {
        this.updateTiming.enter(observationSourceCheck, GetMicrosecondCount());
        bool sourceChanged = this.hasObservationSourceChanged();
        this.updateTiming.enter(observationPrepare, GetMicrosecondCount());

        datetime chartBarTime = 0;
        bool checkRange = this.prepareObservationCheck(fromViewChanged, sourceChanged, fromRefresh, fromPlan, chartBarTime);
        if (!checkRange && !sourceChanged) {
            return M5_OBSERVATION_PLAN_SKIP;
        }

        if (!this.prepareObservationRange(fromRefresh, chartBarTime, fromViewChanged || fromRefresh.clockRewound)) {
            return M5_OBSERVATION_PLAN_WAIT_CHART;
        }

        fromPlan.resolve(this.readState, fromRefresh, sourceChanged);

        return M5_OBSERVATION_PLAN_READY;
    }

    /**
     * 同じ入口時刻で足・サーバー時刻・巡回位相を取得し、範囲確認が必要か判定する。
     */
    bool prepareObservationCheck(const bool fromViewChanged, const bool fromSourceChanged, M5ObservationRefresh &fromRefresh,
            M5ObservationRefreshPlan &fromPlan, datetime &fromChartBarTime) {
        fromRefresh.nowTick = GetTickCount64();
        fromRefresh.pollPhase = this.pollPhase;

        fromChartBarTime = this.readState.getLastCheckedBar();
        if (!fromViewChanged && !fromSourceChanged
                && this.canSkipObservationCheck(fromRefresh, fromPlan, fromChartBarTime)) {
            return false;
        }

        fromChartBarTime = this.readObservationBar(fromRefresh);

        return fromPlan.prepare(this.readState, fromRefresh, fromChartBarTime, fromViewChanged);
    }

    /**
     * マウス移動の購読を確認し、今回の表示範囲を取得する。履歴不足なら呼び出し側へ失敗を返す。
     */
    bool prepareObservationRange(M5ObservationRefresh &fromRefresh, const datetime fromChartBarTime,
            const bool fromForce) {
        this.readState.markChecked(fromRefresh.nowTick, fromChartBarTime);
        this.updateTiming.setPath(M5_OBSERVATION_PATH_RANGE);
        if (showM5ObservationMarkers) {
            this.updateTiming.enter(observationMouseSubscription, GetMicrosecondCount());
            this.mouseMoveSubscription.acquire(ChartID());
            this.updateTiming.enter(observationPrepare, GetMicrosecondCount());
        }

        datetime startTime = 0;
        datetime endTime = 0;
        bool limited = false;
        if (fromRefresh.knownTime <= 0 || !this.getVisibleRange(fromRefresh.nowTick, fromChartBarTime,
                fromForce || Util::isStrategyTester(), startTime, endTime, limited, fromRefresh.selectedBar)) {
            return false;
        }

        fromRefresh.startTime = startTime;
        fromRefresh.endTime = endTime;
        fromRefresh.limited = limited;
        this.checkedRangeRevision = DrawChartViewCache::getRangeRevision();

        return true;
    }

    /**
     * 設定Runと差分読込状態を分けて渡し、観測の取得または再利用を行う。
     */
    bool readObservations(const M5ObservationReadSource &fromSource, M5ObservationRefresh &fromRefresh,
            M5ObservationHistoryRecord &fromSaved[], string &fromError) {
        if (!M5ObservationDataLoader::read(fromSource, this.reader, this.correctionMarkers, this.readState,
                this.updateTiming, fromRefresh, fromSaved, fromError)) {
            this.savedCorrection.close();

            return false;
        }

        return true;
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
        M5ObservationDataLoader::closeConnections(this.reader, this.correctionMarkers, this.readState);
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

    /** 初期化時に決めた定期読込の担当時刻（ミリ秒）。 */
    ulong pollPhase;

    /** 最後に表示範囲を確認した時点の画面・履歴の変更番号。 */
    long checkedRangeRevision;

    /**
     * 表示・参照元が同じ通常の待機中に限り、前回確認した足で巡回期限を先に判定する。
     */
    bool canSkipObservationCheck(M5ObservationRefresh &fromRefresh, M5ObservationRefreshPlan &fromPlan,
            const datetime fromCheckedBar) {
        fromRefresh.knownTime = TimeCurrent();

        return this.canReuseCheckedBar(fromCheckedBar, fromRefresh.knownTime)
            && !fromPlan.prepare(this.readState, fromRefresh, fromCheckedBar, false);
    }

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
     * 直近の確認足が現在も続き、表示条件と履歴に変更がない場合だけ待機判定を許可する。
     * 他銘柄のティックでも進むサーバー時刻は範囲確認に限り、足の開始時刻には使わない。
     */
    bool canReuseCheckedBar(const datetime fromBarTime, const datetime fromKnownTime) {
        return fromBarTime > 0 && fromKnownTime >= fromBarTime
            && fromKnownTime < fromBarTime + PeriodSeconds(this.marketContext.timeFrame)
            && this.readState.getConnected() && this.readState.getObservationDataVersion() > 0
            && this.checkedRangeRevision == DrawChartViewCache::getRangeRevision()
            && !Util::isStrategyTester();
    }

    /**
     * 初期化時と参照元の再設定時に、観測と通貨強弱の参照口座を記録する。
     */
    void captureObservationAccount() {
        this.sourceServer = AccountInfoString(ACCOUNT_SERVER);
        this.sourceLogin = AccountInfoInteger(ACCOUNT_LOGIN);
    }

    /**
     * 可視チャート足を上限内のM5枠へ対応付ける。上位足は表示足を分断しない。
     * 通常更新は最大15秒再利用し、表示変更・新足・履歴変化では取り直す。
     */
    bool getVisibleRange(const ulong fromNowTick, const datetime fromBarTime, const bool fromForce,
            datetime &fromStart, datetime &fromEnd, bool &fromLimited, const datetime fromSelectedBar = 0) {
        this.updateTiming.enter(observationSeries, GetMicrosecondCount());
        int barCount = DrawChartViewCache::barCount(this.marketContext.symbolName, this.marketContext.timeFrame);
        this.updateTiming.enter(observationPrepare, GetMicrosecondCount());
        if (this.visibleRangeCache.tryGet(fromNowTick, fromBarTime, barCount, fromForce,
                fromStart, fromEnd, fromLimited)) {
            return true;
        }

        this.visibleRangeCache.invalidate();
        if (!M5ObservationDisplayRange::getVisibleRange(this.marketContext, fromStart, fromEnd, fromLimited,
                GetPointer(this.updateTiming), fromSelectedBar)) {
            return false;
        }

        this.visibleRangeCache.store(fromNowTick, fromBarTime, barCount, fromStart, fromEnd, fromLimited);

        return true;
    }
};

#endif // MSTNG_ZZE_M5_OBSERVATION_DISPLAY_READ_MQH
