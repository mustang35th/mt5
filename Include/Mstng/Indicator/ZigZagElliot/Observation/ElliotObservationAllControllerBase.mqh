//+------------------------------------------------------------------+
//|                           ElliotObservationAllControllerBase.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#property copyright "Copyright 2026, MetaQuotes Ltd."
#property link      "https://www.mql5.com"

#ifndef MSTNG_ZZE_OBSERVATION_ALL_CONTROLLER_BASE_MQH
#define MSTNG_ZZE_OBSERVATION_ALL_CONTROLLER_BASE_MQH

#include <Mstng\Common\MarketContext.mqh>
#include <Mstng\Database\ZigZagElliotDatabaseDefaults.mqh>
#include <Mstng\Elliot\Profile\ZigZagElliotObservationProfile.mqh>
#include <Mstng\Indicator\ZigZagElliot\Correction\M5ObservationCorrectionCapture.mqh>
#include <Mstng\Indicator\ZigZagElliot\Correction\M5ObservationCorrectionSettings.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\H1\H1ElliotObservationAllStatus.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\H1\ObservationBarBoundary.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\H1\ObservationCaptureController.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\H1\ObservationControllerLifecycle.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\H1\ObservationCorrectionWriter.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\H1\ObservationCycleController.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\H1\ObservationDatabaseSession.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\H1\ObservationHistoryPreparation.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\H1\ObservationLogFormat.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\H1\ObservationRunBuilder.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\H1\ObservationRunSettings.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\H1\ObservationSnapshotBuilder.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\H1\ObservationSnapshotWriter.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\H1\ObservationStatusBuilder.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\H1\ObservationSymbolProcessor.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\H1\ObservationSymbolState.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\H1\ObservationTesterProgress.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\H1\ObservationTesterSaveGate.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\H1\ObservationYearStore.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\Update\M5ObservationCycleTiming.mqh>
#include <Mstng\Log\Logger.mqh>
#include <Mstng\Util\TimeJapanUtil.mqh>
#include <Mstng\Util\Util.mqh>

/**
 * 全28通貨の固定H1・M5新規足Elliott観測を一括記録するクラス。
 *
 * 起動時固定Profileで観測基準足を切り替える。生成済みSnapshotは
 * 保存先ごとのFIFOへ固定し、同じDB内で古い順に保存する。
 */
class ElliotObservationAllControllerBase {
public:
    /**
     * 収集設定と実行状態を初期化する。
     *
     * @param fromAnchorTimeFrame 固定観測基準足。
     */
    ElliotObservationAllControllerBase(
        const ENUM_TIMEFRAMES fromAnchorTimeFrame
    ) : observationProfile(fromAnchorTimeFrame) {

        this.initialized = false;
        this.executing = false;
        this.testerMode = false;
        this.testerGate.reset();
        this.testerProgress.reset();
        this.firstYear = 0;
        this.retiredDrops = 0;
        this.settings.timerSeconds = 2;
        this.settings.databaseRetrySeconds = 5;
        this.settings.queueCapacity = 672;
        this.writer.clear();
        this.correctionWriter.clear();
        this.lastCorrectionProgressText = "";
        this.lastCorrectionProgressTime = 0;
        this.symbols.currentBatchAnchorBarTime = 0;
        this.lastExecutionMilliseconds = 0;
        this.boundary.reset();
        this.settings.databaseFileName = "";
        this.settings.databaseUseCommonFolder = true;
        this.status.reset();
        this.history.clearStateArrays();
        this.symbols.clearStateArrays();
    }

    /**
     * 保持リソースを解放する。
     */
    ~ElliotObservationAllControllerBase() {
        this.destroy();
    }

