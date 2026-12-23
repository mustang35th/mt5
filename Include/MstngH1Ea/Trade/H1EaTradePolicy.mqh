//+------------------------------------------------------------------+
//|                                              H1EaTradePolicy.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNGH1EA_TRADE_POLICY_MQH
#define MSTNGH1EA_TRADE_POLICY_MQH

#include <MstngEaCommon\Runtime\EaTradePolicy.mqh>
#include <MstngEaCommon\Runtime\EaTradeProfileBuilder.mqh>
#include <MstngEaCommon\Runtime\EaZigZagTrailDecision.mqh>
#include <MstngH1Ea\Runtime\H1EaOperationLogger.mqh>
#include <MstngH1Ea\Trade\H1EaProtectionPolicy.mqh>

/**
 * H1固有の時間足・保存識別子・トレイル判定・運用ログを維持する。
 */
class H1EaTradePolicy : public IEaTradePolicy {
public:
    /**
     * 再起動時の照合に使う既存H1識別子を設定する。
     */
    static void profile(EaTradeProfile &fromProfile) {
        EaTradeProfileBuilder::build(fromProfile, PERIOD_H1);
    }

    /**
     * 従来と同じH1ログを初期化する。
     */
    virtual void initialize(const string fromSymbol, const ulong fromMagic,
            const string fromRunUid) {
        this.operationLogger.initialize(fromSymbol, fromMagic, fromRunUid);
    }

    /**
     * H1確定ZigZagと従来の10pips余白で候補を判定する。
     */
    virtual bool evaluateTrail(PositionSnapshot &fromPosition, Wave *fromWave,
            const double fromPipSize, const double fromTickSize, EaTrailDecision &fromResult) {
        EaZigZagTrailDecision decision;

        return decision.evaluate(fromPosition, fromWave, PERIOD_H1,
            10.0, fromPipSize, fromTickSize, fromResult);
    }

    /**
     * H1の既存決済理由を維持する。
     */
    virtual string closeReason(const string fromIntent, const string fromStopLossSource,
            const string fromBrokerReason) {
        return H1EaProtectionPolicy::closeReason(fromIntent, fromStopLossSource, fromBrokerReason);
    }

    /**
     * クラス移設後も従来のログ名で記録する。
     */
    virtual void writeLog(const string fromLevel, const string fromMessage) {
        if (fromLevel == "ERROR") {
            this.operationLogger.error("H1EaTradeExecutor", fromMessage);
        } else {
            this.operationLogger.info("H1EaTradeExecutor", fromMessage);
        }
    }

private:
    /** 既存のH1運用ログ。 */
    H1EaOperationLogger operationLogger;
};

#endif
