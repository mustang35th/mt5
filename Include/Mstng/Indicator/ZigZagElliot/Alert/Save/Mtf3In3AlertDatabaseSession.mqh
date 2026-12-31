//+------------------------------------------------------------------+
//|                                  Mtf3In3AlertDatabaseSession.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_INDICATOR_MTF3_IN3_ALERT_DATABASE_SESSION_MQH
#define MSTNG_INDICATOR_MTF3_IN3_ALERT_DATABASE_SESSION_MQH

#include <Mstng\Common\MarketContext.mqh>
#include <Mstng\Database\Entity\Alert\ZigZagElliotAlertRunEntity.mqh>
#include <Mstng\Database\ZigZagElliotAlertDatabaseContext.mqh>
#include <Mstng\Indicator\ZigZagElliot\Alert\Mtf3In3AlertSignalRestorer.mqh>
#include <Mstng\Indicator\ZigZagElliot\Alert\Save\Mtf3In3AlertRunBuilder.mqh>
#include <Mstng\Indicator\ZigZagElliot\Alert\Save\Mtf3In3AlertSnapshotWriter.mqh>
#include <Mstng\Indicator\ZigZagElliot\Alert\ZigZagElliotJudgmentResult.mqh>
#include <Mstng\Indicator\ZigZagElliot\ZigZagElliotConfig.mqh>
#include <Mstng\Log\Logger.mqh>
#include <Mstng\Util\Util.mqh>

/**
 * 通常版アラートの接続と保存済みRunを一組で管理する。
 * シグナル回数の照合履歴は再接続をまたぐため、呼出元が保持する。
 */
class Mtf3In3AlertDatabaseSession : public CObject {
public:
    /**
     * 未接続の状態で開始する。
     */
    Mtf3In3AlertDatabaseSession() {
        this.year = -1;
        this.databaseContext = NULL;
        this.nextOpenTick = 0;
        ZeroMemory(this.databaseRun);
    }

    /**
     * 初期化途中で終了した場合も接続を解放する。
     */
    ~Mtf3In3AlertDatabaseSession() {
        this.releaseDatabase();
    }

    /**
     * 初回接続前に保存開始日時を設定する。再試行ではこの設定を維持する。
     */
    void initialize(MarketContext &fromMarketContext, const datetime fromSaveStartTime) {
        this.snapshotWriter.initialize(fromMarketContext, fromSaveStartTime);
    }

    /**
     * Run登録まで完了した接続がある場合true。
     */
    bool isReady() const {
        return this.databaseContext != NULL;
    }

    /**
     * DB接続とRun登録を一度だけ行い、失敗時は未接続へ戻す。
     */
    bool open(const ZigZagElliotConfig &fromConfig, const ENUM_TIMEFRAMES fromTimeFrame,
            Logger &fromLogger, const string fromMethod) {
        if (!fromConfig.mtf3In3AlertDatabaseEnabled) {
            return false;
        }

        if (MQLInfoInteger(MQL_OPTIMIZATION)) {
            fromLogger.info(
                fromMethod,
                "ZigZagElliot database is disabled during optimization."
            );

            return false;
        }

        if (this.isReady()) {
            return true;
        }

        if (!this.openContext(fromConfig)) {
            fromLogger.error(fromMethod, "ZigZagElliot database initialization failed");
            this.handleOpenFailure(fromTimeFrame);

            return false;
        }

        if (!this.registerRun(fromConfig, fromTimeFrame)) {
            fromLogger.error(fromMethod, "ZigZagElliot database run save failed");
            this.handleOpenFailure(fromTimeFrame);

            return false;
        }

        this.nextOpenTick = 0;
        this.logReady(fromConfig, fromLogger, fromMethod);

        return true;
    }

    /**
     * 通常チャートで再接続の期限を迎えたら、今回の保存判定前に一度だけ試行する。
     * 接続できなくてもシグナルの表示・通知は継続する。
     */
    void retryLiveOpenIfDue(const ZigZagElliotConfig &fromConfig, const ENUM_TIMEFRAMES fromTimeFrame,
            Logger &fromLogger, const string fromMethod) {
        if (this.nextOpenTick == 0 || GetTickCount64() < this.nextOpenTick) {
            return;
        }

        this.open(fromConfig, fromTimeFrame, fromLogger, fromMethod);
    }