    /**
     * 全通貨観測処理を初期化する。
     *
     * DBの一時的な初期化失敗ではインジケータを停止せず、タイマーから
     * 再接続する。入力、対象通貨または分析ハンドルの不正時だけ失敗する。
     *
     * @param fromDatabaseFileName 観測保存先DBファイル名
     * @param fromUseCommonFolder 共通フォルダを使用する場合true
     * @param fromTimerSeconds 基準足の境界確認間隔秒
     * @param fromDatabaseRetrySeconds DB再接続間隔秒
     * @param fromTesterSaveStartTime TESTER観測保存開始サーバー時刻
     * @param fromQueueCapacity 保存待ちSnapshot最大数
     * @param fromCorrectionEnabled M5補正前後を収集する場合true。M5入口では常時true。
     * @param fromCorrectionDatabaseFileName 補正前後の専用DBファイル名
     * @param fromFirstYear LIVEのH1・M5観測を年別化する開始年。0は固定DB。
     * @return 初期化結果
     */
    int initialize(
        const string fromDatabaseFileName,
        const bool fromUseCommonFolder,
        const int fromTimerSeconds,
        const int fromDatabaseRetrySeconds,
        const datetime fromTesterSaveStartTime,
        const int fromQueueCapacity,
        const bool fromCorrectionEnabled = false,
        const string fromCorrectionDatabaseFileName = ZZE_DATABASE_CORRECTION_TEST,
        const int fromFirstYear = 0
    ) {
        this.destroy();
        this.status.reset();
        this.status.anchorTimeFrameText = ObservationLogFormat::getAnchorTimeFrameText(this.observationProfile.isM5());

        if (!this.applySettings(
                fromDatabaseFileName, fromUseCommonFolder, fromTimerSeconds, fromDatabaseRetrySeconds,
                fromTesterSaveStartTime, fromQueueCapacity, fromCorrectionEnabled, fromCorrectionDatabaseFileName
            )) {
            return INIT_PARAMETERS_INCORRECT;
        }

        if (!this.testerMode && fromFirstYear != 0) {
            if (!DatabaseYear::validStart(fromFirstYear)) {
                this.status.message = "年別DBの開始年が不正です";

                return INIT_PARAMETERS_INCORRECT;
            }

            this.firstYear = fromFirstYear;
        }

        MarketContext allContext(
            "ALL",
            this.observationProfile.getAnchorTimeFrame()
        );
        this.logger.setLevel(LOG_INFO);
        this.logger.setMarketContext(allContext);

        if (this.correctionCapture.isEnabled()) {
            string mode = "LIVE";
            if (this.testerMode) {
                mode = "TESTER";
            }

            this.logger.info(__FUNCTION__, StringFormat("M5 correction enabled. mode=%s file=%s doubleCorrection=M5_DOUBLE_V1",
                mode, this.correctionCapture.getFileName()));
        }

        if (!this.lifecycle.prepareResources(
                this.observationProfile, this.symbols, this.history, this.testerGate.getStartTime(),
                this.logger, this.status
            )) {
            this.destroy();

            return INIT_FAILED;
        }

        this.boundary.configure(
            this.observationProfile, this.symbols, this.logger,
            this.testerMode && !this.testerGate.isTesterSaveWindowEnabled()
        );
        this.processor.configure(
            this.observationProfile, this.symbols, this.boundary, this.history, this.cycleTiming, this.logger
        );
        this.snapshotBuilder.configure(
            this.observationProfile, this.symbols, this.cycleTiming, this.lifecycle.getHandleManager(),
            this.correctionCapture, this.logger, this.settings.timerSeconds
        );
        this.database.configure(this.settings, this.observationProfile, this.symbols, this.logger);
        this.capture.configure(this.processor, this.symbols, this.boundary, this.snapshotBuilder, this.writer,
            this.database, this.status, this.settings.queueCapacity, this.observationProfile.isM5());
        ObservationRunBuilder::setDatabaseRun(
            this.database.databaseRun, this.settings, this.observationProfile, this.symbols,
            this.correctionCapture, this.testerMode, this.testerGate.getStartTime()
        );
        this.database.nextDatabaseRetryTime =
            TimeLocal() + this.settings.databaseRetrySeconds;

        if (!this.testerMode && !this.lifecycle.startTimer(this.settings.timerSeconds)) {
            this.logger.error(
                __FUNCTION__,
                StringFormat(
                    "EventSetTimer failed. seconds=%d error=%d",
                    this.settings.timerSeconds,
                    GetLastError()
                )
            );
            this.status.message = "タイマーを開始できません";
            this.destroy();

            return INIT_FAILED;
        }

        this.initialized = true;

        this.execute();
        this.refreshStatus();

        return INIT_SUCCEEDED;
    }

