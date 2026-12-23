//+------------------------------------------------------------------+
//|                                              M5EaTradePolicy.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNGM5EA_TRADE_POLICY_MQH
#define MSTNGM5EA_TRADE_POLICY_MQH

#include <MstngEaCommon\Runtime\EaProtectionPolicy.mqh>
#include <MstngEaCommon\Runtime\EaTradePolicy.mqh>
#include <MstngEaCommon\Runtime\EaTradeProfileBuilder.mqh>
#include <MstngEaCommon\Runtime\EaZigZagTrailDecision.mqh>
#include <MstngM5Ea\Runtime\M5EaOperationLogger.mqh>

/**
 * M5固有の時間足・保存識別子・トレイル判定・運用ログを維持する。
 */
class M5EaTradePolicy : public IEaTradePolicy {
public:
    /**
     * 既存EAと同じ10pips余白で初期化する。
     */
    M5EaTradePolicy() {
        this.trailStopLossBufferPips = 10.0;
    }

    /**
     * Configで検証済みのトレイル余白を設定する。
     */
    void setTrailStopLossBufferPips(const double fromBufferPips) {
        this.trailStopLossBufferPips = fromBufferPips;
    }

    /**
     * 再起動時の照合に使うM5専用識別子を設定する。
     */
    static void profile(EaTradeProfile &fromProfile) {
        EaTradeProfileBuilder::build(fromProfile, PERIOD_M5);
    }

    /**
     * M5専用の運用ログを初期化する。
     */
    virtual void initialize(const string fromSymbol, const ulong fromMagic,
            const string fromRunUid) {
        this.operationLogger.initialize(fromSymbol, fromMagic, fromRunUid);
    }

    /**
     * M5確定ZigZagと設定した余白で候補を判定する。
     */
    virtual bool evaluateTrail(PositionSnapshot &fromPosition, Wave *fromWave,
            const double fromPipSize, const double fromTickSize, EaTrailDecision &fromResult) {
        EaZigZagTrailDecision decision;

        return decision.evaluate(fromPosition, fromWave, PERIOD_M5,
            this.trailStopLossBufferPips, fromPipSize, fromTickSize, fromResult);
    }

    /**
     * broker理由とM5の内部意図を分離した決済分類を返す。
     */
    virtual string closeReason(const string fromIntent, const string fromStopLossSource,
            const string fromBrokerReason) {
        return EaProtectionPolicy::closeReason("M5", fromIntent, fromStopLossSource, fromBrokerReason);
    }

    /**
     * M5専用のログ名で記録する。
     */
    virtual void writeLog(const string fromLevel, const string fromMessage) {
        if (fromLevel == "ERROR") {
            this.operationLogger.error("M5EaTradeExecutor", fromMessage);
        } else {
            this.operationLogger.info("M5EaTradeExecutor", fromMessage);
        }
    }

private:
    /** 確定スイングからのトレイル余白。 */
    double trailStopLossBufferPips;

    /** M5専用の運用ログ。 */
    M5EaOperationLogger operationLogger;
};

#endif
