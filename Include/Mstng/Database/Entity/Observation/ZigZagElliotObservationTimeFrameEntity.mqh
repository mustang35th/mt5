//+------------------------------------------------------------------+
//|                       ZigZagElliotObservationTimeFrameEntity.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#property copyright "Copyright 2026, MetaQuotes Ltd."
#property link      "https://www.mql5.com"

#ifndef MSTNG_DATABASE_ENTITY_ZIGZAG_ELLIOT_OBSERVATION_TF_ENTITY_MQH
#define MSTNG_DATABASE_ENTITY_ZIGZAG_ELLIOT_OBSERVATION_TF_ENTITY_MQH

#include <Mstng\Database\Entity\ZigZagElliotTimeFrameEntity.mqh>

/**
 * ZigZagElliot観測の時間足別分析スナップショット。
 *
 * 共通項目を継承し、観測固有のポイント情報と基準足を保持する。
 */
struct ZigZagElliotObservationTimeFrameEntity : public ZigZagElliotTimeFrameEntity {
    /** 観測ID。 */
    long observationId;

    /** 観測基準時間足の場合1。 */
    int isAnchorTimeFrame;

    /** 最新ポイントのバー時刻。 */
    datetime latestPointTime;

    /** 最新ポイントのバー時刻表示文字列。 */
    string latestPointTimeText;

    /** 最新ポイントのバー日本時刻。 */
    datetime latestPointJstTime;

    /** 最新ポイントのバー日本時刻表示文字列。 */
    string latestPointJstTimeText;

    /** 最新ポイントの価格。 */
    double latestPointRate;

    /** 最新ポイントが補完ポイントの場合1。 */
    int latestPointIsAdded;

    /** 最新ポイントの保存時点のバーインデックス。 */
    int latestPointBarIndex;

    /** 最新ポイントの次バー開始時刻。 */
    datetime latestPointTimeNext;

    /** 最新ポイントの波動開始からの経過本数。 */
    int latestPointWaveBarsFromStart;

    /** 最新ポイントがZigZagの山の場合1、谷の場合0。 */
    int latestPointIsPeak;

    /** 最新ポイントと前回ポイントの価格差pips。 */
    double latestPointPipsDiff;

    /** 最新ポイントのフィボナッチ・リトレースメント%。 */
    double latestPointFibonacciPercent;

    /** 最新ポイントのフィボナッチ深度ゾーンコード。 */
    int latestPointFiboDepthZone;

    /** 最新ポイントのフィボナッチ深度ゾーン表示文字列。 */
    string latestPointFiboDepthZoneLabel;

    /** 最新ポイントのフィボナッチ・エクスパンション%。 */
    double latestPointFibonacciExpansionPercent;

    /** 最新ポイントのElliottラベルがアルファベットの場合1。 */
    int latestPointIsElliotAlphabet;

    /** 最新ポイントの再分析前Elliott波動番号。 */
    int latestPointOrgElliotIndex;

    /** 最新ポイントの再分析前Elliott波動ラベル。 */
    string latestPointOrgElliotLabel;

    /** 最新ポイントが補正済みの場合1。 */
    int latestPointIsCorrect;

    /** M5観測の直前推進波で副次波がある波番号。1・3、該当なしは0。 */
    int previousMotiveSubElliotIndex;
};

#endif // MSTNG_DATABASE_ENTITY_ZIGZAG_ELLIOT_OBSERVATION_TF_ENTITY_MQH
