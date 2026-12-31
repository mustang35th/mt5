//+------------------------------------------------------------------+
//|                             ZigZagElliotAlertTimeFrameEntity.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

// 自動生成元: Scripts/Mstng/Database/Mapping/Alert/AlertTimeFrame.csv
// generate_alert_mappings.py で再生成する。

#property copyright "Copyright 2026, MetaQuotes Ltd."
#property link      "https://www.mql5.com"

#ifndef MSTNG_DATABASE_ENTITY_ZZ_ELLIOT_ALERT_TF_ENTITY_MQH
#define MSTNG_DATABASE_ENTITY_ZZ_ELLIOT_ALERT_TF_ENTITY_MQH

#include <Mstng\Database\Entity\ZigZagElliotTimeFrameEntity.mqh>

/**
 * 通常・補正後のアラート時間足情報のデータベースレコード。
 * 分析時点の時間足別スナップショット。
 */
struct ZigZagElliotAlertTimeFrameEntity : public ZigZagElliotTimeFrameEntity {
    /** アラートID。 */
    long alertId;

    /** アラートの現在時間足の場合1。 */
    int isCurrentTimeFrame;

    /** 時間足別の既存CSV形式スナップショット。 */
    string rawCsvText;
};

#endif // MSTNG_DATABASE_ENTITY_ZZ_ELLIOT_ALERT_TF_ENTITY_MQH
