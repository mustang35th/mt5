//+------------------------------------------------------------------+
//|                                         ObservationYearStore.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_OBSERVATION_YEAR_STORE_MQH
#define MSTNG_OBSERVATION_YEAR_STORE_MQH

#include <Mstng\Database\DatabaseYear.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\H1\ObservationCaptureController.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\H1\ObservationCorrectionWriter.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\H1\ObservationDatabaseSession.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\H1\ObservationRunBuilder.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\H1\ObservationSnapshotWriter.mqh>

/**
 * LIVEの保存先ごとにRun・ロック・通常と補正のFIFOを所有する。
 * 分析器と銘柄ごとの基準足は年をまたいでもControllerで共有する。
 */
class ObservationYearStore : public CObject {
public:
    /** 保存先年。開始年前は0。 */
    int year;

    /** 通常観測用のRunとロック。 */
    ObservationDatabaseSession database;

    /** 通常保存待ち。 */
    ObservationSnapshotWriter writer;

    /** 補正保存待ち。 */
    ObservationCorrectionWriter corrections;

    /** 年別の保存先を使用する収集処理。 */
    ObservationCaptureController capture;

    /**
     * 設定を複製し、年を含むファイル名でRunを準備する。
     */
    void initialize(const int fromYear, const ObservationRunSettings &fromSettings,
            ZigZagElliotObservationProfile &fromProfile, ObservationSymbolState &fromSymbols,
            M5ObservationCorrectionCapture &fromCorrection, Logger &fromLogger) {
        this.year = fromYear;
        this.isM5 = fromProfile.isM5();
        this.settings = fromSettings;
        this.settings.databaseFileName = DatabaseYear::path(fromSettings.databaseFileName, fromYear);
        this.saver.configure(fromCorrection.isEnabled(),
            DatabaseYear::path(fromCorrection.getFileName(), fromYear), fromSettings.databaseUseCommonFolder);
        DatabaseYear::prepareFolder(fromYear, fromSettings.databaseUseCommonFolder, fromSettings.databaseFileName);
        if (fromCorrection.isEnabled() && (StringFind(fromCorrection.getFileName(), "\\") >= 0
                || StringFind(fromCorrection.getFileName(), "/") >= 0)) {
            DatabaseYear::prepareFolder(fromYear, fromSettings.databaseUseCommonFolder, fromCorrection.getFileName());
        }

        this.writer.clear();
        this.corrections.clear();
        this.database.configure(this.settings, fromProfile, fromSymbols, fromLogger);
        ObservationRunBuilder::setDatabaseRun(this.database.databaseRun, this.settings,
            fromProfile, fromSymbols, this.saver, false, 0);
        this.database.databaseRun.runUid += "_Y" + IntegerToString(fromYear);
        fromLogger.info(__FUNCTION__, StringFormat("%s_OBS_YEAR year=%d observation=%s correction=%s",
            fromSymbols.anchorTimeFrameText, fromYear, this.settings.databaseFileName, this.saver.getFileName()));
    }

    /**
     * 補正DBを先に閉じ、通常DBのロックを最後に解放する。
     */
    ~ObservationYearStore() {
        this.saver.close();
        this.database.close();
    }

    /**
     * 競合先に書かず、ロック取得失敗時は設定間隔後に再確認する。
     */
    bool ensureOwner() {
        if (this.database.databaseRejected || !this.database.ensureExecutionSource()) {
            return false;
        }

        if (this.database.competingWriterDetected && TimeLocal() < this.database.nextDatabaseRetryTime) {
            return false;
        }

        this.database.competingWriterDetected = false;
        if (!this.database.ensureWriterLock()) {
            this.database.nextDatabaseRetryTime = TimeLocal() + this.settings.databaseRetrySeconds;

            return false;
        }

        return true;
    }

    /**
     * 通常と補正が両方確定した場合だけ旧年を解放できる。
     */
    bool empty() {
        return this.writer.pendingCount() == 0 && this.corrections.pendingCount() == 0;
    }

    /**
     * 各保存先の再試行時刻を独立させる。旧年の復旧処理は1巡分に制限する。
     */
    void drain(ObservationSymbolState &fromSymbols, M5ObservationCycleTiming &fromTiming,
            Logger &fromLogger, H1ElliotObservationAllStatus &fromStatus, const bool fromPrevious) {
        if (this.empty() || !this.ensureOwner()) {
            return;
        }

        this.database.tryReconnectDatabaseIfDue();
        int limit = 0;
        if (fromPrevious) {
            limit = 28;
        }

        this.writer.drainSnapshotQueue(this.database, fromSymbols, fromTiming, this.settings,
            fromLogger, fromStatus, this.corrections, this.isM5, limit);
        this.corrections.drainCorrectionQueue(this.database, fromTiming, this.settings,
            fromLogger, fromStatus, this.saver);
    }

    /**
     * 全年共通の終了期限内で、既に取得済みの項目だけを最終保存する。
     */
    void finish(const ulong fromStarted, ObservationSymbolState &fromSymbols, M5ObservationCycleTiming &fromTiming,
            Logger &fromLogger, H1ElliotObservationAllStatus &fromStatus) {
        if (this.empty()) {
            return;
        }

        if (GetTickCount64() - fromStarted < 1000 && this.ensureOwner()) {
            this.database.nextDatabaseRetryTime = 0;
            this.database.tryReconnectDatabaseIfDue();
            this.corrections.allowShutdownRetry();
            while (this.database.databaseReady && !this.empty() && GetTickCount64() - fromStarted < 1000) {
                int pending = this.writer.pendingCount();
                int queued = this.corrections.pendingCount();
                this.corrections.drainCorrectionQueue(this.database, fromTiming, this.settings,
                    fromLogger, fromStatus, this.saver);
                if (GetTickCount64() - fromStarted >= 1000) {
                    break;
                }

                this.writer.drainSnapshotQueue(this.database, fromSymbols, fromTiming, this.settings,
                    fromLogger, fromStatus, this.corrections, this.isM5, 28);
                if (pending == this.writer.pendingCount() && queued == this.corrections.pendingCount()) {
                    break;
                }
            }
        }

        if (!this.empty()) {
            fromLogger.error(__FUNCTION__, StringFormat("%s_OBS_YEAR unsaved year=%d observations=%d corrections=%d",
                fromSymbols.anchorTimeFrameText, this.year, this.writer.pendingCount(), this.corrections.pendingCount()));
        }
    }

private:
    /** M5のみ一括保存・補正を使用する。 */
    bool isM5;

    /** 年別パスを設定した接続設定。 */
    ObservationRunSettings settings;

    /** 年別の補正保存接続。再分析には使用しない。 */
    M5ObservationCorrectionCapture saver;
};

#endif // MSTNG_OBSERVATION_YEAR_STORE_MQH
