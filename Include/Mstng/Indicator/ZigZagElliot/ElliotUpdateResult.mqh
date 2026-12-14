//+------------------------------------------------------------------+
//|                                           ElliotUpdateResult.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_INDICATOR_ELLIOT_UPDATE_RESULT_MQH
#define MSTNG_INDICATOR_ELLIOT_UPDATE_RESULT_MQH

/**
 * 通常版の分析更新が終了した理由。表示文言と独立して扱う。
 */
enum ElliotUpdateResult {
    updatePreparing,
    updateRetry,
    updateNormal,
    updateNewBar,
    updateRankRefreshWaiting,
    updateRankDataWaiting,
    updateRankExpired,
    updateCorrectionWaiting
};

/**
 * 分析更新の終了理由から計測の成否と既存の表示文言を決定する。
 */
class ElliotUpdateStatus {
public:
    /**
     * 通常更新と新しい足だけを正常終了として集計する。
     */
    static bool isSuccess(const ElliotUpdateResult fromResult) {
        return fromResult == updateNormal || fromResult == updateNewBar;
    }

    /**
     * LIVEのM1で同じ足の再試行を予約する待機状態を返す。待機期限終了は含めない。
     */
    static bool shouldRetryM1(const ElliotUpdateResult fromResult) {
        return fromResult == updateRankDataWaiting || fromResult == updateRankRefreshWaiting
            || fromResult == updateCorrectionWaiting;
    }

    /**
     * チャートの処理時間表示とテスター進捗に渡す文言を返す。
     */
    static string getText(const ElliotUpdateResult fromResult) {
        switch (fromResult) {
            case updatePreparing:
                return "準備中";
            case updateRetry:
                return "再試行";
            case updateNormal:
                return "通常更新";
            case updateNewBar:
                return "新しい足";
            case updateRankRefreshWaiting:
                return "順位更新待ち";
            case updateRankDataWaiting:
                return "順位データ待ち";
            case updateRankExpired:
                return "順位待機期限終了";
            case updateCorrectionWaiting:
                return "補正待ち";
        }

        return "";
    }
};

#endif // MSTNG_INDICATOR_ELLIOT_UPDATE_RESULT_MQH
