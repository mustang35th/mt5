//+------------------------------------------------------------------+
//|                                         ZigZagElliotEaFrames.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZIG_ZAG_ELLIOT_EA_FRAMES_MQH
#define MSTNG_ZIG_ZAG_ELLIOT_EA_FRAMES_MQH

#include <Mstng\ExpertAdvisor\ZigZagElliotEa\ZigZagElliotEaConfig.mqh>
#include <MstngH1Ea\H1EaController.mqh>
#include <MstngM15Ea\M15EaController.mqh>
#include <MstngM5Ea\M5EaController.mqh>

/**
 * M5単体・全通貨・保護専用の設定を既存のM5戦略に接続する。
 */
class ZigZagElliotEaM5 : public M5EaController {
public:
    /**
     * 保護専用では新規エントリー用の通貨強弱を要求しない。
     */
    bool configure(const string fromSymbol, const ZigZagElliotEaConfig &fromConfig,
            const string fromSession, const bool fromProtectionOnly) {
        this.config.parentSessionUid = fromSession;
        this.config.protectionOnly = fromProtectionOnly;
        M5EaSettings settings;
        fromConfig.configureM5(settings, fromProtectionOnly);

        return this.initialize(fromSymbol, settings);
    }

    /**
     * M5の設定にある初期SL余白を返す。
     */
    double entryBuffer() const { return this.config.initialStopLossBufferPips; }

    /**
     * 切替前の保有をM5の判定足で管理する。子のTimerは設定しない。
     */
    void protectPrevious() {
        this.processExternalProtection();
    }
};

/**
 * M15の補正とFE設定を既存の判定へ接続する。
 */
class ZigZagElliotEaM15 : public M15EaController {
public:
    /**
     * 通貨別のRunと親の識別子を分離する。
     */
    bool configure(const string fromSymbol, const ZigZagElliotEaConfig &fromConfig,
            const string fromSession, const bool fromProtectionOnly) {
        this.config.parentSessionUid = fromSession;
        this.config.protectionOnly = fromProtectionOnly;

        if (!fromProtectionOnly) {
            this.config.indicator = fromConfig.indicator;
        }

        return this.initialize(fromSymbol, fromConfig.trade.lotSize, fromConfig.trade.maxInitialStopLossPips,
            fromConfig.trade.testerTradeStartTime, fromConfig.indicator.directionCorrectionEnabled, 0.0, 0.0);
    }

    /**
     * M15単体と同じ初期SL余白を使用する。
     */
    double entryBuffer() const { return m15EaInitialStopLossBufferPips; }

    /**
     * 切替前の保有をM15の判定足で管理する。
     */
    void protectPrevious() {
        this.processExternalProtection();
    }
};

/**
 * H1単体の設定と旧時間足の保護処理を既存Controllerへ接続する。
 */
class ZigZagElliotEaH1 : public H1EaController {
public:
    /**
     * H1全通貨の起動は既存の専用親Controllerが行う。
     */
    bool configure(const string fromSymbol, const ZigZagElliotEaConfig &fromConfig,
            const string fromSession, const bool fromProtectionOnly) {
        this.config.protectionOnly = fromProtectionOnly;

        if (!fromProtectionOnly) {
            this.setIndicatorSettings(fromConfig.indicator);
        }

        return fromSession == "" && this.initialize(fromSymbol, fromConfig.trade.lotSize,
            fromConfig.trade.maxInitialStopLossPips, fromConfig.trade.testerTradeStartTime);
    }

    /**
     * エントリーと子Timerを起動せず、H1のSL・決済処理を続ける。
     */
    void protectPrevious() {
        this.processMaintenance();
        if (this.executorInitialized) {
            this.executor.setRequireCurrentQuote(true);
        }

        datetime bar = iTime(this.config.symbolName, PERIOD_H1, 0);
        this.processProtection(bar);
        this.processTrail(bar);
    }

    /**
     * 取引終了と監査保存の両方が完了するまで管理を継続する。
     */
    bool hasManagedWork() {
        return this.executor.hasManagedWork(this.databaseReady, this.executorInitialized, this.leaseLost);
    }
};

#endif // MSTNG_ZIG_ZAG_ELLIOT_EA_FRAMES_MQH
