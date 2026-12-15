//+------------------------------------------------------------------+
//|                               M5ObservationDisplayController.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_INDICATOR_M5_OBSERVATION_DISPLAY_CONTROLLER_MQH
#define MSTNG_INDICATOR_M5_OBSERVATION_DISPLAY_CONTROLLER_MQH

#include <Mstng\Common\MarketContext.mqh>
#include <Mstng\Database\Query\M5ObservationCorrectionMarkerReader.mqh>
#include <Mstng\Database\Query\M5ObservationRecordSearch.mqh>
#include <Mstng\Database\Query\ZigZagElliotM5ObservationHistoryData.mqh>
#include <Mstng\Database\Query\ZigZagElliotM5ObservationHistoryReader.mqh>
#include <Mstng\Draw\ChartMouseMoveSubscription.mqh>
#include <Mstng\Draw\DrawChartRedrawBatch.mqh>
#include <Mstng\Draw\DrawChartViewCache.mqh>
#include <Mstng\Draw\DrawZigZagElliotM5Observations.mqh>
#include <Mstng\Indicator\ZigZagElliot\M5ObservationCorrectionUpdater.mqh>
#include <Mstng\Indicator\ZigZagElliot\M5ObservationDataLoader.mqh>
#include <Mstng\Indicator\ZigZagElliot\M5ObservationDisplayRange.mqh>
#include <Mstng\Indicator\ZigZagElliot\M5ObservationDisplayStatus.mqh>
#include <Mstng\Indicator\ZigZagElliot\M5ObservationReadSource.mqh>
#include <Mstng\Indicator\ZigZagElliot\M5ObservationReadState.mqh>
#include <Mstng\Indicator\ZigZagElliot\M5ObservationRecordUpdater.mqh>
#include <Mstng\Indicator\ZigZagElliot\M5ObservationRefreshPolicy.mqh>
#include <Mstng\Indicator\ZigZagElliot\M5ObservationSavedCorrection.mqh>
#include <Mstng\Indicator\ZigZagElliot\M5ObservationStrengthLoader.mqh>
#include <Mstng\Indicator\ZigZagElliot\M5ObservationUpdateTiming.mqh>
#include <Mstng\Indicator\ZigZagElliot\M5ObservationVisibleRangeCache.mqh>
#include <Mstng\Indicator\ZigZagElliot\ZigZagElliotConfig.mqh>
#include <Mstng\Indicator\ZigZagElliot\ZigZagElliotDisplaySource.mqh>
#include <Mstng\Util\Util.mqh>

/**
 * 保存観測の表示を解除し、再取得を待つ理由。
 */
enum ENUM_M5_OBSERVATION_RECOVERY {
    M5_OBSERVATION_WAIT_RANGE,
    M5_OBSERVATION_WAIT_CHART,
    M5_OBSERVATION_WAIT_PREVIOUS,
    M5_OBSERVATION_WAIT_DISPLAY,
    M5_OBSERVATION_WAIT_DATABASE
};

/**
 * 表示範囲内の保存波動と、同M5時刻の通貨強弱履歴を目印・詳細パネルへ渡す。
 * Run未指定時は最新Runへ追従する。補正状態は一括で読み、前後パネルは選択時だけ復元する。
 */
class M5ObservationDisplayController {
public:
    /**
     * 未接続・未表示の状態を設定する。
     */
    M5ObservationDisplayController() {
        this.drawer = NULL;
        this.panel = NULL;
        this.sourceLogin = 0;
        this.matchedRecordCount = 0;
        this.supplementedRecordCount = 0;
        this.status = M5ObservationDisplayStatus::waiting();
    }

    /**
     * 表示用接続と自分のオブジェクトを解放する。
     */
    ~M5ObservationDisplayController() {
        this.mouseMoveSubscription.release();
        this.releaseSource();
        if (this.drawer != NULL) {
            delete this.drawer;
            this.drawer = NULL;
        }
    }

    /**
     * 参照設定を保持する。DBが未作成でも通常の分析を停止させない。
     */
    bool initialize(MarketContext &fromMarketContext, ZigZagElliotConfig &fromConfig) {
        if (!this.validateSettings(fromMarketContext.timeFrame, fromConfig)) {
            return false;
        }

        this.initializeReadSource(fromMarketContext, fromConfig);
        this.initializeRefreshState();

        return this.initializeDrawer();
    }

