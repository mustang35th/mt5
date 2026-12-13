#ifndef MSTNG_INDICATOR_M5_OBSERVATION_DISPLAY_CONTROLLER_MQH
#define MSTNG_INDICATOR_M5_OBSERVATION_DISPLAY_CONTROLLER_MQH

#include <Mstng\Common\MarketContext.mqh>
#include <Mstng\Database\Query\M5ObservationCorrectionMarkerReader.mqh>
#include <Mstng\Database\Query\M5ObservationRecordSearch.mqh>
#include <Mstng\Database\Query\ZigZagElliotM5ObservationHistoryData.mqh>
#include <Mstng\Database\Query\ZigZagElliotM5ObservationHistoryReader.mqh>
#include <Mstng\Draw\ChartMouseMoveSubscription.mqh>
#include <Mstng\Draw\DrawChartRedrawBatch.mqh>
#include <Mstng\Draw\DrawZigZagElliotM5Observations.mqh>
#include <Mstng\Draw\M5ObservationMarkerSymbol.mqh>
#include <Mstng\Indicator\ZigZagElliot\M5ObservationDisplayRange.mqh>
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
        this.status = "M5観測：読込待ち";
    }

    /**
     * 表示用接続と自分のオブジェクトを解放する。
     */
    ~M5ObservationDisplayController() {
        this.mouseMoveSubscription.release();
        this.reader.close();
        this.strengthLoader.reset();
        if (this.drawer != NULL) {
            delete this.drawer;
            this.drawer = NULL;
        }
    }

    /**
     * 参照設定を保持する。DBが未作成でも通常の分析を停止させない。
     */
    bool initialize(MarketContext &fromMarketContext, ZigZagElliotConfig &fromConfig) {
        if (!ZigZagElliotConfig::supportsM5ObservationDisplay(fromMarketContext.timeFrame)
                || fromConfig.m5ObservationDisplayFileName == "" || fromConfig.m5ObservationDisplayRunId < 0) {
            return false;
        }

        this.marketContext = fromMarketContext;
        this.visibleRangeCache.invalidate();
        this.config = fromConfig;
        this.sourceMode = ZigZagElliotDisplaySource::resolveMode(this.config.m5ObservationDisplayTesterData);
        this.captureObservationAccount();
        this.readState.setRunId(this.config.m5ObservationDisplayRunId);
        string prefix = "ZzeM5Obs-" + IntegerToString((long)GetMicrosecondCount()) + "-";
        this.drawer = new DrawZigZagElliotM5Observations(0, prefix);
        if (this.drawer != NULL) {
            this.mouseMoveSubscription.acquire(ChartID());
        }

        return this.drawer != NULL;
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

        M5ObservationHistoryRecord saved[];
        string error = "";
        if (!this.readObservations(refresh, saved, error)) {
            this.clearDisplay("M5観測：読取失敗 " + error);
            return;
        }

        if (refresh.reused) {
            this.updateStrength(refresh.startTime, refresh.endTime, refresh.knownTime, false, refresh.endTime);
        } else if (!this.applyObservations(refresh, saved)) {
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
            this.drawer.draw(this.records, this.status, this.marketContext.digits, this.updateTiming.getDrawTiming());
            DrawChartRedrawBatch::request(0);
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
     * 通常チャートでTESTERの履歴を見る場合も、選択した観測と同じモードを参照する。
     */
    string getCorrectionFile() {
        if (ZigZagElliotDisplaySource::isTesterMode(this.sourceMode)) {
            return this.config.correctionHistoryDatabaseFileName;
        }

        return this.config.m5ObservationCorrectionLiveFileName;
    }

    /**
     * 選択時刻を二分探索し、補正DBへの照会を表示中の一件に限定する。
     */
    void updateSavedCorrection() {
        if (this.panel == NULL || !this.panel.isSavedMode() || this.panel.getSavedAlertId() > 0) {
            return;
        }

        int first = M5ObservationRecordSearch::findRecordIndex(this.records, this.panel.getSavedTime());
        if (first < 0) {
            return;
        }

        this.savedCorrection.update(this.records[first], this.marketContext.symbolName,
            this.config.m5ObservationDisplayFileName, this.config.m5ObservationDisplayUseCommonFolder,
            this.getCorrectionFile(), ZigZagElliotDisplaySource::isTesterMode(this.sourceMode),
            this.reader, this.panel);
    }

    /** 表示操作・足・履歴本数が変わらない間の可視範囲。 */
    M5ObservationVisibleRangeCache visibleRangeCache;

    /** 保存観測更新1回の区間別所要時間。 */
    M5ObservationUpdateTiming updateTiming;

    /** 表示対象の銘柄とチャート時間足。 */
    MarketContext marketContext;

    /** 起動時に固定する表示設定。 */
    ZigZagElliotConfig config;

    /** 読み取り専用の観測DB接続。 */
    ZigZagElliotM5ObservationHistoryReader reader;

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
     * 表示範囲と更新時刻を確認する。差分開始位置は前回の範囲を上書きする前に決める。
     *
     * @return 今回DBの更新確認へ進む場合はtrue。
     */
    bool prepareObservationRead(const bool fromViewChanged, M5ObservationRefresh &fromRefresh) {
        ulong nowTick = GetTickCount64();
        this.updateTiming.enter(observationSeries, GetMicrosecondCount());
        datetime chartBarTime = iTime(this.marketContext.symbolName, this.marketContext.timeFrame, 0);
        this.updateTiming.enter(observationPrepare, GetMicrosecondCount());
        datetime knownTime = TimeCurrent();
        bool clockRewound = this.readState.getLastKnownTime() > knownTime;
        bool barChanged = this.readState.getLastChartBarTime() != chartBarTime;
        if (!M5ObservationRefreshPolicy::shouldCheckVisibleRange(this.readState,
                nowTick, fromViewChanged, barChanged, clockRewound)) {
            return false;
        }

        fromRefresh.nowTick = nowTick;
        fromRefresh.knownTime = knownTime;
        fromRefresh.barChanged = barChanged;
        if (!this.prepareObservationRange(fromRefresh, chartBarTime, fromViewChanged || clockRewound)) {
            return false;
        }

        bool rangeChanged = fromRefresh.startTime != this.readState.getLoadedStart()
            || fromRefresh.endTime != this.readState.getLoadedEnd();
        bool sourceChanged = this.hasObservationSourceChanged();
        if (sourceChanged || clockRewound) {
            this.resetSource();
        }

        if (!this.shouldReadObservations(fromRefresh, fromViewChanged, rangeChanged, sourceChanged, clockRewound)) {
            return false;
        }

        // 前回範囲を参照して差分開始を確定してから、今回の試行を記録する。
        fromRefresh.rangeInvalidated = rangeChanged || sourceChanged || clockRewound;
        fromRefresh.incrementalStart = M5ObservationRefreshPolicy::getIncrementalStart(this.readState,
            fromRefresh, sourceChanged || clockRewound, fromViewChanged, ArraySize(this.records));
        this.readState.beginAttempt(nowTick, chartBarTime, knownTime, fromRefresh.startTime, fromRefresh.endTime);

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
            this.clearDisplay("M5観測：チャート履歴の準備待ち");
            this.readState.resetRange();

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
     * 更新不要時の再描画と連続スクロール時の延期を処理し、読込を続ける場合だけtrueを返す。
     */
    bool shouldReadObservations(const M5ObservationRefresh &fromRefresh, const bool fromViewChanged,
            const bool fromRangeChanged, const bool fromSourceChanged, const bool fromClockRewound) {
        bool refresh = M5ObservationRefreshPolicy::shouldRefreshObservations(this.readState,
            fromRefresh.nowTick, fromViewChanged, fromRangeChanged, fromSourceChanged,
            fromClockRewound, fromRefresh.barChanged);
        if (!refresh) {
            if (fromViewChanged || (!fromRangeChanged && this.drawer.checkMarkerObjects())) {
                this.redraw();
            }

            return false;
        }

        // 連続スクロール中のクエリを間引き、別範囲の保存値を残さない。
        if (M5ObservationRefreshPolicy::shouldDeferObservationRead(this.readState,
                fromRefresh.nowTick, fromRefresh.barChanged, fromSourceChanged, fromClockRewound)) {
            if (fromRangeChanged || fromSourceChanged) {
                this.clearDisplay("M5観測：表示範囲を読込中");
            }

            return false;
        }

        return true;
    }

    /**
     * DB更新番号を確認し、再利用できない場合だけ通常観測と対応する補正状態を読む。
     * 読込中のコミットを次回検出するため、取得前の更新番号を保持する。
     *
     * @return 既存配列を再利用できる場合と読込成功時はtrue。失敗時は接続を閉じる。
     */
    bool readObservations(M5ObservationRefresh &fromRefresh, M5ObservationHistoryRecord &fromSaved[],
            string &fromError) {
        this.updateTiming.enter(observationDatabase, GetMicrosecondCount());
        if (!this.readState.getConnected()) {
            this.readState.invalidate();
            this.readState.setConnected(this.reader.open(this.config.m5ObservationDisplayFileName,
                this.config.m5ObservationDisplayUseCommonFolder, fromError));
        }

        fromRefresh.dataVersion = this.reader.getDataVersion();
        this.updateTiming.enter(observationPrepare, GetMicrosecondCount());
        fromRefresh.reused = M5ObservationRefreshPolicy::canReuseObservations(this.readState, fromRefresh);
        if (fromRefresh.reused) {
            this.updateTiming.setPath("cache");

            return true;
        }

        datetime incrementalStart = M5ObservationRefreshPolicy::resolveReadStart(this.readState, fromRefresh);

        fromRefresh.selectedRunId = this.readState.getResolvedRunId();
        this.updateTiming.setPath("read-failed");
        this.updateTiming.enter(observationDatabase, GetMicrosecondCount());
        if (!this.readState.getConnected() || !this.reader.selectRecords(this.marketContext.symbolName,
                this.sourceMode, this.sourceServer, this.config.m5ObservationDisplayRunId,
                fromRefresh.startTime, fromRefresh.endTime, fromRefresh.knownTime,
                fromRefresh.selectedRunId, fromSaved, fromError,
                this.readState.getResolvedRunId(), incrementalStart, this.readState.getObservationMaxId())) {
            this.updateTiming.enter(observationPrepare, GetMicrosecondCount());
            this.reader.close();
            this.readState.setConnected(false);

            return false;
        }

        M5ObservationCorrectionMarkerReader::apply(fromSaved, this.getCorrectionFile(),
            this.config.m5ObservationDisplayFileName, this.config.m5ObservationDisplayUseCommonFolder,
            this.sourceMode, this.marketContext.symbolName);
        this.updateTiming.enter(observationRecords, GetMicrosecondCount());
        fromRefresh.readStartTime = this.reader.getLastReadStartTime();
        fromRefresh.maxId = this.reader.getLastReadMaxId();
        this.updateTiming.setPath("full");
        if (fromRefresh.readStartTime > fromRefresh.startTime) {
            this.updateTiming.setPath("incremental");
        }

        return true;
    }

    /**
     * 読み取った観測を表示足へ統合し、成功後にだけ差分情報を確定して通貨強弱を反映する。
     * 表示足や配列の準備に失敗した場合は古い表示を消して次回の再取得に備える。
     */
    bool applyObservations(const M5ObservationRefresh &fromRefresh, const M5ObservationHistoryRecord &fromSaved[]) {
        this.drawer.invalidateHourRepresentatives();
        long previousRunId = this.readState.getResolvedRunId();
        this.readState.setRunId(fromRefresh.selectedRunId);
        datetime barTimes[];
        if (!this.prepareDisplayBarTimes(fromRefresh, barTimes)) {
            return false;
        }

        bool updateInPlace = this.canUpdateRecordsInPlace(fromRefresh, previousRunId, barTimes);
        ENUM_M5_OBSERVATION_UPDATE_RESULT updateResult = M5ObservationRecordUpdater::update(
            this.records, barTimes, fromSaved, fromRefresh.readStartTime, fromRefresh.startTime,
            fromRefresh.selectedRunId, updateInPlace, this.matchedRecordCount, this.supplementedRecordCount);
        this.updateTiming.enter(observationPrepare, GetMicrosecondCount());
        if (updateResult != M5_OBSERVATION_UPDATE_OK) {
            this.handleRecordUpdateFailure(updateResult);

            return false;
        }

        this.completeObservationUpdate(fromRefresh, updateInPlace);

        return true;
    }

    /**
     * 表示足を取得する。履歴不足時は次のイベントで同じ範囲を再取得できるようにする。
     */
    bool prepareDisplayBarTimes(const M5ObservationRefresh &fromRefresh, datetime &fromBarTimes[]) {
        int count = this.copyDisplayBarTimes(fromRefresh.startTime, fromRefresh.endTime,
            fromRefresh.knownTime, fromBarTimes);
        if (count <= 0 || count > M5_OBSERVATION_MAX_SLOTS) {
            this.handleRecordUpdateFailure(M5_OBSERVATION_UPDATE_RECORDS_FAILED);

            return false;
        }

        return true;
    }

    /**
     * 同じRunで表示足の並びが変わらない差分読込だけ、既存配列を直接更新できる。
     */
    bool canUpdateRecordsInPlace(const M5ObservationRefresh &fromRefresh, const long fromPreviousRunId,
            const datetime &fromBarTimes[]) {
        return fromRefresh.readStartTime > fromRefresh.startTime && !fromRefresh.rangeInvalidated
            && fromPreviousRunId == fromRefresh.selectedRunId && this.hasSameRecordTimes(fromBarTimes);
    }

    /**
     * 前回配列の退避失敗では読込範囲を維持し、表示足・表示配列の準備失敗では再取得する。
     */
    void handleRecordUpdateFailure(const ENUM_M5_OBSERVATION_UPDATE_RESULT fromResult) {
        if (fromResult == M5_OBSERVATION_UPDATE_PREVIOUS_FAILED) {
            this.clearDisplay("M5観測：差分表示の準備待ち");

            return;
        }

        this.clearDisplay("M5観測：表示用チャート履歴の準備待ち");
        this.readState.resetRange();
    }

    /**
     * 更新に成功した読込位置を確定し、更新範囲に合わせて保存パネルと通貨強弱を反映する。
     */
    void completeObservationUpdate(const M5ObservationRefresh &fromRefresh, const bool fromUpdateInPlace) {
        this.readState.accept(fromRefresh.dataVersion, fromRefresh.maxId, fromRefresh.readStartTime,
            fromRefresh.startTime, fromRefresh.nowTick);

        datetime strengthApplyStart = fromRefresh.startTime;
        if (fromUpdateInPlace) {
            strengthApplyStart = fromRefresh.readStartTime;
        }

        this.drawer.invalidateSavedPanel(strengthApplyStart, fromRefresh.endTime);
        this.updateStrength(fromRefresh.startTime, fromRefresh.endTime, fromRefresh.knownTime,
            fromRefresh.rangeInvalidated || Util::isStrategyTester(), strengthApplyStart);
        this.status = this.buildObservationStatus(fromRefresh.limited);
    }

    /**
     * 保存Run・件数・表示足と範囲制限から、読込完了時の状態文を組み立てる。
     */
    string buildObservationStatus(const bool fromLimited) {
        string result = "M5保存 " + this.sourceMode + " Run " + IntegerToString(this.readState.getResolvedRunId())
            + " / " + IntegerToString(this.matchedRecordCount) + "件（補完" + IntegerToString(this.supplementedRecordCount)
            + "件） " + M5ObservationMarkerSymbol::legend();
        if (this.readState.getResolvedRunId() <= 0) {
            result = "M5観測：銘柄・サーバー・モードが一致する記録なし";
        }
        if (this.marketContext.timeFrame == PERIOD_H1) {
            result += " / H1内の最後の保存観測を表示";
        }
        if (fromLimited) {
            result += "（表示範囲の新しいM5時刻" + IntegerToString(M5_OBSERVATION_MAX_SLOTS) + "枠まで）";
        }

        return result;
    }

    /**
     * 参照元変更・時刻巻戻り時に接続と通貨強弱を破棄し、設定Runから読み直す。
     */
    void resetSource() {
        this.savedCorrection.invalidate();
        this.reader.close();
        this.strengthLoader.reset();
        this.readState.setConnected(false);
        this.readState.setRunId(this.config.m5ObservationDisplayRunId);

        this.captureObservationAccount();
    }

    /**
     * 表示時刻が全件一致する場合だけ、既存配列の同じ位置を更新できる。
     * 件数・両端が同じでも履歴補完で途中の足が変わった場合は再構築する。
     */
    bool hasSameRecordTimes(const datetime &fromTimes[]) {
        return M5ObservationRecordUpdater::hasSameRecordTimes(this.records, fromTimes);
    }

    /**
     * 時刻昇順の表示足から、差分開始時刻以上の最初の添字を求める。
     * 対象がなければ配列件数を返す。
     */
    int findRecordStartIndex(const datetime &fromTimes[], const datetime fromStart) {
        return M5ObservationRecordUpdater::findRecordStartIndex(fromTimes, fromStart);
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
     * H1ではH1価格系列からM5枠を作る。始値テストでも下位足を参照しない。
     * 記録なしの枠も保持するが、既知時刻より後の枠は作らない。
     */
    int copyDisplayBarTimes(const datetime fromStart, const datetime fromEnd,
            const datetime fromKnownTime, datetime &fromTimes[]) {
        return M5ObservationDisplayRange::copyDisplayBarTimes(this.marketContext, fromStart, fromEnd, fromKnownTime, fromTimes);
    }

    /**
     * 可視チャート足を上限内のM5枠へ対応付ける。H1は1時間を分断しない。
     * 通常更新は最大15秒再利用し、表示変更・新足・履歴変化では取り直す。
     */
    bool getVisibleRange(const ulong fromNowTick, const datetime fromBarTime, const bool fromForce,
            datetime &fromStart, datetime &fromEnd, bool &fromLimited) {
        this.updateTiming.enter(observationSeries, GetMicrosecondCount());
        int barCount = Bars(this.marketContext.symbolName, this.marketContext.timeFrame);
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
