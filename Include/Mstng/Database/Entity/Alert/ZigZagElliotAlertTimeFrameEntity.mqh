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

/**
 * 通常・補正後のアラート時間足情報のデータベースレコード。
 * 分析時点の時間足別スナップショット。
 */
struct ZigZagElliotAlertTimeFrameEntity {
    /** 時間足別分析ID。 */
    long id;

    /** アラートID。 */
    long alertId;

    /** 分析時間足。 */
    int timeFrame;

    /** 分析時間足表示文字列。 */
    string timeFrameText;

    /** 上位足からの表示順。0が最上位足。 */
    int timeFrameOrder;

    /** アラートの現在時間足の場合1。 */
    int isCurrentTimeFrame;

    /** Elliott分析方向がBUYの場合1。 */
    int isBuy;

    /** Elliott分析方向表示文字列。 */
    string buySellLabel;

    /** 保持するWave数。 */
    int waveCount;

    /** 最新Waveの一覧内インデックス。 */
    int latestWaveIndex;

    /** 最新Waveが確定済みの場合1。 */
    int isWaveConfirmed;

    /** 最新Waveが推進波の場合1、修正波の場合0。 */
    int isWaveMotive;

    /** 最新Waveが上昇方向の場合1、下降方向の場合0。 */
    int isWaveUptrend;

    /** 最新Wave方向表示文字列。 */
    string waveTrendLabel;

    /** 1つ前のWaveの最終Elliottラベル。 */
    string previousLastElliotLabel;

    /** 最新Waveのポイント数。 */
    int pointCount;

    /** 最新ポイントのElliott番号。 */
    int latestElliotIndex;

    /** 最新ポイントのElliottラベル。 */
    string latestElliotLabel;

    /** 最新ポイントの下位波動番号。 */
    int latestSubElliotIndex;

    /** 最新ポイントの下位波動ラベル。 */
    string latestSubElliotLabel;

    /** 1本前の確定足始値。 */
    double previousOpen;

    /** 1本前の確定足高値。 */
    double previousHigh;

    /** 1本前の確定足安値。 */
    double previousLow;

    /** 1本前の確定足終値。 */
    double previousClose;

    /** 現在足始値。 */
    double currentOpen;

    /** 現在足高値。 */
    double currentHigh;

    /** 現在足安値。 */
    double currentLow;

    /** 現在足終値。 */
    double currentClose;

    /** フィボナッチエクスパンション価格が利用可能な場合1。 */
    int isFiboExpansionAvailable;

    /** FE61.8%価格。 */
    double fe618Price;

    /** FE100.0%価格。 */
    double fe1000Price;

    /** FE127.2%価格。 */
    double fe1272Price;

    /** FE161.8%価格。 */
    double fe1618Price;

    /** FE200.0%価格。 */
    double fe2000Price;

    /** 現在価格からFE200.0%までの距離pips。 */
    double distanceToFe2000Pips;

    /** オシレーター総合判定値。 */
    int oscillatorCount;

    /** オシレーター方向がBUYの場合1。 */
    int isOscillatorBuy;

    /** 3本ストキャスMain値の並び順コード。 */
    int stochasticMainOrder;

    /** 3本ストキャスMain値の並び順表示文字列。 */
    string stochasticMainOrderText;

    /** 3本ストキャスMain値の方向表示文字列。 */
    string stochasticMainDirectionText;

    /** 短期ストキャスクロス継続数。 */
    int stochasticShortCount;

    /** 短期ストキャスMain最新値。 */
    double stochasticShortMain;

    /** 短期ストキャスSignal最新値。 */
    double stochasticShortSignal;

    /** 中期ストキャスクロス継続数。 */
    int stochasticMiddleCount;

    /** 中期ストキャスMain最新値。 */
    double stochasticMiddleMain;

    /** 中期ストキャスSignal最新値。 */
    double stochasticMiddleSignal;

    /** 長期ストキャスクロス継続数。 */
    int stochasticLongCount;

    /** 長期ストキャスMain最新値。 */
    double stochasticLongMain;

    /** 長期ストキャスSignal最新値。 */
    double stochasticLongSignal;

    /** GMMAトレンド継続数。 */
    int gmmaTrendCount;

    /** GMMAクロス継続数。 */
    int gmmaCrossCount;

    /** EMA30現在値。 */
    double ema30;

    /** EMA60現在値。 */
    double ema60;

    /** EMA30とEMA60の距離pips。 */
    double ema30Ema60DiffPips;

    /** ATR14 pips。 */
    double atr14Pips;

    /** 値動き判定結果が利用可能な場合1。 */
    int isPriceMovementValid;

    /** 値動きレベル。0:未取得、1:静か、2:通常、3:活発。 */
    int priceMovementLevel;

    /** 値動き判定に使用した直近確定足の平均値幅pips。 */
    double priceMovementAverageRangePips;

    /** 値動き判定に使用した基準ATR pips。 */
    double priceMovementReferenceAtrPips;

    /** 直近平均値幅を基準ATRで割った活動度。 */
    double priceMovementActivityRatio;

    /** 値幅とスプレッドの比率が利用可能な場合1。 */
    int isPriceMovementSpreadValid;

    /** 直近平均値幅をスプレッドで割った倍率。 */
    double priceMovementRangeSpreadRatio;

    /** 値動き判定に使用した最新確定足の開始時刻。 */
    long priceMovementReferenceBarTime;

    /** EMA200判定の確定足終値。 */
    double ema200Close1;

    /** EMA200[1]。 */
    double ema200Shift1;

    /** EMA200比較値。 */
    double ema200Compare;

    /** EMA200傾きpips。 */
    double ema200SlopePips;

    /** Close1とEMA200[1]の距離pips。 */
    double ema200CloseDiffPips;

    /** Close1とEMA200[1]の位置関係コード。 */
    int ema200ClosePosition;

    /** EMA200傾き方向コード。 */
    int ema200SlopeDirection;

    /** EMA200上昇回数。 */
    int ema200UpCount;

    /** EMA200下降回数。 */
    int ema200DownCount;

    /** EMA200トレンド継続数。 */
    int ema200TrendCount;

    /** EMA200がBUY方向の場合1。 */
    int isEma200Buy;

    /** EMA200がSELL方向の場合1。 */
    int isEma200Sell;

    /** 時間足別の既存CSV形式スナップショット。 */
    string rawCsvText;

    /** レコード作成時刻。 */
    datetime createdAt;

    /** レコード作成時刻表示文字列。 */
    string createdAtText;

    /** 親情報の状態。NOT_APPLICABLE・UNAVAILABLE・AVAILABLE。 */
    string parentInfoStatus;

    /** 親波番号。 */
    int parentWaveIndex;

    /** 親波ラベル。 */
    string parentWaveLabel;

    /** 親方向。上昇1、下降0、同値-1。 */
    int parentIsUptrend;

    /** アラート時点の親区間値幅pips。 */
    double parentPipsDiff;

    /** 比率の状態。NOT_APPLICABLE・UNAVAILABLE・AVAILABLE。 */
    string parentRatioStatus;

    /** 親比率の種別FまたはFE。 */
    string parentRatioType;

    /** 親比率%。 */
    double parentRatio;

    /** 親起点のサーバー時刻。 */
    datetime parentStartTime;

    /** アラート時点の親終点サーバー時刻。 */
    datetime parentEndTime;

    /** 親起点価格。 */
    double parentStartRate;

    /** 親終点価格。 */
    double parentEndRate;
};

#endif // MSTNG_DATABASE_ENTITY_ZZ_ELLIOT_ALERT_TF_ENTITY_MQH