    /**
     * OnCalculateイベントを処理する。
     *
     * LIVEではタイマーだけを使用し、TESTERでは価格更新ごとに境界を確認する。
     *
     * @param fromRatesTotal 全バー数
     * @return 次回計算用の処理済みバー数
     */
    int onCalculate(const int fromRatesTotal) {
        if (this.initialized && this.testerMode) {
            this.execute();
        }

        return fromRatesTotal;
    }

    /**
     * OnTimerイベントで基準足の境界、分析再試行およびDB保存を処理する。
     */
    void onTimer() {
        if (this.initialized && !this.testerMode) {
            this.execute();
        }
    }

    /**
     * 表示用状態への非所有参照を取得する。
     *
     * @return Controller生存中だけ有効な表示用状態
     */
    H1ElliotObservationAllStatus *getStatus() {
        return &(this.status);
    }

    /**
     * DB接続、分析ハンドル、シンボル一覧およびFIFOを解放する。
     */
    void destroy() {
        this.lifecycle.stopTimer();
        if (this.firstYear > 0) {
            this.finishYearStores();
        } else {
            this.flushPendingOnShutdown();
        }

        if (this.observationProfile.isM5() && this.writer.pendingCount() > 0) {
            this.logger.error(__FUNCTION__, StringFormat(
                "Unsaved observation snapshots are discarded on shutdown. count=%d",
                this.writer.pendingCount()
            ));
        }
        this.writer.clear();
        if (this.correctionCapture.isEnabled() && this.firstYear == 0) {
            this.status.correction.queued = this.correctionWriter.pendingCount();
            this.status.correction.dropped = this.correctionWriter.droppedCount();
            this.logger.info(__FUNCTION__, "M5_CORRECTION_QUEUE closed " + this.status.correction.getLogText());
        }

        if (this.correctionWriter.pendingCount() > 0) {
            this.logger.error(__FUNCTION__, StringFormat(
                "Unsaved correction snapshots are discarded on shutdown. count=%d dropped=%d",
                this.correctionWriter.pendingCount(), this.correctionWriter.droppedCount()
            ));
        }

        this.lastCorrectionProgressText = "";
        this.lastCorrectionProgressTime = 0;
        this.correctionWriter.clear();
        this.correctionCapture.close();
        this.database.close();
        this.firstYear = 0;
        this.retiredDrops = 0;
        this.snapshotBuilder.clear();

        this.lifecycle.releaseResources();

        this.initialized = false;
        this.executing = false;
        this.testerMode = false;
        this.testerGate.reset();
        this.testerProgress.reset();
        this.symbols.currentBatchAnchorBarTime = 0;
        this.lastExecutionMilliseconds = 0;
        this.boundary.reset();
        this.history.clearStateArrays();
        this.symbols.clearStateArrays();
        this.status.reset();
    }

    /**
     * M5の状態パネル更新後に巡回時間を確定する。
     */
    void finishM5Cycle(const ulong fromDisplayStart) {
        string message = this.cycleTiming.finish(fromDisplayStart, this.testerMode);
        if (message != "") {
            this.logger.info(__FUNCTION__, message);
        }
    }

private:
    /** LIVEの年別開始年。0は従来の単一DB。 */
    int firstYear;

    /** 年の昇順に保持し、保存済みの旧年は解放する。 */
    CArrayObj yearStores;

    /** 解放済みの保存先で発生した補正破棄数。 */
    int retiredDrops;

    /** 通貨一覧・分析ハンドル・タイマーの管理 */
    ObservationControllerLifecycle lifecycle;

    /** 通貨ごとの観測準備 */
    ObservationSymbolProcessor processor;

    /** 事前分析と保存対象Snapshotの取得制御。 */
    ObservationCaptureController capture;

    /** 観測足の切替と欠損集計 */
    ObservationBarBoundary boundary;

    /** 分析領域の再利用と保存用データの固定。 */
    ObservationSnapshotBuilder snapshotBuilder;

    /** 補正専用の保存待ちと再試行状態。 */
    ObservationCorrectionWriter correctionWriter;

    /** 通常観測のFIFOと保存結果。 */
    ObservationSnapshotWriter writer;

    /** 通常観測用の単一DB接続とWriter排他。 */
    ObservationDatabaseSession database;

    /** テスター保存開始条件と準備間隔。 */
    ObservationTesterSaveGate testerGate;

    /** 観測系列の履歴準備と不足通知。 */
    ObservationHistoryPreparation history;

