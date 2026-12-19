//+------------------------------------------------------------------+
//|                                       ZigZagElliotListAlerts.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZZE_ZIG_ZAG_ELLIOT_LIST_ALERTS_MQH
#define MSTNG_ZZE_ZIG_ZAG_ELLIOT_LIST_ALERTS_MQH

#include <Mstng\Common\MarketContext.mqh>
#include <Mstng\Constant\SymbolNameInfoAll.mqh>
#include <Mstng\Elliot\ElliotAllList.mqh>
#include <Mstng\Indicator\ZigZagElliot\Alert\Mtf3In3AlertAllController.mqh>
#include <Mstng\Indicator\ZigZagElliot\List\ZigZagElliotListRetry.mqh>
#include <Mstng\Indicator\ZigZagElliot\ZigZagElliotConfig.mqh>
#include <Mstng\Log\Logger.mqh>

/**
 * Listの分析結果と全通貨アラートを接続し、同一足の再試行とテスター停止を制御する。
 */
class ZigZagElliotListAlerts {
public:
    /**
     * 一覧のみの状態で開始する。
     */
    ZigZagElliotListAlerts() {
        this.alertAllController = NULL;
    }

    /**
     * DB収集を有効にした場合だけ全通貨アラートを生成する。
     */
    int initialize(
        MarketContext &fromMarketContext,
        Logger &fromLogger,
        SymbolNameInfoAll &fromSymbols,
        ZigZagElliotConfig &fromAlertConfig,
        const datetime fromAlertTesterStartTime,
        const datetime fromAlertTesterEvaluationStartTime,
        const datetime fromAlertTesterSaveStartTime,
        const datetime fromAlertTesterExpectedLastH1BarTime,
        const int fromAlertTesterMinimumWarmUpH1Bars,
        const bool fromAlertTesterOneMinuteOhlcConfirmed
    ) {
        if (fromAlertConfig.mtf3In3AlertDatabaseEnabled) {
            this.alertAllController = new Mtf3In3AlertAllController();

            if (this.alertAllController == NULL) {
                fromLogger.error(
                    __FUNCTION__,
                    "failed to create all-symbol alert controller"
                );

                return INIT_FAILED;
            }

            int alertInitializeResult =
                this.alertAllController.initialize(
                    fromMarketContext,
                    fromAlertConfig,
                    fromSymbols,
                    fromAlertTesterStartTime,
                    fromAlertTesterEvaluationStartTime,
                    fromAlertTesterSaveStartTime,
                    fromAlertTesterExpectedLastH1BarTime,
                    fromAlertTesterMinimumWarmUpH1Bars,
                    fromAlertTesterOneMinuteOhlcConfirmed
                );

            if (alertInitializeResult != INIT_SUCCEEDED) {
                fromLogger.error(
                    __FUNCTION__,
                    "failed to initialize all-symbol alert controller"
                );

                return alertInitializeResult;
            }

        }

        return INIT_SUCCEEDED;
    }

    /**
     * 一覧と同時に全通貨アラートを実行する場合trueを返す。
     */
    bool isEnabled() {
        return this.alertAllController != NULL;
    }

    /**
     * 致命的なエラーが確定している場合は次の足の取得前に停止する。
     */
    bool stopIfFatal() {
        if (this.isEnabled() && this.alertAllController.hasFatalError()) {
            TesterStop();

            return true;
        }

        return false;
    }

    /**
     * 履歴不足や一覧生成失敗を全通貨側へ通知し、この足を処理済みにする。
     */
    void unavailable(const datetime fromBarTime, const string fromReason, ZigZagElliotListRetry &fromRetry) {
        if (!this.isEnabled()) {
            return;
        }

        this.alertAllController.handleUnavailableAnalysis(fromBarTime, fromReason);
        fromRetry.skip(fromBarTime);
        this.stopIfFatal();
    }

    /**
     * 評価期間と対象足を順に確認する。完了済みの足も一覧描画に進める。
     */
    bool prepare(
        const datetime fromBarTime,
        ZigZagElliotListRetry &fromRetry,
        Mtf3In3AlertAllAnchorStatus &anchorStatus
    ) {
        anchorStatus = MTF3_IN3_ALERT_ALL_ANCHOR_READY;
        if (!this.isEnabled()) {
            return true;
        }

        Mtf3In3AlertAllAnchorStatus windowStatus = this.alertAllController.prepareEvaluationWindow(fromBarTime);
        if (windowStatus == MTF3_IN3_ALERT_ALL_ANCHOR_SKIPPED) {
            fromRetry.skip(fromBarTime);

            return false;
        }

        if (windowStatus == MTF3_IN3_ALERT_ALL_ANCHOR_FATAL) {
            fromRetry.skip(fromBarTime);
            TesterStop();

            return false;
        }

        anchorStatus = this.alertAllController.prepareAnchor(fromBarTime);
        if (anchorStatus == MTF3_IN3_ALERT_ALL_ANCHOR_READY
                || anchorStatus == MTF3_IN3_ALERT_ALL_ANCHOR_COMPLETED) {
            return true;
        }

        if (this.alertAllController.hasFatalError()) {
            fromRetry.skip(fromBarTime);
            TesterStop();
        } else {
            fromRetry.hasPendingAnalysis = true;
        }

        return false;
    }

    /**
     * 分析待ちを反映し、未評価の足だけアラート判定を進める。
     */
    void applyAnalysis(
        ElliotAllList *fromList,
        const datetime fromBarTime,
        const Mtf3In3AlertAllAnchorStatus fromAnchorStatus,
        ZigZagElliotListRetry &fromRetry
    ) {
        bool listAnalysisPending =
            fromRetry.containsPendingAnalysis(fromList);

        if (this.isEnabled()) {
            fromRetry.hasPendingAnalysis = false;

            if (listAnalysisPending) {
                Mtf3In3AlertAllAnchorStatus unavailableStatus =
                    this.alertAllController.handlePendingAnalysis(
                    fromBarTime,
                    "List analysis prerequisites are incomplete"
                );

                if (unavailableStatus
                        == MTF3_IN3_ALERT_ALL_ANCHOR_PENDING) {
                    fromRetry.hasPendingAnalysis = true;
                }
            } else if (fromAnchorStatus
                    != MTF3_IN3_ALERT_ALL_ANCHOR_COMPLETED) {
                bool alertAnalysisCompleted =
                    this.alertAllController.execute(
                    fromList,
                    fromBarTime
                );

                if (!alertAnalysisCompleted
                        && !this.alertAllController.hasFatalError()) {
                    fromRetry.hasPendingAnalysis = true;
                }
            }

            if (this.alertAllController.hasFatalError()
                    || this.alertAllController.isCollectionCompleted()) {
                TesterStop();
            }
        } else {
            fromRetry.hasPendingAnalysis = listAnalysisPending;
        }
    }

    /**
     * 一覧の銘柄と判定を解放する前にアラートのRunを終了する。
     */
    void destroy() {
        if (this.alertAllController != NULL) {
            delete this.alertAllController;
            this.alertAllController = NULL;
        }
    }

private:
    /** 28通貨MTF_3in3 Alert判定制御。 */
    Mtf3In3AlertAllController *alertAllController;
};

#endif // MSTNG_ZZE_ZIG_ZAG_ELLIOT_LIST_ALERTS_MQH
