//+------------------------------------------------------------------+
//|                                      M5ObservationReadSource.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_M5_OBSERVATION_READ_SOURCE_MQH
#define MSTNG_M5_OBSERVATION_READ_SOURCE_MQH

/**
 * 1回の観測読込に使用する参照先。設定Runと前回解決したRunを区別する。
 */
struct M5ObservationReadSource {
    /** 対象銘柄。 */
    string symbol;

    /** LIVEまたはTESTER。 */
    string mode;

    /** 参照サーバー。 */
    string server;

    /** 設定Run。0は最新の対象Runに追従する。 */
    long runId;

    /** 観測DBのファイル名。 */
    string fileName;

    /** 共通フォルダーを参照する場合true。 */
    bool useCommonFolder;

    /** 同じモードの補正DBのファイル名。 */
    string correctionFile;
};

#endif // MSTNG_M5_OBSERVATION_READ_SOURCE_MQH