    /** Runと保存処理で共有する起動設定。 */
    ObservationRunSettings settings;

    /** M5テスターの進捗通知。 */
    ObservationTesterProgress testerProgress;

    /** 観測対象全通貨の状態。 */
    ObservationSymbolState symbols;

    /** M5観測の巡回別計測。 */
    M5ObservationCycleTiming cycleTiming;

    /** M5だけが明示的に利用する共通補正の収集と保存。 */
    M5ObservationCorrectionCapture correctionCapture;

    /** 最後に出力した補正FIFO進捗。 */
    string lastCorrectionProgressText;

    /** 最後の補正FIFO進捗出力時刻。サーバー時刻。 */
    datetime lastCorrectionProgressTime;

    /** インスタンス生成時に固定する観測基準足・保存契約。 */
    ZigZagElliotObservationProfile observationProfile;

    /** 表示用状態。 */
    H1ElliotObservationAllStatus status;

    /** 処理経過およびエラー出力用ロガー。 */
    Logger logger;

    /** 初期化済みの場合true。 */
    bool initialized;

    /** 一括処理中の場合true。 */
    bool executing;

    /** ストラテジーテスターの場合true。 */
    bool testerMode;

    /** 直近一括処理時間。ミリ秒。 */
    int lastExecutionMilliseconds;

    /**
     * 起動設定を検証・反映し、TESTERの保存条件を初期化する。
     */
    bool applySettings(
        const string fromDatabaseFileName,
        const bool fromUseCommonFolder,
        const int fromTimerSeconds,
        const int fromDatabaseRetrySeconds,
        const datetime fromTesterSaveStartTime,
        const int fromQueueCapacity,
        const bool fromCorrectionEnabled,
        const string fromCorrectionDatabaseFileName
    ) {
        if (MQLInfoInteger(MQL_OPTIMIZATION)) {
            this.status.message = "最適化では利用できません";

            return false;
        }

        if (!this.observationProfile.isValid()
                || fromDatabaseFileName == ""
                || fromTimerSeconds <= 0
                || fromTimerSeconds > 60
                || fromDatabaseRetrySeconds <= 0
                || fromDatabaseRetrySeconds > 3600
                || fromTesterSaveStartTime < 0
                || fromQueueCapacity < 28) {
            this.status.message = "入力値が不正です";

            return false;
        }

        if (fromCorrectionEnabled && (!this.observationProfile.isM5()
                || !M5ObservationCorrectionSettings::isSeparate(fromCorrectionDatabaseFileName, fromDatabaseFileName))) {
            this.status.message = "補正収集はM5専用です。観測DBと異なる補正DBを指定してください";

            return false;
        }

        this.correctionCapture.configure(fromCorrectionEnabled, fromCorrectionDatabaseFileName, fromUseCommonFolder);
        this.settings.databaseFileName = fromDatabaseFileName;
        this.settings.databaseUseCommonFolder = fromUseCommonFolder;
        this.settings.timerSeconds = fromTimerSeconds;
        this.settings.databaseRetrySeconds = fromDatabaseRetrySeconds;
        this.settings.queueCapacity = fromQueueCapacity;
        this.testerMode = Util::isStrategyTester();
        this.testerGate.initialize(this.testerMode, fromTesterSaveStartTime);

        if (this.observationProfile.isM5() && this.testerMode
                && PeriodSeconds(_Period) > PeriodSeconds(PERIOD_M5)) {
            this.status.message = "TESTERはM5以下の時間足を指定してください";

            return false;
        }

        return true;
    }

