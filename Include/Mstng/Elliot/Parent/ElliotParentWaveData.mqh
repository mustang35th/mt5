//+------------------------------------------------------------------+
//|                                         ElliotParentWaveData.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ELLIOT_PARENT_WAVE_DATA_MQH
#define MSTNG_ELLIOT_PARENT_WAVE_DATA_MQH

/**
 * チャート表示と観測保存で共有する、同じ時間足の親波区間。
 */
struct ElliotParentWaveData {
    /** 親区間を取得できた場合true。 */
    bool hasParentWave;

    /** 親比率を算出できた場合true。 */
    bool hasParentRatio;

    /** 親波番号。 */
    int parentWaveIndex;

    /** 親波ラベル。 */
    string parentWaveLabel;

    /** 上昇1、下降0、同値または未取得は-1。 */
    int parentIsUptrend;

    /** 親区間の起点サーバー時刻。 */
    datetime parentStartTime;

    /** 観測時点の親区間終点サーバー時刻。 */
    datetime parentEndTime;

    /** 起点価格。 */
    double parentStartRate;

    /** 終点価格。 */
    double parentEndRate;

    /** 親区間の値幅pips。 */
    double parentPipsDiff;

    /** 比較元の親区間に対する比率%。 */
    double parentRatio;

};

#endif // MSTNG_ELLIOT_PARENT_WAVE_DATA_MQH
