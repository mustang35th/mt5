//+------------------------------------------------------------------+
//|                                       ObservationRunSettings.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZZE_OBSERVATION_RUN_SETTINGS_MQH
#define MSTNG_ZZE_OBSERVATION_RUN_SETTINGS_MQH

/**
 * 初期化時に確定する観測DB・タイマー・保存待ちの設定。
 */
class ObservationRunSettings {
public:
    /** 観測保存先DBファイル名。 */
    string databaseFileName;

    /** 観測DBで共通フォルダを使用する場合true。 */
    bool databaseUseCommonFolder;

    /** 基準足の境界確認間隔秒。 */
    int timerSeconds;

    /** DB初期化または保存失敗後の再試行間隔秒。 */
    int databaseRetrySeconds;

    /** Snapshotキュー最大数。 */
    int queueCapacity;
};

#endif // MSTNG_ZZE_OBSERVATION_RUN_SETTINGS_MQH