    /**
     * アラート成立の有無にかかわらず、分析した足の保存期間を確認する。
     */
    bool isSaveAllowed(ElliotAll *fromElliotAll, const bool fromEnabled) {
        return this.snapshotWriter.isSaveAllowed(fromElliotAll, fromEnabled, this.isReady());
    }

    /**
     * 登録済みRunと同じ接続でアラートを保存する。
     */
    void save(ElliotAll *fromElliotAll, ZigZagElliotJudgmentResult &fromJudgment,
            ZigZagElliotTesterProgress *fromProgress) {
        if (!this.isReady()) {
            return;
        }

        this.snapshotWriter.save(fromElliotAll, fromJudgment,
            fromElliotAll.h1RangeWarning, this.databaseRun, this.databaseContext, fromProgress);
    }

    /**
     * 接続とRunの登録が有効な間に、保存に失敗した通常版アラートを再試行する。
     */
    void retryPendingSnapshotIfDue(ZigZagElliotTesterProgress *fromProgress) {
        if (this.isReady()) {
            this.snapshotWriter.retryPendingSnapshotIfDue(this.databaseRun, this.databaseContext, fromProgress);
        }
    }

    /**
     * 通常チャートのM5・H1で初回の起点・方向だけを照合する。
     * 未接続で照合が必要なときだけRunを開き直し、失敗したら今回の判定を延期する。
     * @return 対象外・照合済み・復元成功で判定を続行できる場合true。
     */
    bool restoreIfRequired(const ZigZagElliotConfig &fromConfig, const MarketContext &fromMarketContext,
            Mtf3In3AlertSignalRestorer &fromRestorer, SignalCount *fromSignalCount,
            const datetime fromReferenceTime, const bool fromIsBuy, Logger &fromLogger, const string fromMethod) {
        if (!supportsSignalRestore(fromConfig, fromMarketContext.timeFrame)) {
            return true;
        }

        // 接続済みならrestore内で一度だけ確認する。未接続時は不要な再接続を避ける。
        if (!this.isReady()) {
            ENUM_ALERT_RESTORE_ACTION action =
                fromRestorer.getRestoreAction(fromSignalCount, fromReferenceTime, fromIsBuy);
            if (action != ALERT_RESTORE_LOOKUP) {
                return action == ALERT_RESTORE_CHECKED;
            }

            if (!this.open(fromConfig, fromMarketContext.timeFrame, fromLogger, fromMethod)) {
                fromLogger.error(fromMethod, "signal history unavailable; alert judgment deferred");

                return false;
            }
        }

        return this.restore(fromRestorer, fromMarketContext, fromSignalCount,
            fromReferenceTime, fromIsBuy, fromLogger);
    }

    /**
     * 接続に対応するRunの口座情報で保存済みの回数を照合する。
     */
    bool restore(Mtf3In3AlertSignalRestorer &fromRestorer, const MarketContext &fromMarketContext,
            SignalCount *fromSignalCount, const datetime fromReferenceTime, const bool fromIsBuy, Logger &fromLogger) {
        if (!this.isReady()) {
            return false;
        }

        return fromRestorer.restore(fromMarketContext, this.databaseRun, this.databaseContext.getPersistenceService(),
            fromSignalCount, fromReferenceTime, fromIsBuy, fromLogger);
    }

    /**
     * 現在のRunで保留分の最終保存を試みてから接続を解放する。
     */
    void releaseDatabase() {
        this.nextOpenTick = 0;
        this.snapshotWriter.retryPendingSnapshotsBeforeClose(this.databaseRun, this.databaseContext);
        this.snapshotWriter.reset();
        ZeroMemory(this.databaseRun);

        if (this.databaseContext != NULL) {
            this.databaseContext.close();
            delete this.databaseContext;
            this.databaseContext = NULL;
        }
    }