    /**
     * 表示変更時とチャートごとに分散した15秒周期で更新を確認する。
     * 表示上限内で未変更なら再利用し、通常更新は末尾・追加IDの区間だけ取得する。
     * 観測・通貨強弱とも60秒ごとに全範囲を再照合し、過去分の修正も反映する。
     * テスターでは表示足が進んだ時も取得し、その時点より後の記録は除外する。
     */
    void update(const bool fromViewChanged = false) {
        this.updateTiming.begin(GetMicrosecondCount(), fromViewChanged);
        if (this.drawer == NULL) {
            return;
        }

        M5ObservationRefresh refresh;
        if (!this.prepareObservationRead(fromViewChanged, refresh)) {
            return;
        }

        datetime barTimes[];
        if (!this.prepareReuseRange(refresh, barTimes)) {
            return;
        }

        M5ObservationReadSource source;
        source.prepare(this.config, this.marketContext.symbolName, this.sourceMode, this.sourceServer);

        M5ObservationHistoryRecord saved[];
        string error = "";
        if (!this.readObservations(source, refresh, saved, error)) {
            this.recoverDisplay(M5_OBSERVATION_WAIT_DATABASE, error);

            return;
        }

        if (refresh.reused) {
            this.applyObservationRange(refresh, false);
        } else if (!this.applyObservations(source, refresh, saved, barTimes)) {
            return;
        }

        this.redraw();
    }

    /**
     * 通常チャートと同じパネルを保存観測の表示先として接続する。
     */
    void setPanel(DrawElliotPanel *fromPanel) {
        this.panel = fromPanel;
        if (this.drawer != NULL) {
            this.drawer.setPanel(fromPanel);
        }
    }

    /**
     * 呼出元が更新直後に計測を閉じ、遅延した更新の内訳を受け取る。
     */
    string completeUpdateTiming(const ulong fromMicroseconds, const ulong fromTick) {
        return this.updateTiming.finish(fromMicroseconds, fromTick, ArraySize(this.records));
    }

    /**
     * 読込済みの表示範囲内で前後の保存時刻へ移動する。
     */
    bool navigatePanel(const int fromDirection) {
        if (this.drawer == NULL) {
            return false;
        }

        bool changed = this.drawer.navigatePanel(this.records, fromDirection, this.marketContext.digits);
        if (changed) {
            this.redraw();
        }

        return changed;
    }

    /**
     * 取得済みの保存値だけを再描画する。
     */
    void redraw() {
        if (this.drawer != NULL) {
            this.updateSavedCorrection();
            this.updateTiming.enter(observationDraw, GetMicrosecondCount());
            bool success = this.drawer.draw(this.records, this.status, this.marketContext.digits, this.updateTiming.getDrawTiming());
            // 準備失敗で旧マーカーを消した場合や、一部だけ反映した場合も描画を要求する。
            if (!success || this.drawer.needsRedraw()) {
                DrawChartRedrawBatch::request(0);
            }

            this.updateTiming.enter(observationPrepare, GetMicrosecondCount());
        }
    }

    /**
     * 描画済みの目印に重なった時だけ、保存値の色付き説明を更新する。
     * DBの追加取得やチャート時系列の参照は行わない。
     */
    void onMouseMove(const int fromX, const int fromY) {
        if (this.drawer != NULL && this.drawer.onMouseMove(fromX, fromY, this.records)) {
            DrawChartRedrawBatch::request(0);
        }
    }

    /**
     * 自分の目印だけを選択し、次の描画でその一件の補正読込を許可する。
     */
    bool onObjectClick(const string fromObjectName) {
        if (this.drawer == NULL) {
            return false;
        }

        bool selected = this.drawer.onObjectClick(fromObjectName, this.records, this.status, this.marketContext.digits);
        if (selected) {
            this.savedCorrection.invalidate();
        }

        return selected;
    }

private:
    /** 通常表示と共用するパネルへの非所有参照。 */
    DrawElliotPanel *panel;

