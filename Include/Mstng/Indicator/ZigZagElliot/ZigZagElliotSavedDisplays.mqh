//+------------------------------------------------------------------+
//|                                    ZigZagElliotSavedDisplays.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZIGZAG_ELLIOT_SAVED_DISPLAYS_MQH
#define MSTNG_ZIGZAG_ELLIOT_SAVED_DISPLAYS_MQH

#include <Mstng\Common\MarketContext.mqh>
#include <Mstng\Draw\DrawElliotPanel.mqh>
#include <Mstng\Indicator\ZigZagElliot\DatabaseAlertDisplayController.mqh>
#include <Mstng\Indicator\ZigZagElliot\M5ObservationDisplayController.mqh>
#include <Mstng\Indicator\ZigZagElliot\ZigZagElliotConfig.mqh>
#include <Mstng\Log\Logger.mqh>

/**
 * 通常版の保存アラートと保存M5観測の表示を所有する。
 * 共有パネルは呼出元が所有し、パネル破棄前に両方の保存表示を解放する。
 */
class ZigZagElliotSavedDisplays {
public:
    /**
     * 保存表示を作成していない状態で開始する。
     */
    ZigZagElliotSavedDisplays() {
        this.databaseAlertDisplayController = NULL;
        this.m5ObservationDisplayController = NULL;
    }

    /**
     * 初期化を途中で終了した場合も残っている表示を解放する。
     */
    ~ZigZagElliotSavedDisplays() {
        this.release();
    }

    /**
     * 対象の表示を順に準備し、失敗時は作成済みの表示も含めて解放する。
     */
    bool initialize(MarketContext &fromMarketContext, ZigZagElliotConfig &fromConfig, Logger &fromLogger) {
        this.release();
        if (!this.initializeDatabaseAlertDisplay(fromMarketContext, fromConfig)
                || !this.initializeObservationDisplay(fromMarketContext, fromConfig, fromLogger)) {
            this.release();

            return false;
        }

        return true;
    }

    /**
     * 作成済みの表示だけに同じパネルを接続する。
     */
    void connectPanel(DrawElliotPanel *fromPanel) {
        if (this.databaseAlertDisplayController != NULL) {
            this.databaseAlertDisplayController.setPanel(fromPanel);
        }

        if (this.m5ObservationDisplayController != NULL) {
            this.m5ObservationDisplayController.setPanel(fromPanel);
        }
    }

    /**
     * 保存アラートの表示を返す。対象外の場合はNULL。
     */
    DatabaseAlertDisplayController *getAlerts() {
        return this.databaseAlertDisplayController;
    }

    /**
     * 保存M5観測の表示を返す。対象外の場合はNULL。
     */
    M5ObservationDisplayController *getObservations() {
        return this.m5ObservationDisplayController;
    }

    /**
     * 共有パネルを参照する保存M5観測とDBアラートの表示を先に解放する。
     */
    void release() {
        if (this.m5ObservationDisplayController != NULL) {
            delete this.m5ObservationDisplayController;
            this.m5ObservationDisplayController = NULL;
        }

        if (this.databaseAlertDisplayController != NULL) {
            delete this.databaseAlertDisplayController;
            this.databaseAlertDisplayController = NULL;
        }
    }

private:
    /** 通常版M1・M5・M15・H1の保存済みアラート表示。有効時だけ保持する。 */
    DatabaseAlertDisplayController *databaseAlertDisplayController;

    /** 通常版M1・M5・H1の保存済みM5観測表示。有効時だけ保持する。 */
    M5ObservationDisplayController *m5ObservationDisplayController;

    /**
     * 対象時間足で保存アラートの表示が有効な場合だけ初期化する。
     */
    bool initializeDatabaseAlertDisplay(MarketContext &fromMarketContext, ZigZagElliotConfig &fromConfig) {
        if (fromConfig.databaseAlertDisplayEnabled
                && ZigZagElliotConfig::supportsDatabaseAlertDisplay(fromMarketContext.timeFrame)) {
            this.databaseAlertDisplayController = new DatabaseAlertDisplayController();
            if (this.databaseAlertDisplayController == NULL
                    || !this.databaseAlertDisplayController.initialize(fromMarketContext, fromConfig)) {
                return false;
            }
        }

        return true;
    }

    /**
     * 対象時間足で保存M5観測の表示が有効な場合だけ初期化する。
     */
    bool initializeObservationDisplay(MarketContext &fromMarketContext, ZigZagElliotConfig &fromConfig, Logger &fromLogger) {
        if (fromConfig.m5ObservationDisplayEnabled
                && ZigZagElliotConfig::supportsM5ObservationDisplay(fromMarketContext.timeFrame)) {
            this.m5ObservationDisplayController = new M5ObservationDisplayController();
            if (this.m5ObservationDisplayController == NULL
                    || !this.m5ObservationDisplayController.initialize(fromMarketContext, fromConfig)) {
                fromLogger.error("ZigZagElliotController::initializeObservationDisplay", "M5 observation display settings are invalid");
                return false;
            }
        }

        return true;
    }
};

#endif