    /**
     * LIVE終了前に、所有権と保存先を再確認した上で固定済みFIFOだけを再試行する。
     * 新しい観測は行わず、進捗停止または時間超過で次の巡回を開始しない。
     */
    void flushPendingOnShutdown() {
        if (!this.initialized || this.executing || this.testerMode || !this.observationProfile.isM5()
                || (this.writer.pendingCount() == 0 && this.correctionWriter.pendingCount() == 0)
                || this.database.competingWriterDetected || this.database.databaseRejected
                || !this.database.ensureExecutionSource() || !this.database.ensureWriterLock()
                || !this.testerGate.isPersistenceAllowed()) {
            return;
        }

        ulong started = GetTickCount64();
        this.database.nextDatabaseRetryTime = 0;
        this.database.tryReconnectDatabaseIfDue();
        this.correctionWriter.allowShutdownRetry();
        while (this.database.databaseReady && GetTickCount64() - started < 1000) {
            int pending = this.writer.pendingCount();
            int corrections = this.correctionWriter.pendingCount();
            if (pending == 0 && corrections == 0) {
                break;
            }

            this.correctionWriter.drainCorrectionQueue(
                this.database, this.cycleTiming, this.settings, this.logger,
                this.status, this.correctionCapture
            );
            if (GetTickCount64() - started >= 1000) {
                break;
            }

            this.writer.drainSnapshotQueue(
                this.database, this.symbols, this.cycleTiming, this.settings,
                this.logger, this.status, this.correctionWriter, true, 28
            );
            if (pending == this.writer.pendingCount() && corrections == this.correctionWriter.pendingCount()) {
                break;
            }
        }
    }

    /**
     * H1・M5共通の巡回を実行する。通常観測を先に保存し、その後に補正を処理する。
     */
    void execute() {
        if (!this.initialized || this.executing) {
            return;
        }

        if (this.firstYear > 0) {
            this.executeYearly();

            return;
        }

        bool isM5 = this.observationProfile.isM5();
        ObservationCycleAction action = ObservationCycleController::prepareCycle(
            this.database, this.testerGate, isM5, this.logger, this.lastExecutionMilliseconds);
        if (action != OBSERVATION_CYCLE_RUN) {
            if (action == OBSERVATION_CYCLE_REPORT) {
                this.reportCycle();
            }

            return;
        }

        if (isM5) {
            this.cycleTiming.begin();
        }

        this.executing = true;
        ulong startTick = GetTickCount64();
        this.processSymbols();
        if (ObservationCycleController::openTesterSaveGate(
                this.testerGate, this.symbols, isM5, this.logger, this.database)) {
            this.processSymbols();
        }

        if (ObservationCycleController::preparePersistence(
                this.database, this.testerGate, this.symbols.currentBatchAnchorBarTime)) {
            this.writer.drainSnapshotQueue(
                this.database, this.symbols, this.cycleTiming, this.settings,
                this.logger, this.status, this.correctionWriter, isM5
            );
            this.correctionWriter.drainCorrectionQueue(
                this.database, this.cycleTiming, this.settings, this.logger,
                this.status, this.correctionCapture
            );
        }

        this.lastExecutionMilliseconds = (int)(GetTickCount64() - startTick);
        this.executing = false;
        this.reportCycle();
    }

    /**
     * 銘柄ごとの基準足開始時刻で収集先を選ぶ。新年の気配がまだ届かない銘柄を先送りしない。
     */
    void captureByYear(const int fromIndex) {
        datetime bar = this.symbols.pendingAnalysisAnchorBarTimes[fromIndex];
        int year = DatabaseYear::resolve(bar, this.firstYear);
        if (year < 0) {
            return;
        }

        ObservationYearStore *store = this.getYearStore(year);
        if (store == NULL || !store.ensureOwner()) {
            this.symbols.setSymbolStatus(fromIndex, "ERR", "年別DBの保存先を準備できません");

            return;
        }

        store.capture.capturePendingObservation(fromIndex);
    }

    /**
     * 同じ年は再接続時も同じRunとFIFOを使用する。
     */
    ObservationYearStore *getYearStore(const int fromYear) {
        int index = 0;
        for (; index < this.yearStores.Total(); index++) {
            ObservationYearStore *existing = this.yearStores.At(index);
            if (existing.year == fromYear) {
                return existing;
            }

            if (existing.year > fromYear) {
                break;
            }
        }

        ObservationYearStore *store = new ObservationYearStore();
        if (store == NULL) {
            return NULL;
        }

        store.initialize(fromYear, this.settings, this.observationProfile, this.symbols,
            this.correctionCapture, this.logger);
        store.capture.configure(this.processor, this.symbols, this.boundary, this.snapshotBuilder, store.writer,
            store.database, this.status, this.settings.queueCapacity, this.observationProfile.isM5());
        if (!this.yearStores.Insert(store, index)) {
            delete store;

            return NULL;
        }

        return store;
    }

