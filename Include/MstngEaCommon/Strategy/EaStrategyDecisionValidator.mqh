//+------------------------------------------------------------------+
//|                                  EaStrategyDecisionValidator.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNGEACOMMON_STRATEGY_EASTRATEGYDECISIONVALIDATOR_MQH
#define MSTNGEACOMMON_STRATEGY_EASTRATEGYDECISIONVALIDATOR_MQH

#include <Mstng\Elliot\ElliotAll.mqh>
#include <Mstng\Signal\SignalCount.mqh>

/**
 * M5・M15・H1の判定直前に元分析の基準点を照合し、保存済みシグナル回数を復元する。
 */
class EaStrategyDecisionValidator {
public:
    /**
     * 次のシグナルを加算できる範囲か、時間足固有の設定より先に確認する。
     */
    template<typename Snapshot>
    static bool validateCount(const int fromPreviousCount, Snapshot &fromSnapshot) {
        if (fromPreviousCount < 0 || fromPreviousCount >= INT_MAX) {
            fromSnapshot.reasonCode = "SIGNAL_COUNT_INVALID";

            return false;
        }

        return true;
    }

    /**
     * 準備時の時刻と方向を照合する。M5・M15では価格と山谷も一致させる。
     * @param fromAnalysisAvailable 各戦略の必要な時間足が分析済みか。
     */
    template<typename Snapshot>
    static bool validateSnapshot(ElliotAll *fromElliotAll, Snapshot &fromSnapshot,
            const ENUM_TIMEFRAMES fromTimeFrame, const bool fromAnalysisAvailable) {
        if (!fromAnalysisAvailable || fromSnapshot.signalReferenceTime <= 0
                || fromSnapshot.reasonCode != "NOT_EVALUATED") {
            fromSnapshot.reasonCode = "ANALYSIS_UNAVAILABLE";

            return false;
        }

        ZigZagPoint *pivot = fromElliotAll.elliotCurrent.getLatestPoint2();
        if (pivot == NULL || pivot.barTime != fromSnapshot.signalReferenceTime
                || (fromTimeFrame != PERIOD_H1 && (pivot.rate != fromSnapshot.signalReferencePrice
                        || pivot.isPeak != fromSnapshot.signalReferenceIsHigh))
                || fromElliotAll.elliotCurrent.isBuy != fromSnapshot.isBuy) {
            fromSnapshot.reasonCode = "ANALYSIS_SNAPSHOT_CHANGED";

            return false;
        }

        return true;
    }

    /**
     * 補正前の基準時刻と方向に対応する回数を判定用に復元する。
     */
    template<typename Snapshot>
    static bool restoreSignalCount(SignalCount &fromSignalCount, const int fromPreviousCount,
            Snapshot &fromSnapshot) {
        if (!fromSignalCount.restoreCount(fromSnapshot.signalReferenceTime,
                fromSnapshot.isBuy, fromPreviousCount)) {
            fromSnapshot.reasonCode = "SIGNAL_COUNT_RESTORE_FAILED";

            return false;
        }

        return true;
    }
};

#endif
