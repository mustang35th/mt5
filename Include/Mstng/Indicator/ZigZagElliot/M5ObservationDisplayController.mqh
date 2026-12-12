#ifndef MSTNG_INDICATOR_M5_OBSERVATION_DISPLAY_CONTROLLER_MQH
#define MSTNG_INDICATOR_M5_OBSERVATION_DISPLAY_CONTROLLER_MQH

#include <Mstng\Common\MarketContext.mqh>
#include <Mstng\Database\Query\M5ObservationCorrectionMarkerReader.mqh>
#include <Mstng\Database\Query\M5ObservationRecordSearch.mqh>
#include <Mstng\Database\Query\ZigZagElliotM5ObservationHistoryReader.mqh>
#include <Mstng\Draw\ChartMouseMoveSubscription.mqh>
#include <Mstng\Draw\DrawChartRedrawBatch.mqh>
#include <Mstng\Draw\DrawZigZagElliotM5Observations.mqh>
#include <Mstng\Indicator\ZigZagElliot\AuxiliaryUpdateSchedule.mqh>
#include <Mstng\Indicator\ZigZagElliot\M5ObservationDisplayRange.mqh>
#include <Mstng\Indicator\ZigZagElliot\M5ObservationReadState.mqh>
#include <Mstng\Indicator\ZigZagElliot\M5ObservationRecordUpdater.mqh>
#include <Mstng\Indicator\ZigZagElliot\M5ObservationSavedCorrection.mqh>
#include <Mstng\Indicator\ZigZagElliot\M5ObservationStrengthLoader.mqh>
#include <Mstng\Indicator\ZigZagElliot\M5ObservationUpdateTiming.mqh>
#include <Mstng\Indicator\ZigZagElliot\M5ObservationVisibleRangeCache.mqh>
#include <Mstng\Indicator\ZigZagElliot\ZigZagElliotConfig.mqh>
#include <Mstng\Util\Util.mqh>

/**
 * 1回の保存M5観測更新で、読込条件と表示反映前の取得結果を受け渡す。
 * 前回までの確定値はM5ObservationReadStateで管理する。
 */
struct M5ObservationRefresh {
    /** 更新開始時の端末稼働時間。 */
    ulong nowTick;

    /** 表示可能な観測の上限となるサーバー時刻。 */
    datetime knownTime;

    /** 表示範囲の開始時刻。 */
    datetime startTime;

    /** 表示範囲の終了時刻（含まない）。 */
    datetime endTime;

    /** 表示枠を上限までに制限した場合true。 */
    bool limited;

    /** 表示範囲・参照元の変更または時刻巻戻りがあった場合true。 */
    bool rangeInvalidated;

    /** チャートの現在足が変わった場合true。 */
    bool barChanged;

    /** 差分読込の開始候補。全体取得は0。 */
    datetime incrementalStart;

    /** 読込開始前に確認した更新番号。 */
    long dataVersion;

    /** DB再読込を省略して既存の表示配列を使う場合true。 */
    bool reused;

    /** 通常観測の読込で決定したRun。 */
    long selectedRunId;

    /** 過去分の追加も考慮した実際の読込開始時刻。 */
    datetime readStartTime;

    /** 今回読み取った観測のID上限。 */
    long maxId;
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
        if ((fromMarketContext.timeFrame != PERIOD_M1 && fromMarketContext.timeFrame != PERIOD_M5
                    && fromMarketContext.timeFrame != PERIOD_H1)
                || fromConfig.m5ObservationDisplayFileName == "" || fromConfig.m5ObservationDisplayRunId < 0) {
            return false;
        }

        this.marketContext = fromMarketContext;
        this.visibleRangeCache.invalidate();
        this.config = fromConfig;
        this.sourceMode = "LIVE";
        if (Util::isStrategyTester() || this.config.m5ObservationDisplayTesterData) {
            this.sourceMode = "TESTER";
        }

        this.sourceServer = AccountInfoString(ACCOUNT_SERVER);
        this.sourceLogin = AccountInfoInteger(ACCOUNT_LOGIN);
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
     * 最大2000本、未変更なら再利用し、通常更新は末尾・追加IDの区間だけ取得する。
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
        if (this.sourceMode == "TESTER") {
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
            this.getCorrectionFile(), this.sourceMode == "TESTER", this.reader, this.panel);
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
        if (!this.shouldCheckVisibleRange(nowTick, fromViewChanged, barChanged, clockRewound)) {
            return false;
        }