    /**
     * 保存が有効な通常チャートのM5・H1だけでアラート回数を照合する。
     */
    static bool supportsSignalRestore(const ZigZagElliotConfig &fromConfig, const ENUM_TIMEFRAMES fromTimeFrame) {
        return fromConfig.mtf3In3AlertDatabaseEnabled
            && !Util::isStrategyTester() && !MQLInfoInteger(MQL_OPTIMIZATION)
            && (fromTimeFrame == PERIOD_M5 || fromTimeFrame == PERIOD_H1);
    }

    /** この接続で保存する年。固定DBでは未設定。 */
    int year;

    /**
     * 切替後も再試行が必要な場合true。
     */
    bool hasPending() const { return this.snapshotWriter.hasPending(); }

private:
    /** 接続・Run登録失敗後の再試行可能時刻（ミリ秒）。予約なしは0。 */
    ulong nextOpenTick;

    /** Run登録に失敗した場合も解放する所有接続。 */
    ZigZagElliotAlertDatabaseContext *databaseContext;

    /** 現在の接続に登録したRun。 */
    ZigZagElliotAlertRunEntity databaseRun;

    /** 保存期間の判定とスナップショット保存。 */
    Mtf3In3AlertSnapshotWriter snapshotWriter;

    /**
     * 失敗した接続を解放する。年別DBでは回数照合済みのM5・H1も保存接続を再試行する。
     */
    void handleOpenFailure(const ENUM_TIMEFRAMES fromTimeFrame) {
        this.releaseDatabase();
        if ((fromTimeFrame == PERIOD_M1 || fromTimeFrame == PERIOD_M15 || this.year > 0)
                && !Util::isStrategyTester()) {
            this.nextOpenTick = GetTickCount64() + 30000;
        }
    }

    /**
     * 接続を生成して開く。失敗時の解放はopenで行う。
     */
    bool openContext(const ZigZagElliotConfig &fromConfig) {
        this.databaseContext = new ZigZagElliotAlertDatabaseContext(
            fromConfig.mtf3In3AlertDatabaseFileName,
            fromConfig.mtf3In3AlertDatabaseUseCommonFolder,
            false,
            true
        );

        return this.databaseContext != NULL && this.databaseContext.open();
    }

    /**
     * 接続ごとにRunを組み立て、保存後のIDを保持する。
     */
    bool registerRun(const ZigZagElliotConfig &fromConfig, const ENUM_TIMEFRAMES fromTimeFrame) {
        this.setDatabaseRun(fromConfig, fromTimeFrame);
        ZigZagElliotAlertPersistenceService *persistenceService = this.databaseContext.getPersistenceService();

        return persistenceService != NULL && persistenceService.saveRun(this.databaseRun);
    }

    /**
     * 登録済みRunと保存開始日時の設定・適用値を記録する。
     */
    void logReady(const ZigZagElliotConfig &fromConfig, Logger &fromLogger, const string fromMethod) {
        fromLogger.info(
            fromMethod,
            StringFormat(
                "ZigZagElliot database is ready. runId=%I64d runUid=%s",
                this.databaseRun.id,
                this.databaseRun.runUid
            )
        );
        fromLogger.info(
            fromMethod,
            StringFormat(
                "ZigZagElliot database save policy. testerSaveStartTime=%s effectiveSaveStartTime=%s basis=SERVER_BAR_OPEN zero=UNRESTRICTED",
                Mtf3In3AlertSnapshotWriter::formatDatabaseSaveStartTime(
                    fromConfig.mtf3In3AlertTesterSaveStartTime
                ),
                Mtf3In3AlertSnapshotWriter::formatDatabaseSaveStartTime(
                    this.snapshotWriter.getEffectiveDatabaseSaveStartTime()
                )
            )
        );
    }

    /**
     * 適用済みの保存開始日時と時間足からRunを組み立てる。
     */
    void setDatabaseRun(const ZigZagElliotConfig &fromConfig, const ENUM_TIMEFRAMES fromTimeFrame) {
        Mtf3In3AlertRunBuilder::build(fromConfig, fromTimeFrame,
            this.snapshotWriter.getEffectiveDatabaseSaveStartTime(), this.databaseRun);
    }
};

#endif // MSTNG_INDICATOR_MTF3_IN3_ALERT_DATABASE_SESSION_MQH