    /** 選択中の保存観測だけの補正読込状態。 */
    M5ObservationSavedCorrection savedCorrection;

    /**
     * 選択時刻を二分探索し、補正DBへの照会を表示中の一件に限定する。
     */
    void updateSavedCorrection() {
        if (this.panel == NULL || !this.panel.isSavedObservationMode()) {
            return;
        }

        int first = M5ObservationRecordSearch::findRecordIndex(this.records, this.panel.getSavedTime());
        if (first < 0) {
            return;
        }

        this.updateTiming.enter(observationDbCorrection, GetMicrosecondCount());
        M5ObservationReadSource source;
        source.prepare(this.config, this.marketContext.symbolName, this.sourceMode, this.sourceServer);
        this.savedCorrection.update(this.records[first], source.symbol, source.fileName,
            source.useCommonFolder, source.correctionFile, source.isTesterMode(),
            this.reader, this.panel);
    }

    /** 表示操作・足・履歴本数が変わらない間の可視範囲。 */
    M5ObservationVisibleRangeCache visibleRangeCache;

    /** 保存観測更新1回の区間別所要時間。 */
    M5ObservationUpdateTiming updateTiming;

    /** 初期化時に決めた定期読込の担当時刻（ミリ秒）。 */
    ulong pollPhase;

    /** 表示対象の銘柄とチャート時間足。 */
    MarketContext marketContext;

    /** 起動時に固定する表示設定。 */
    ZigZagElliotConfig config;

    /** 読み取り専用の観測DB接続。 */
    ZigZagElliotM5ObservationHistoryReader reader;

    /** 表示配列と同じ期間の補正マーカーを照合する読取接続。 */
    M5ObservationCorrectionMarkerReader correctionMarkers;

    /** Run・取得範囲・試行時刻・正常反映済みDB情報。 */
    M5ObservationReadState readState;

    /** 表示範囲だけの通貨強弱履歴を読む専用キャッシュ。 */
    M5ObservationStrengthLoader strengthLoader;

    /** このインスタンスが所有する目印・パネル。 */
    DrawZigZagElliotM5Observations *drawer;

    /** 順位帯などと共同管理する、ホバー用のマウス移動通知。 */
    ChartMouseMoveSubscription mouseMoveSubscription;

    /** 表示範囲のM5足。未収録足もid=0として保持する。 */
    M5ObservationHistoryRecord records[];

    /** 表示配列内の保存済み観測件数。差分更新では置換区間の増減だけを反映する。 */
    int matchedRecordCount;

    /** 保存済み観測のうち過去Runから補完した件数。 */
    int supplementedRecordCount;

    /** 読取対象のLIVEまたはTESTER。 */
    string sourceMode;

    /** 読取対象の取引サーバー。 */
    string sourceServer;

    /** 通貨強弱DBの参照口座。切替時に別口座のキャッシュを破棄する。 */
    long sourceLogin;

    /** DB・Run・取得状態の表示文。 */
    string status;

