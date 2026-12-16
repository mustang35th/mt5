//+------------------------------------------------------------------+
//|                                    CurrencyStrengthWaitState.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_CURRENCY_STRENGTH_WAIT_STATE_MQH
#define MSTNG_CURRENCY_STRENGTH_WAIT_STATE_MQH

#include <Mstng\Indicator\ZigZagElliot\Observation\M5BarTime.mqh>
#include <Mstng\Strength\CurrencyStrengthExecutionInfo.mqh>

/**
 * 同じチャート足・M5枠での通貨強弱待機結果。
 */
enum ENUM_CURRENCY_STRENGTH_WAIT_RESULT {
    /** 必要な期間の取得が完了し、通常のアラート判定へ進める。 */
    CURRENCY_STRENGTH_WAIT_READY = 0,

    /** 固定したM5枠のデータを待っている。 */
    CURRENCY_STRENGTH_WAIT_PENDING = 1,

    /** 同じチャート足のままM5枠が変わり、その足の判定を見送る。 */
    CURRENCY_STRENGTH_WAIT_EXPIRED = 2
};

/**
 * 通貨強弱の初回対象M5を固定し、データ待ちと待機枠の終了を管理する。
 * 分析・描画・DB取得や処理済み足の更新は行わず、呼出側へ待機結果を返す。
 */
class CurrencyStrengthWaitState {
public:
    /**
     * 待機していない状態を設定する。
     */
    CurrencyStrengthWaitState() {
        this.reset();
    }

    /**
     * 対象時刻が属するM5の開始時刻を返す。入力時刻の選択は呼び出し元で行う。
     */
    static datetime getM5BarTime(const datetime fromTime) {
        return M5BarTime::getBarTime(fromTime);
    }

    /**
     * 初期化・破棄・取得完了時に、固定した対象時刻を消去する。
     */
    void reset() {
        this.gapWaitingChartBarTime = 0;
        this.gapWaitingM5BarTime = 0;
    }

    /**
     * 未処理のチャート足について、初回の対象M5を分析前に固定する。
     * 取得対象時刻がなければ現在時刻、さらに取得不能ならチャート足時刻を使う。
     * 同じ足での分析再試行では、最初に固定したM5を維持する。
     */
    void prepare(const bool fromEnabled, const datetime fromChartBarTime,
            const datetime fromLastProcessedBarTime, const CurrencyStrengthExecutionInfo &fromExecutionInfo) {
        if (fromEnabled && fromLastProcessedBarTime != fromChartBarTime
                && this.gapWaitingChartBarTime != fromChartBarTime) {
            datetime targetTime = fromExecutionInfo.targetM5BarTime;
            if (targetTime <= 0) {
                targetTime = TimeCurrent();
            }

            if (targetTime <= 0) {
                targetTime = fromChartBarTime;
            }

            this.gapWaitingChartBarTime = fromChartBarTime;
            this.gapWaitingM5BarTime = getM5BarTime(targetTime);
        }
    }

    /**
     * 必要な期間だけを同じM5枠内で再確認し、途中のM5枠へ判定を持ち越さない。
     * 方向不明や不一致でもデータ待ちでなければ、通常のアラート判定へ渡す。
     * @return 準備完了・待機中・期限切れのいずれか。
     */
    ENUM_CURRENCY_STRENGTH_WAIT_RESULT evaluate(const datetime fromChartBarTime, const datetime fromM5BarTime,
            const CurrencyStrengthExecutionInfo &fromExecutionInfo,
            const bool fromLongMediumEnabled, const bool fromMediumShortEnabled) {
        if (this.gapWaitingChartBarTime != fromChartBarTime) {
            this.reset();
        }

        if (this.gapWaitingChartBarTime == fromChartBarTime
                && this.gapWaitingM5BarTime != fromM5BarTime) {
            this.reset();

            return CURRENCY_STRENGTH_WAIT_EXPIRED;
        }

        bool isLongMediumReady = true;
        if (fromLongMediumEnabled) {
            isLongMediumReady = fromExecutionInfo.longMediumGapDirection.enabled
                && fromExecutionInfo.longMediumGapDirection.targetM5BarTime == fromM5BarTime
                && !fromExecutionInfo.longMediumGapDirection.waiting;
        }

        bool isMediumShortReady = true;
        if (fromMediumShortEnabled) {
            isMediumShortReady = fromExecutionInfo.mediumShortGapDirection.enabled
                && fromExecutionInfo.mediumShortGapDirection.targetM5BarTime == fromM5BarTime
                && !fromExecutionInfo.mediumShortGapDirection.waiting;
        }

        if (fromExecutionInfo.targetM5BarTime == fromM5BarTime
                && isLongMediumReady && isMediumShortReady) {
            this.reset();

            return CURRENCY_STRENGTH_WAIT_READY;
        }

        this.gapWaitingChartBarTime = fromChartBarTime;
        this.gapWaitingM5BarTime = fromM5BarTime;

        return CURRENCY_STRENGTH_WAIT_PENDING;
    }

private:
    /** 増減判定のデータ到着を待っているチャート足。 */
    datetime gapWaitingChartBarTime;

    /** 同じチャート足でも、取得待ちを次のM5枠へ持ち越さないための対象時刻。 */
    datetime gapWaitingM5BarTime;
};

#endif // MSTNG_CURRENCY_STRENGTH_WAIT_STATE_MQH
