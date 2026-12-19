//+------------------------------------------------------------------+
//|                                      Mtf3In3AlertSymbolState.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZZE_MTF3_IN3_ALERT_SYMBOL_STATE_MQH
#define MSTNG_ZZE_MTF3_IN3_ALERT_SYMBOL_STATE_MQH

#include <Mstng\Common\MarketContext.mqh>
#include <Mstng\ExpertAdvisor\Snapshot\Mtf3In3AlertSnapshot.mqh>
#include <Mstng\ExpertAdvisor\Strategy\ExpertAdvisorMtf3In3Config.mqh>
#include <Mstng\ExpertAdvisor\Strategy\ExpertAdvisorMtf3In3Factory.mqh>
#include <Mstng\Indicator\ZigZagElliot\ZigZagElliotConfig.mqh>
#include <Mstng\Signal\SignalCount.mqh>
#include <Object.mqh>

/**
 * 通貨別の判定エンジン、シグナル回数、保存待ちSnapshotを所有する。
 */
class Mtf3In3AlertSymbolState : public CObject {
public:
    /** Broker symbol name. */
    string symbolName;

    /** Per-symbol MTF_3in3 decision engine. */
    ExpertAdvisorMTF_3in3 *expertAdvisor;

    /** Per-symbol signal occurrence state. */
    SignalCount *signalCount;

    /** Last evaluated H1 bar open time. */
    datetime lastEvaluatedH1BarTime;

    /** Last saved H1 bar open time. */
    datetime lastSavedH1BarTime;

    /** Snapshot staged until the common Run save phase. */
    Mtf3In3AlertSnapshot pendingSnapshot;

    /** True when pendingSnapshot contains an Alert to save. */
    bool hasPendingSnapshot;

    /**
     * Initializes pointers and timestamps.
     */
    Mtf3In3AlertSymbolState() {
        this.symbolName = "";
        this.expertAdvisor = NULL;
        this.signalCount = NULL;
        this.lastEvaluatedH1BarTime = 0;
        this.lastSavedH1BarTime = 0;
        this.hasPendingSnapshot = false;
    }

    /**
     * Releases owned resources.
     */
    ~Mtf3In3AlertSymbolState() {
        this.destroy();
    }

    /**
     * Creates the decision state for one symbol.
     *
     * @param fromSymbolName Broker symbol name.
     * @param fromConfig Alert decision configuration.
     * @return True when both state objects were created.
     */
    bool initialize(
        const string fromSymbolName,
        ZigZagElliotConfig &fromConfig
    ) {
        this.destroy();

        this.symbolName = fromSymbolName;
        MarketContext context(this.symbolName, PERIOD_H1);
        ExpertAdvisorMtf3In3Config strategyConfig;
        strategyConfig.isDrawArrow = false;
        strategyConfig.h1W1ConfirmationMode = fromConfig.h1W1ConfirmationMode;
        strategyConfig.h1DirectionAlignmentMode = fromConfig.h1DirectionAlignmentMode;
        strategyConfig.h1Ema200ConfirmationMode = fromConfig.h1Ema200ConfirmationMode;

        this.expertAdvisor = ExpertAdvisorMtf3In3Factory::create(
            context, strategyConfig);
        this.signalCount = new SignalCount(context);

        if (this.expertAdvisor == NULL || this.signalCount == NULL) {
            this.destroy();

            return false;
        }

        return true;
    }

    /**
     * Clears the staged database snapshot.
     */
    void clearPendingSnapshot() {
        this.pendingSnapshot.clear();
        this.hasPendingSnapshot = false;
    }

    /**
     * Releases the per-symbol decision state.
     */
    void destroy() {
        this.clearPendingSnapshot();

        if (this.expertAdvisor != NULL) {
            delete this.expertAdvisor;
            this.expertAdvisor = NULL;
        }

        if (this.signalCount != NULL) {
            delete this.signalCount;
            this.signalCount = NULL;
        }

        this.symbolName = "";
        this.lastEvaluatedH1BarTime = 0;
        this.lastSavedH1BarTime = 0;
    }
};

#endif // MSTNG_ZZE_MTF3_IN3_ALERT_SYMBOL_STATE_MQH