    /**
     * DBを開かずに対象時間足、ファイル名、Run IDを検証する。
     */
    bool validateSettings(const ENUM_TIMEFRAMES fromTimeFrame, const ZigZagElliotConfig &fromConfig) {
        return ZigZagElliotConfig::supportsM5ObservationDisplay(fromTimeFrame)
            && fromConfig.m5ObservationDisplayFileName != "" && fromConfig.m5ObservationDisplayRunId >= 0;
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
     * 端末とチャートごとの巡回位相、指定Runを読込状態に設定する。
     */
    void initializeRefreshState() {
        this.pollPhase = M5ObservationRefreshPolicy::resolvePollPhase(TerminalInfoString(TERMINAL_DATA_PATH), ChartID());
        this.readState.setRunId(this.config.m5ObservationDisplayRunId);
    }

    /**
     * 描画先を作成できた場合だけ詳細の取得先を接続し、マウス移動を購読する。
     */
    bool initializeDrawer() {
        string prefix = "ZzeM5Obs-" + IntegerToString((long)GetMicrosecondCount()) + "-";
        this.drawer = new DrawZigZagElliotM5Observations(0, prefix);
        if (this.drawer != NULL) {
            this.drawer.setDetailSource(GetPointer(this.reader));
            this.mouseMoveSubscription.acquire(ChartID());
        }

        return this.drawer != NULL;
    }

    /**
     * 表示範囲と更新時刻を確認する。差分開始位置は前回の範囲を上書きする前に決める。
     *
     * @return 今回DBの更新確認へ進む場合はtrue。
     */
    bool prepareObservationRead(const bool fromViewChanged, M5ObservationRefresh &fromRefresh) {
        ulong nowTick = GetTickCount64();
        this.updateTiming.enter(observationSeries, GetMicrosecondCount());
        datetime chartBarTime = DrawChartViewCache::barTime(this.marketContext.symbolName, this.marketContext.timeFrame, 0);
        this.updateTiming.enter(observationPrepare, GetMicrosecondCount());
        fromRefresh.knownTime = TimeCurrent();
        fromRefresh.nowTick = nowTick;
        fromRefresh.pollPhase = this.pollPhase;
        if (!M5ObservationRefreshPolicy::prepareCheck(this.readState, fromRefresh, chartBarTime, fromViewChanged)) {
            return false;
        }

        if (!this.prepareObservationRange(fromRefresh, chartBarTime, fromViewChanged || fromRefresh.clockRewound)) {
            return false;
        }

        bool rangeChanged = fromRefresh.startTime != this.readState.getLoadedStart()
            || fromRefresh.endTime != this.readState.getLoadedEnd();
        this.updateTiming.enter(observationSourceCheck, GetMicrosecondCount());
        bool sourceChanged = this.hasObservationSourceChanged();
        this.updateTiming.enter(observationPrepare, GetMicrosecondCount());

        ENUM_M5_OBSERVATION_READ_ACTION action = M5ObservationRefreshPolicy::resolveAction(this.readState,
            fromRefresh, fromViewChanged, rangeChanged, sourceChanged, fromRefresh.clockRewound);
        if (!this.applyObservationReadAction(action, rangeChanged)) {
            return false;
        }

        M5ObservationRefreshPolicy::prepareReadRange(this.readState, fromRefresh, action, rangeChanged,
            fromViewChanged, ArraySize(this.records));
        this.readState.beginAttempt(nowTick, chartBarTime, fromRefresh.knownTime, fromRefresh.startTime, fromRefresh.endTime);

        return true;
    }

    /**
     * 更新方針に従い、既存表示の再描画・読込延期・参照元の初期化を行う。
     * @return 今回の読込試行を開始する場合だけtrue。
     */
    bool applyObservationReadAction(const ENUM_M5_OBSERVATION_READ_ACTION fromAction, const bool fromRangeChanged) {
        if (fromAction == M5_OBSERVATION_READ_SKIP || fromAction == M5_OBSERVATION_READ_REDRAW) {
            bool redrawRequired = fromAction == M5_OBSERVATION_READ_REDRAW;
            if (!redrawRequired && !fromRangeChanged) {
                this.updateTiming.enter(observationMarkerCheck, GetMicrosecondCount());
                redrawRequired = this.drawer.checkMarkerObjects();
                this.updateTiming.enter(observationPrepare, GetMicrosecondCount());
            }

            if (redrawRequired) {
                this.redraw();
            }

            return false;
        }

        if (fromAction == M5_OBSERVATION_READ_DEFER) {
            if (fromRangeChanged) {
                this.recoverDisplay(M5_OBSERVATION_WAIT_RANGE);
            }

            return false;
        }

        if (fromAction == M5_OBSERVATION_READ_RESET) {
            this.resetSource();
        }

        return true;
    }

    /**
     * マウス移動の購読を確認し、今回の表示範囲を取得する。履歴不足なら旧表示を消す。
     */
    bool prepareObservationRange(M5ObservationRefresh &fromRefresh, const datetime fromChartBarTime,
            const bool fromForce) {
        this.readState.markChecked(fromRefresh.nowTick);
        this.updateTiming.setPath("range");
        this.updateTiming.enter(observationMouseSubscription, GetMicrosecondCount());
        this.mouseMoveSubscription.acquire(ChartID());
        this.updateTiming.enter(observationPrepare, GetMicrosecondCount());
        datetime startTime = 0;
        datetime endTime = 0;
        bool limited = false;
        if (fromRefresh.knownTime <= 0 || !this.getVisibleRange(fromRefresh.nowTick, fromChartBarTime,
                fromForce || Util::isStrategyTester(), startTime, endTime, limited)) {
            this.recoverDisplay(M5_OBSERVATION_WAIT_CHART);

            return false;
        }

        fromRefresh.startTime = startTime;
        fromRefresh.endTime = endTime;
        fromRefresh.limited = limited;

        return true;
    }

    /**
     * 初期化時と参照元の再設定時に、観測と通貨強弱の参照口座を記録する。
     */
    void captureObservationAccount() {
        this.sourceServer = AccountInfoString(ACCOUNT_SERVER);
        this.sourceLogin = AccountInfoInteger(ACCOUNT_LOGIN);
    }

    /**
     * 保存観測の参照先となるサーバーまたは口座が変わったか確認する。
     */
    bool hasObservationSourceChanged() {
        return this.sourceServer != AccountInfoString(ACCOUNT_SERVER)
            || this.sourceLogin != AccountInfoInteger(ACCOUNT_LOGIN);
    }

    /**
     * 設定Runと差分読込状態を分けて渡し、既存配列を再利用する場合は補正を定期確認する。
     */
    bool readObservations(const M5ObservationReadSource &fromSource, M5ObservationRefresh &fromRefresh,
            M5ObservationHistoryRecord &fromSaved[], string &fromError) {
        if (!M5ObservationDataLoader::read(fromSource, this.reader, this.correctionMarkers, this.readState,
                this.updateTiming, fromRefresh, fromSaved, fromError)) {
            return false;
        }

        if (fromRefresh.reused && this.readState.beginCorrectionCheck(fromRefresh.nowTick)) {
            this.applyObservationCorrections(fromSource, fromRefresh);
        }

        return true;
    }

    /**
     * 既存の観測へ補正を反映し、更新時間の計測を準備区間へ戻す。
     */
    void applyObservationCorrections(const M5ObservationReadSource &fromSource, const M5ObservationRefresh &fromRefresh) {
        M5ObservationCorrectionUpdater::apply(fromSource, fromRefresh, this.correctionMarkers, this.records,
            this.updateTiming);
        this.updateTiming.enter(observationPrepare, GetMicrosecondCount());
    }

    /**
     * 読み取った観測を表示足へ統合し、成功後にだけ差分情報を確定して通貨強弱を反映する。
     * 表示足や配列の準備に失敗した場合は古い表示を消して次回の再取得に備える。
     */
    bool applyObservations(const M5ObservationReadSource &fromSource, const M5ObservationRefresh &fromRefresh,
            const M5ObservationHistoryRecord &fromSaved[], datetime &fromBarTimes[]) {
        this.drawer.invalidateHourRepresentatives();
        if (ArraySize(fromBarTimes) == 0 && !this.prepareDisplayBarTimes(fromRefresh, fromBarTimes)) {
            return false;
        }

        bool updateInPlace = this.canUpdateRecordsInPlace(fromRefresh, fromBarTimes);
        ENUM_M5_OBSERVATION_UPDATE_RESULT updateResult = M5ObservationRecordUpdater::update(
            this.records, fromBarTimes, fromSaved, fromRefresh.readStartTime, fromRefresh.startTime,
            fromRefresh.selectedRunId, updateInPlace, this.matchedRecordCount, this.supplementedRecordCount,
            fromRefresh.reuseRange);
        this.updateTiming.enter(observationPrepare, GetMicrosecondCount());
        if (updateResult != M5_OBSERVATION_UPDATE_OK) {
            if (updateResult == M5_OBSERVATION_UPDATE_PREVIOUS_FAILED) {
                this.recoverDisplay(M5_OBSERVATION_WAIT_PREVIOUS);
            } else {
                this.recoverDisplay(M5_OBSERVATION_WAIT_DISPLAY);
            }

            return false;
        }

        this.completeObservationUpdate(fromSource, fromRefresh, updateInPlace);

        return true;
    }

    /**
     * 再利用候補がある場合だけ先に表示足を取得し、既存の観測時刻と照合する。
     * 履歴不足は更新を中断し、時刻の不一致は取得済みの表示足を使って読み直す。
     */
    bool prepareReuseRange(M5ObservationRefresh &fromRefresh, datetime &fromBarTimes[]) {
        if (!fromRefresh.reuseRange.isAvailable()) {
            return true;
        }

        if (!this.prepareDisplayBarTimes(fromRefresh, fromBarTimes)) {
            return false;
        }

        if (!M5ObservationRecordUpdater::coversRange(this.records, fromBarTimes, fromRefresh.reuseRange)) {
            fromRefresh.reuseRange.clear();
        }

        return true;
    }

    /**
     * 表示足を取得する。履歴不足時は次のイベントで同じ範囲を再取得できるようにする。
     * H1ではH1系列から既知時刻までのM5枠を作り、始値テストで下位足を参照しない。
     */
    bool prepareDisplayBarTimes(const M5ObservationRefresh &fromRefresh, datetime &fromBarTimes[]) {
        int count = M5ObservationDisplayRange::copyDisplayBarTimes(this.marketContext,
            fromRefresh.startTime, fromRefresh.endTime, fromRefresh.knownTime, fromBarTimes);
        if (count <= 0 || count > M5_OBSERVATION_MAX_SLOTS) {
            this.recoverDisplay(M5_OBSERVATION_WAIT_DISPLAY);

            return false;
        }

        return true;
    }

    /**
     * 同じRunで表示足の並びが変わらない差分読込だけ、既存配列を直接更新できる。
     * 件数・両端が同じでも履歴補完で途中の足が変わった場合は再構築する。
     */
    bool canUpdateRecordsInPlace(const M5ObservationRefresh &fromRefresh, const datetime &fromBarTimes[]) {
        return fromRefresh.readStartTime > fromRefresh.startTime && !fromRefresh.rangeInvalidated
            && this.readState.getResolvedRunId() == fromRefresh.selectedRunId
            && M5ObservationRecordUpdater::hasSameRecordTimes(this.records, fromBarTimes);
    }

    /**
     * 表示足を決められないときだけ範囲を解除し、次のイベントで取得し直す。
     * 範囲変更の読込延期・前回配列の退避失敗・DB読込失敗は読込間隔を維持する。
     * DB接続の解放は読込元が担当する。
     */
    void recoverDisplay(const ENUM_M5_OBSERVATION_RECOVERY fromReason, const string fromError = "") {
        switch (fromReason) {
            case M5_OBSERVATION_WAIT_RANGE:
                this.clearDisplay(M5ObservationDisplayStatus::loadingRange());
                break;
            case M5_OBSERVATION_WAIT_PREVIOUS:
                this.clearDisplay(M5ObservationDisplayStatus::waitingIncremental());
                break;
            case M5_OBSERVATION_WAIT_DATABASE:
                this.clearDisplay(M5ObservationDisplayStatus::readFailed(fromError));
                break;
            case M5_OBSERVATION_WAIT_CHART:
                this.clearDisplay(M5ObservationDisplayStatus::waitingChart());
                this.readState.resetRange();
                break;
            case M5_OBSERVATION_WAIT_DISPLAY:
                this.clearDisplay(M5ObservationDisplayStatus::waitingDisplay());
                this.readState.resetRange();
                break;
        }
    }

    /**
     * 更新に成功した読込位置を確定し、更新範囲に合わせて保存パネルと通貨強弱を反映する。
     */
    void completeObservationUpdate(const M5ObservationReadSource &fromSource, const M5ObservationRefresh &fromRefresh,
            const bool fromUpdateInPlace) {
        if (fromRefresh.reuseRange.isAvailable()) {
            this.applyObservationCorrections(fromSource, fromRefresh);
        }

        this.readState.acceptSnapshot(fromRefresh.selectedRunId, fromRefresh.dataVersion, fromRefresh.maxId,
            fromRefresh.readStartTime, fromRefresh.startTime, fromRefresh.nowTick, fromRefresh.reuseRange.isAvailable());

        this.applyObservationRange(fromRefresh, fromUpdateInPlace);
        this.status = M5ObservationDisplayStatus::build(this.sourceMode, this.readState.getResolvedRunId(),
            this.matchedRecordCount, this.supplementedRecordCount, this.marketContext.timeFrame, fromRefresh.limited);
    }

    /**
     * 変更された観測に対応するパネルだけを無効化し、通貨強弱に同じ変更範囲を渡す。
     * 観測の再利用時も通貨強弱そのものの更新確認は続ける。
     */
    void applyObservationRange(const M5ObservationRefresh &fromRefresh, const bool fromUpdateInPlace) {
        datetime changedStart = M5ObservationRefreshPolicy::resolveChangedStart(fromRefresh, fromUpdateInPlace);
        bool forceStrength = false;
        if (!fromRefresh.reused) {
            this.drawer.invalidateSavedPanel(changedStart, fromRefresh.endTime);
            forceStrength = fromRefresh.rangeInvalidated || Util::isStrategyTester();
        }

        this.updateStrength(fromRefresh.startTime, fromRefresh.endTime, fromRefresh.knownTime,
            forceStrength, changedStart);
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
        this.savedCorrection.invalidate();
        M5ObservationDataLoader::closeConnections(this.reader, this.correctionMarkers, this.readState);
        this.strengthLoader.reset();
    }

    /**
     * 通貨強弱の表示範囲と直前M5をまとめて読み、観測時刻へ厳密に対応付ける。
     * 失敗時は古いキャッシュを表示せず、波動とは独立した取得状態を残す。
     */
    void updateStrength(const datetime fromStart, const datetime fromEnd, const datetime fromKnownTime,
            const bool fromForce, const datetime fromRecordsChangedStart = 0) {
        this.updateTiming.enter(observationStrength, GetMicrosecondCount());
        this.strengthLoader.update(this.config, this.marketContext.symbolName, this.records,
            fromStart, fromEnd, fromKnownTime, fromForce, fromRecordsChangedStart);
        if (this.drawer != NULL) {
            this.drawer.invalidateSavedPanel(this.strengthLoader.getLastAppliedStartTime(), fromEnd);
        }

        this.updateTiming.enter(observationPrepare, GetMicrosecondCount());
    }

    /**
     * 可視チャート足を上限内のM5枠へ対応付ける。H1は1時間を分断しない。
     * 通常更新は最大15秒再利用し、表示変更・新足・履歴変化では取り直す。
     */
    bool getVisibleRange(const ulong fromNowTick, const datetime fromBarTime, const bool fromForce,
            datetime &fromStart, datetime &fromEnd, bool &fromLimited) {
        this.updateTiming.enter(observationSeries, GetMicrosecondCount());
        int barCount = DrawChartViewCache::barCount(this.marketContext.symbolName, this.marketContext.timeFrame);
        this.updateTiming.enter(observationPrepare, GetMicrosecondCount());
        if (this.visibleRangeCache.tryGet(fromNowTick, fromBarTime, barCount, fromForce,
                fromStart, fromEnd, fromLimited)) {
            return true;
        }

        this.visibleRangeCache.invalidate();
        if (!M5ObservationDisplayRange::getVisibleRange(this.marketContext, fromStart, fromEnd, fromLimited,
                GetPointer(this.updateTiming))) {
            return false;
        }

        this.visibleRangeCache.store(fromNowTick, fromBarTime, barCount, fromStart, fromEnd, fromLimited);

        return true;
    }

    /**
     * 失敗・準備待ちを記録なしと混同せず、古い保存値と選択パネルを消す。
     */
    void clearDisplay(const string fromStatus) {
        if (this.drawer != NULL) {
            this.drawer.invalidateHourRepresentatives();
            this.drawer.invalidateSavedPanel();
        }

        this.readState.invalidate();
        bool changed = this.status != fromStatus || ArraySize(this.records) > 0;
        ArrayFree(this.records);
        this.matchedRecordCount = 0;
        this.supplementedRecordCount = 0;
        this.status = fromStatus;
        if (changed) {
            this.redraw();
        }
    }
};

#endif // MSTNG_INDICATOR_M5_OBSERVATION_DISPLAY_CONTROLLER_MQH
