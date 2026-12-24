//+------------------------------------------------------------------+
//|                                            EaTrailController.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNGEACOMMON_RUNTIME_EATRAILCONTROLLER_MQH
#define MSTNGEACOMMON_RUNTIME_EATRAILCONTROLLER_MQH

/**
 * M5・M15の新規バーで保有ポジションのトレイルを一度だけ評価する。
 * エントリー判定の回数や再試行状態は変更しない。
 */
template<typename Snapshot>
class EaTrailController {
public:
    /**
     * 起動時点のバーを観測済みにし、次のバーから評価する。
     */
    void initialize(const string fromSymbol, const ENUM_TIMEFRAMES fromPeriod) {
        this.symbolName = fromSymbol;
        this.timeFrame = fromPeriod;
        this.lastTrailObservedBar = iTime(this.symbolName, this.timeFrame, 0);
    }

    /**
     * 親巡回で保有がなかった足を記録し、同一足の新規取引へ遡って適用しない。
     */
    void observe(const datetime fromBar) {
        if (fromBar > 0) {
            this.lastTrailObservedBar = fromBar;
        }
    }

    /**
     * 起動時や処理済みの足を巡回候補から外す。
     */
    bool isPending(const datetime fromBar) const {
        return fromBar > 0 && fromBar != this.lastTrailObservedBar;
    }

    /**
     * 分析中に基準足が変わったら候補を破棄し、分析失敗時は理由を実行部へ渡す。
     */
    template<typename Strategy, typename Executor>
    void processTrail(const datetime fromBarTime, Strategy &fromStrategy, Executor &fromExecutor) {
        if (fromBarTime <= 0 || fromBarTime == this.lastTrailObservedBar) {
            return;
        }

        this.lastTrailObservedBar = fromBarTime;
        if (!fromExecutor.isTrailEligible(fromBarTime)) {
            return;
        }

        Snapshot snapshot;
        if (fromStrategy.analyzeForTrail(snapshot)) {
            if (snapshot.barTime != fromBarTime
                    || iTime(this.symbolName, this.timeFrame, 0) != fromBarTime) {
                return;
            }

            fromExecutor.evaluateTrail(fromBarTime, fromStrategy.getWave());
        } else {
            fromExecutor.evaluateTrail(fromBarTime, NULL, fromStrategy.getLastError());
        }

        fromExecutor.processPending(fromBarTime);
    }

private:
    /** 対象シンボル。 */
    string symbolName;

    /** 足変更を確認する基準足。 */
    ENUM_TIMEFRAMES timeFrame;

    /** 評価対象外のバーを含め、最後に観測した基準足の開始時刻。 */
    datetime lastTrailObservedBar;
};

#endif
