//+------------------------------------------------------------------+
//|                                          EaZigZagTradePolicy.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_EA_ZIG_ZAG_TRADE_POLICY_MQH
#define MSTNG_EA_ZIG_ZAG_TRADE_POLICY_MQH

#include <Mstng\Util\TimeUtil.mqh>
#include <MstngEaCommon\Runtime\EaProtectionPolicy.mqh>
#include <MstngEaCommon\Runtime\EaTradePolicy.mqh>
#include <MstngEaCommon\Runtime\EaZigZagTrailDecision.mqh>

/**
 * 時間足別の運用ロガーを使い、確定ZigZagによるトレイルと決済理由を共通処理する。
 * 保存用の識別子は各EAの静的なprofileで従来どおり組み立てる。
 */
template<typename LoggerType>
class EaZigZagTradePolicy : public IEaTradePolicy {
public:
    /**
     * 銘柄・マジック番号・Runに対応する運用ログを初期化する。
     */
    virtual void initialize(const string fromSymbol, const ulong fromMagic,
            const string fromRunUid) {
        this.operationLogger.initialize(fromSymbol, fromMagic, fromRunUid);
    }

    /**
     * 対象時間足の確定ZigZagと設定済みの余白からトレイル候補を求める。
     */
    virtual bool evaluateTrail(PositionSnapshot &fromPosition, Wave *fromWave,
            const double fromPipSize, const double fromTickSize, EaTrailDecision &fromResult) {
        EaZigZagTrailDecision decision;

        return decision.evaluate(fromPosition, fromWave, this.timeFrame,
            this.trailStopLossBufferPips, fromPipSize, fromTickSize, fromResult);
    }

    /**
     * 対象時間足のトレイル識別子で決済理由を判別する。
     */
    virtual string closeReason(const string fromIntent, const string fromStopLossSource,
            const string fromBrokerReason) {
        return EaProtectionPolicy::closeReason(this.label, fromIntent, fromStopLossSource, fromBrokerReason);
    }

    /**
     * 時間足別の取引実行クラス名で従来のログを記録する。
     */
    virtual void writeLog(const string fromLevel, const string fromMessage) {
        this.operationLogger.writeTradeLog(this.label + "EaTradeExecutor", fromLevel, fromMessage);
    }

protected:
    /** トレイル余白。設定を持つM5だけが初期値を変更する。 */
    double trailStopLossBufferPips;

    /**
     * 各EAの生成時に時間足を固定し、初期余白を10pipsにする。
     */
    EaZigZagTradePolicy(const ENUM_TIMEFRAMES fromTimeFrame) {
        this.timeFrame = fromTimeFrame;
        this.label = TimeUtil::convertTimeFrameToString(fromTimeFrame);
        this.trailStopLossBufferPips = 10.0;
    }

private:
    /** 確定ZigZagの判定時間足。 */
    ENUM_TIMEFRAMES timeFrame;

    /** 決済理由とログ名に使用する時間足名。 */
    string label;

    /** EA固有の保存先と識別情報を持つ運用ロガー。 */
    LoggerType operationLogger;
};

#endif // MSTNG_EA_ZIG_ZAG_TRADE_POLICY_MQH