        this.readState.markChecked(nowTick);
        this.updateTiming.setPath("range");
        this.updateTiming.enter(observationMouseSubscription, GetMicrosecondCount());
        this.mouseMoveSubscription.acquire(ChartID());
        this.updateTiming.enter(observationPrepare, GetMicrosecondCount());
        datetime startTime = 0;
        datetime endTime = 0;
        bool limited = false;
        if (knownTime <= 0 || !this.getVisibleRange(nowTick, chartBarTime,
                fromViewChanged || clockRewound || Util::isStrategyTester(), startTime, endTime, limited)) {
            this.clearDisplay("M5観測：チャート履歴の準備待ち");
            this.readState.resetRange();
            return false;
        }

        bool rangeChanged = startTime != this.readState.getLoadedStart() || endTime != this.readState.getLoadedEnd();
        bool sourceChanged = this.sourceServer != AccountInfoString(ACCOUNT_SERVER)
            || this.sourceLogin != AccountInfoInteger(ACCOUNT_LOGIN);
        if (sourceChanged || clockRewound) {
            this.resetSource();
        }

        bool refresh = this.shouldRefreshObservations(nowTick, fromViewChanged, rangeChanged,
            sourceChanged, clockRewound, barChanged);
        if (!refresh) {
            if (fromViewChanged || (!rangeChanged && this.drawer.checkMarkerObjects())) {
                this.redraw();
            }

            return false;
        }

        // 連続スクロール中のクエリを間引き、別範囲の保存値を残さない。
        if (this.shouldDeferObservationRead(nowTick, barChanged, sourceChanged, clockRewound)) {
            if (rangeChanged || sourceChanged) {
                this.clearDisplay("M5観測：表示範囲を読込中");
            }

            return false;
        }

        fromRefresh.nowTick = nowTick;
        fromRefresh.knownTime = knownTime;
        fromRefresh.startTime = startTime;
        fromRefresh.endTime = endTime;
        fromRefresh.limited = limited;
        fromRefresh.rangeInvalidated = rangeChanged || sourceChanged || clockRewound;
        fromRefresh.barChanged = barChanged;
        fromRefresh.incrementalStart = this.getIncrementalStart(nowTick, startTime, endTime,
            sourceChanged || clockRewound || (fromViewChanged && rangeChanged));
        this.readState.beginAttempt(nowTick, chartBarTime, knownTime, startTime, endTime);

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
        fromRefresh.reused = this.canReuseObservations(fromRefresh.nowTick, fromRefresh.dataVersion,
            fromRefresh.rangeInvalidated || fromRefresh.barChanged);
        if (fromRefresh.reused) {
            this.updateTiming.setPath("cache");

            return true;
        }

        datetime incrementalStart = fromRefresh.incrementalStart;
        if (fromRefresh.dataVersion <= 0 || this.readState.getObservationDataVersion() <= 0) {
            incrementalStart = 0;
        }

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
        int count = this.copyDisplayBarTimes(fromRefresh.startTime, fromRefresh.endTime, fromRefresh.knownTime, barTimes);
        if (count <= 0 || count > 2000) {
            this.clearDisplay("M5観測：表示用チャート履歴の準備待ち");
            // コピー準備後は次のイベントで再読込できるようにする。
            this.readState.resetRange();

            return false;
        }

        // 同じ足の並びでは、差分より前の重いレコードをコピー・初期化しない。
        bool updateInPlace = fromRefresh.readStartTime > fromRefresh.startTime && !fromRefresh.rangeInvalidated
            && previousRunId == fromRefresh.selectedRunId && this.hasSameRecordTimes(barTimes);
        ENUM_M5_OBSERVATION_UPDATE_RESULT updateResult = M5ObservationRecordUpdater::update(
            this.records, barTimes, fromSaved, fromRefresh.readStartTime, fromRefresh.startTime,
            fromRefresh.selectedRunId, updateInPlace, this.matchedRecordCount, this.supplementedRecordCount);
        this.updateTiming.enter(observationPrepare, GetMicrosecondCount());
        if (updateResult == M5_OBSERVATION_UPDATE_PREVIOUS_FAILED) {
            this.clearDisplay("M5観測：差分表示の準備待ち");

            return false;
        }
        if (updateResult == M5_OBSERVATION_UPDATE_RECORDS_FAILED) {
            this.clearDisplay("M5観測：表示用チャート履歴の準備待ち");
            this.readState.resetRange();

            return false;
        }

        this.readState.accept(fromRefresh.dataVersion, fromRefresh.maxId, fromRefresh.readStartTime,
            fromRefresh.startTime, fromRefresh.nowTick);