    /**
     * 最新年を先に保存してから旧年の再試行を行う。旧年の停止は他の年に波及させない。
     */
    void executeYearly() {
        if (this.database.databaseRejected || !this.database.ensureExecutionSource()
                || !this.testerGate.isPersistenceAllowed()) {
            this.reportCycle();

            return;
        }

        this.executing = true;
        if (this.observationProfile.isM5()) {
            this.cycleTiming.begin();
        }

        ulong started = GetTickCount64();
        this.processSymbols();
        int latest = this.yearStores.Total() - 1;
        for (int i = latest; i >= 0; i--) {
            ObservationYearStore *store = this.yearStores.At(i);
            store.drain(this.symbols, this.cycleTiming, this.logger, this.status, i != latest);
            if (i != latest && store.empty()) {
                this.retiredDrops += store.corrections.droppedCount();
                this.logger.info(__FUNCTION__, StringFormat("%s_OBS_YEAR closed year=%d",
                    this.symbols.anchorTimeFrameText, store.year));
                this.yearStores.Delete(i);
            }
        }

        this.lastExecutionMilliseconds = (int)(GetTickCount64() - started);
        this.executing = false;
        this.reportCycle();
    }

    /**
     * 終了時の最終保存とロック解放を年別に行う。
     */
    void finishYearStores() {
        ulong started = GetTickCount64();
        for (int i = this.yearStores.Total() - 1; i >= 0; i--) {
            ObservationYearStore *store = this.yearStores.At(i);
            store.finish(started, this.symbols, this.cycleTiming, this.logger, this.status);
        }

        this.refreshYearStatus();
        if (this.correctionCapture.isEnabled()) {
            this.logger.info(__FUNCTION__, "M5_CORRECTION_QUEUE closed " + this.status.correction.getLogText());
        }

        this.yearStores.Clear();
    }

    /**
     * 接続・Runは最新年、保存待ちと破棄件数は保持中の全年度を表示する。
     */
    void refreshYearStatus() {
        this.status.correction.dropped = this.retiredDrops;
        int count = this.yearStores.Total();
        if (count == 0) {
            if (this.database.lastDatabaseMessage == "") {
                this.status.message = "初回" + this.symbols.anchorTimeFrameText + "観測待ち";
            }

            return;
        }

        ObservationYearStore *latest = this.yearStores.At(count - 1);
        this.status.isWriterActive = latest.database.isWriterActive() && !this.database.databaseRejected;
        this.status.isDatabaseConnected = latest.database.databaseReady;
        this.status.runId = latest.database.databaseRun.id;
        this.status.message = latest.database.lastDatabaseMessage;
        if (this.database.lastDatabaseMessage != "") {
            this.status.message = this.database.lastDatabaseMessage;
        }

        this.status.queueSize = 0;
        this.status.correction.queued = 0;
        this.status.queueCapacity = count * this.settings.queueCapacity;
        this.status.correction.capacity = this.status.queueCapacity;
        datetime lastSaved = 0;
        for (int i = 0; i < count; i++) {
            ObservationYearStore *store = this.yearStores.At(i);
            this.status.queueSize += store.writer.pendingCount();
            this.status.correction.queued += store.corrections.pendingCount();
            this.status.correction.dropped += store.corrections.droppedCount();
            lastSaved = MathMax(lastSaved, store.writer.lastDatabaseSaveServerTime);
        }

        if (lastSaved > 0) {
            this.status.lastSavedJapanTime = TimeJapanUtil::getJapanTime(lastSaved);
        }

        if (count > 1) {
            this.status.message += " 前年分の保存待ちあり";
        }
    }

    /**
     * 固定された対象銘柄を登録順に一巡する。
     */
    void processSymbols() {
        int total = ArraySize(this.symbols.symbolNames);
        for (int i = 0; i < total; i++) {
            this.processSymbol(i);
        }
    }

    /**
     * 収集停止・待機・巡回終了のいずれでも同じ順で状態と進捗を更新する。
     */
    void reportCycle() {
        this.refreshStatus();
        this.logM5TesterProgress();
    }

