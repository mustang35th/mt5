//+------------------------------------------------------------------+
//|                                       M5ObservationYearStore.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_M5_OBSERVATION_YEAR_STORE_MQH
#define MSTNG_M5_OBSERVATION_YEAR_STORE_MQH

#include <Mstng\Indicator\ZigZagElliot\Observation\H1\ObservationCaptureController.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\H1\ObservationCorrectionWriter.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\H1\ObservationDatabaseSession.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\H1\ObservationRunBuilder.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\H1\ObservationSnapshotWriter.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\M5ObservationYear.mqh>

/**
 * LIVEの保存先ごとにRun・ロック・通常と補正のFIFOを所有する。
 * 分析器と銘柄ごとの基準足は年をまたいでもControllerで共有する。
 */
class M5ObservationYearStore : public CObject {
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
        this.settings = fromSettings;
        this.settings.databaseFileName = M5ObservationYear::path(fromSettings.databaseFileName, fromYear);
        this.saver.configure(fromCorrection.isEnabled(),
            M5ObservationYear::path(fromCorrection.getFileName(), fromYear), fromSettings.databaseUseCommonFolder);
        // 排他ファイルとSQLiteの両方が使用する年別フォルダーを先に用意する。
        if (fromYear > 0) {
            int flags = 0;
            if (fromSettings.databaseUseCommonFolder) {
                flags = FILE_COMMON;
            }

            FolderCreate(IntegerToString(fromYear), flags);
        }

        this.writer.clear();
        this.corrections.clear();
        this.database.configure(this.settings, fromProfile, fromSymbols, fromLogger);
        ObservationRunBuilder::setDatabaseRun(this.database.databaseRun, this.settings,
            fromProfile, fromSymbols, this.saver, false, 0);
        this.database.databaseRun.runUid += "_Y" + IntegerToString(fromYear);
        fromLogger.info(__FUNCTION__, StringFormat("M5_OBS_YEAR year=%d observation=%s correction=%s",
            fromYear, this.settings.databaseFileName, this.saver.getFileName()));
    }

    /**
     * 補正DBを先に閉じ、通常DBのロックを最後に解放する。
     */
    ~M5ObservationYearStore() {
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
            fromLogger, fromStatus, this.corrections, true, limit);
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
                    fromLogger, fromStatus, this.corrections, true, 28);
                if (pending == this.writer.pendingCount() && queued == this.corrections.pendingCount()) {
                    break;
                }
            }
        }

        if (!this.empty()) {
            fromLogger.error(__FUNCTION__, StringFormat("M5_OBS_YEAR unsaved year=%d observations=%d corrections=%d",
                this.year, this.writer.pendingCount(), this.corrections.pendingCount()));
        }
    }

private:
    /** 年別パスを設定した接続設定。 */
    ObservationRunSettings settings;

    /** 年別の補正保存接続。再分析には使用しない。 */
    M5ObservationCorrectionCapture saver;
};

#endif // MSTNG_M5_OBSERVATION_YEAR_STORE_MQH