        datetime strengthApplyStart = fromRefresh.startTime;
        if (updateInPlace) {
            strengthApplyStart = fromRefresh.readStartTime;
        }

        this.drawer.invalidateSavedPanel(strengthApplyStart, fromRefresh.endTime);
        this.updateStrength(fromRefresh.startTime, fromRefresh.endTime, fromRefresh.knownTime,
            fromRefresh.rangeInvalidated || Util::isStrategyTester(), strengthApplyStart);
        this.status = this.buildObservationStatus(fromRefresh.limited);

        return true;
    }

    /**
     * 保存Run・件数・表示足と範囲制限から、読込完了時の状態文を組み立てる。
     */
    string buildObservationStatus(const bool fromLimited) {
        string result = "M5保存 " + this.sourceMode + " Run " + IntegerToString(this.readState.getResolvedRunId())
            + " / " + IntegerToString(this.matchedRecordCount) + "件（補完" + IntegerToString(this.supplementedRecordCount)
            + "件） ◆補正・×分析失敗・●対象Run・○過去Run・?記録なし";
        if (this.readState.getResolvedRunId() <= 0) {
            result = "M5観測：銘柄・サーバー・モードが一致する記録なし";
        }
        if (this.marketContext.timeFrame == PERIOD_H1) {
            result += " / H1内の最後の保存観測を表示";
        }
        if (fromLimited) {
            result += "（表示範囲の新しいM5時刻2000枠まで）";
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

        this.sourceServer = AccountInfoString(ACCOUNT_SERVER);
        this.sourceLogin = AccountInfoInteger(ACCOUNT_LOGIN);
    }

    /**
     * 可視範囲の確認は1秒間隔とし、表示操作・時刻巻戻り・テスター新足は即時確認する。
     */
    bool shouldCheckVisibleRange(const ulong fromNowTick, const bool fromViewChanged,
            const bool fromBarChanged, const bool fromClockRewound) {
        return !(!fromViewChanged && (!fromBarChanged || !Util::isStrategyTester())
            && !fromClockRewound && this.readState.getLastCheckTick() > 0
            && fromNowTick - this.readState.getLastCheckTick() < 1000);
    }

    /**
     * 初回・参照元変更・巻戻り・操作による範囲変更、または分散15秒周期で更新する。
     * テスターは範囲または表示足が変わった場合にも更新する。
     */
    bool shouldRefreshObservations(const ulong fromNowTick, const bool fromViewChanged,
            const bool fromRangeChanged, const bool fromSourceChanged,
            const bool fromClockRewound, const bool fromBarChanged) {
        bool tester = Util::isStrategyTester();

        return (fromRangeChanged && (fromViewChanged || tester))
            || fromSourceChanged || fromClockRewound || this.readState.getLastAttemptTick() == 0
            || AuxiliaryUpdateSchedule::isDue(fromNowTick, this.readState.getLastAttemptTick(), 15000, ChartID(), 1, tester)
            || (tester && fromBarChanged);
    }

    /**
     * 足・参照元・時刻が変わらない連続スクロールでは、前回読込から250ms待つ。
     */
    bool shouldDeferObservationRead(const ulong fromNowTick, const bool fromBarChanged,
            const bool fromSourceChanged, const bool fromClockRewound) {
        return !fromBarChanged && !fromSourceChanged && !fromClockRewound
            && this.readState.getLastAttemptTick() > 0
            && fromNowTick - this.readState.getLastAttemptTick() < 250;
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
     * 同じ範囲または重なる前進範囲で、末尾M5と直前M5を再取得する。
     * スクロール・巻戻し・再接続・60秒経過・テスターでは全体取得へ戻す。
     */
    datetime getIncrementalStart(const ulong fromNowTick, const datetime fromStart,
            const datetime fromEnd, const bool fromInvalidated) {
        return this.readState.getIncrementalStart(fromNowTick, fromStart, fromEnd, fromInvalidated,
            Util::isStrategyTester(), ArraySize(this.records));
    }

    /**
     * 同じ表示範囲・接続・更新番号の観測だけを、全範囲再照合まで再利用する。
     */
    bool canReuseObservations(const ulong fromNowTick, const long fromDataVersion,
            const bool fromInvalidated) {
        return this.readState.canReuseObservations(fromNowTick, fromDataVersion, fromInvalidated, Util::isStrategyTester());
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
     * 可視チャート足の時刻をM5枠へ対応付け、最大2000枠に制限する。
     * H1は1時間を分断せず最大166時間（1992枠）に制限する。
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
