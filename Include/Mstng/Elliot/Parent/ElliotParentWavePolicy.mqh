//+------------------------------------------------------------------+
//|                                       ElliotParentWavePolicy.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ELLIOT_PARENT_WAVE_POLICY_MQH
#define MSTNG_ELLIOT_PARENT_WAVE_POLICY_MQH

/**
 * 親波の比較区間・比率種別と、保存値を復元できる条件を管理する。
 */
class ElliotParentWavePolicy {
public:
    /**
     * 比較なしは0、直前の親区間は1、二つ前は2を返す。
     */
    static int referenceOffset(const long fromIndex) {
        if (fromIndex <= 1) {
            return 0;
        }

        if (fromIndex % 2 == 0) {
            return 1;
        }

        return 2;
    }

    /**
     * 比較対象がない場合、比率種別は保存しない。
     */
    static string ratioType(const long fromIndex) {
        int offset = referenceOffset(fromIndex);
        if (offset == 0) {
            return "";
        }

        if (offset == 1) {
            return "F";
        }

        return "FE";
    }

    /**
     * 親波番号が正の整数で格納できるか確認する。
     */
    static bool validIndex(const long fromIndex) {
        return fromIndex >= 1 && fromIndex <= INT_MAX;
    }

    /**
     * 方向の同値・下降・上昇だけを許可する。
     */
    static bool validDirection(const long fromDirection) {
        return fromDirection >= -1 && fromDirection <= 1;
    }

    /**
     * 親波の開始・終了時刻が時系列順か確認する。
     */
    static bool validPeriod(const datetime fromStart, const datetime fromEnd) {
        return fromStart > 0 && fromEnd > fromStart;
    }

    /**
     * 親波の始点と終点の価格を確認する。
     */
    static bool validRates(const double fromStart, const double fromEnd) {
        return fromStart > 0.0 && fromEnd > 0.0;
    }
};

#endif // MSTNG_ELLIOT_PARENT_WAVE_POLICY_MQH