    /**
     * M5 TESTERの保存後または収集停止・待機時に、その時点の進捗を出力する。
     *
     * IndicatorのTesterではOnDeinitが呼ばれないため、通常の実行経路で通知する。
     * 初回・状態変化は即時、不変なら1時間間隔。最終出力も終了確定を意味しない。
     */
    void logM5TesterProgress() {
        if (!this.initialized || !this.observationProfile.isM5()
                || !this.testerMode) {
            return;
        }

        this.testerProgress.report(
            this.logger, this.status, this.symbols.currentBatchAnchorBarTime, this.writer.totalSavedCount,
            this.database.competingWriterDetected || this.database.databaseRejected, this.database.databaseRun.sourceServer,
            this.testerGate.isTesterSaveWindowEnabled(), this.testerGate.getStartTime(), this.testerGate.isOpen()
        );
    }

    /**
     * 1通貨の処理判断に応じて事前分析または保存対象の分析を実行する。
     *
     * @param fromIndex 対象通貨インデックス
     */
    void processSymbol(const int fromIndex) {
        ObservationSymbolAction action = this.processor.decideAction(fromIndex, this.testerMode, this.testerGate);
        if (action == OBSERVATION_SYMBOL_PREFLIGHT) {
            this.capture.capturePendingObservation(fromIndex, true);
        } else if (action == OBSERVATION_SYMBOL_CAPTURE) {
            if (this.firstYear > 0) {
                this.captureByYear(fromIndex);

                return;
            }

            this.capture.capturePendingObservation(fromIndex);
        }
    }

    /**
     * 内部状態を描画用Modelへ反映する。
     */
    void refreshStatus() {
        this.status.anchorTimeFrameText = ObservationLogFormat::getAnchorTimeFrameText(this.observationProfile.isM5());
        this.status.isRunning = this.initialized;
        this.status.isWriterActive =
            this.initialized
                && this.database.isWriterActive()
                && this.testerGate.isPersistenceAllowed();
        this.status.isDatabaseConnected = this.database.databaseReady;
        this.status.runId = this.database.databaseRun.id;
        this.status.sourceMode = this.database.databaseRun.sourceMode;
        this.status.currentH1JapanTime = 0;
        this.status.lastSavedJapanTime = 0;

        if (this.symbols.currentBatchAnchorBarTime > 0) {
            this.status.currentH1JapanTime =
                TimeJapanUtil::getJapanTime(
                    this.symbols.currentBatchAnchorBarTime
                );
        }

        if (this.writer.lastDatabaseSaveServerTime > 0) {
            this.status.lastSavedJapanTime =
                TimeJapanUtil::getJapanTime(
                    this.writer.lastDatabaseSaveServerTime
                );
        }
        ObservationStatusBuilder::refreshSymbols(
            this.status, this.symbols, this.history, this.testerGate.isPersistenceAllowed()
        );
        this.status.queueSize = this.writer.pendingCount();
        this.status.queueCapacity = this.settings.queueCapacity;
        this.status.correction.enabled = this.correctionCapture.isEnabled();
        this.status.correction.queued = this.correctionWriter.pendingCount();
        this.status.correction.capacity = this.settings.queueCapacity;
        this.status.correction.dropped = this.correctionWriter.droppedCount();
        if (this.status.correction.queued == 0) {
            this.status.correction.waitReason = "";
        } else if (!this.database.databaseReady) {
            this.status.correction.waitReason = "通常DB待ち";
        }

        this.status.gapCount = this.boundary.getGapCount();
        this.status.elapsedMilliseconds =
            this.lastExecutionMilliseconds;
        this.status.message = this.database.lastDatabaseMessage;

        if (this.firstYear > 0) {
            this.refreshYearStatus();
        }

        this.logCorrectionProgress();
    }

    /**
     * 補正専用進捗をLIVE・TESTER共通で出力する。初回・変化時、無変化は1時間ごと。
     */
    void logCorrectionProgress() {
        if (!this.initialized || !this.status.correction.enabled) {
            return;
        }

        datetime currentTime = TimeCurrent();
        string progress = this.status.correction.getLogText();
        long elapsed = (long)(currentTime - this.lastCorrectionProgressTime);
        if (progress == this.lastCorrectionProgressText && elapsed >= 0 && elapsed < 3600) {
            return;
        }

        this.logger.info(__FUNCTION__, "M5_CORRECTION_QUEUE " + this.database.databaseRun.sourceMode + " " + progress);
        this.lastCorrectionProgressText = progress;
        this.lastCorrectionProgressTime = currentTime;
    }
};

#endif // MSTNG_ZZE_OBSERVATION_ALL_CONTROLLER_BASE_MQH
