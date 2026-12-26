//+------------------------------------------------------------------+
//|                                   M5ObservationDisplayStatus.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_INDICATOR_M5_OBSERVATION_DISPLAY_STATUS_MQH
#define MSTNG_INDICATOR_M5_OBSERVATION_DISPLAY_STATUS_MQH

#include <Mstng\Database\Query\ZigZagElliotM5ObservationHistoryData.mqh>
#include <Mstng\Draw\Observation\M5ObservationMarkerSymbol.mqh>
#include <Mstng\Util\TimeUtil.mqh>

/**
 * 保存観測の表示を解除し、再取得を待つ理由。
 */
enum ENUM_M5_OBSERVATION_RECOVERY {
    M5_OBSERVATION_WAIT_RANGE,
    M5_OBSERVATION_WAIT_CHART,
    M5_OBSERVATION_WAIT_PREVIOUS,
    M5_OBSERVATION_WAIT_DISPLAY,
    M5_OBSERVATION_WAIT_DATABASE
};

/**
 * 保存M5観測の読込結果・準備待ち・失敗を表示用の文言に変換する。
 */
class M5ObservationDisplayStatus {
public:
    /**
     * 保存Run・件数・表示足と範囲制限から、読込完了時の状態文を組み立てる。
     */
    static string build(const string fromMode, const long fromRunId, const int fromMatchedCount,
            const int fromSupplementedCount, const ENUM_TIMEFRAMES fromTimeFrame, const bool fromLimited) {
        string result = "M5保存 " + fromMode + " Run " + IntegerToString(fromRunId)
            + " / " + IntegerToString(fromMatchedCount) + "件（補完" + IntegerToString(fromSupplementedCount)
            + "件） ";
        if (showM5ObservationMarkers) {
            result += M5ObservationMarkerSymbol::legend();
        } else {
            result += "クリック時点 / 足を選択して更新";
        }
        if (fromRunId <= 0) {
            result = "M5観測：銘柄・サーバー・モードが一致する記録なし";
        }
        if (fromTimeFrame > PERIOD_M5) {
            result += " / " + TimeUtil::convertTimeFrameToString(fromTimeFrame) + "足の開始時刻で照合";
        }
        if (fromLimited) {
            result += "（選択付近の最大" + IntegerToString(M5_OBSERVATION_MAX_SLOTS) + "枠まで）";
        }

        return result;
    }

    /**
     * 復旧理由に対応する表示文を返す。DB読込失敗時は取得したエラーを引き継ぐ。
     */
    static string recoveryMessage(const ENUM_M5_OBSERVATION_RECOVERY fromReason, const string fromError) {
        switch (fromReason) {
            case M5_OBSERVATION_WAIT_RANGE:
                return loadingRange();
            case M5_OBSERVATION_WAIT_PREVIOUS:
                return waitingIncremental();
            case M5_OBSERVATION_WAIT_DATABASE:
                return readFailed(fromError);
            case M5_OBSERVATION_WAIT_CHART:
                return waitingChart();
            case M5_OBSERVATION_WAIT_DISPLAY:
                return waitingDisplay();
        }

        return "";
    }

    /**
     * 読込待ちの表示を返す。
     */
    static string waiting() {
        if (!showM5ObservationMarkers) {
            return "M5保存：ローソク足クリックで読込";
        }

        return "M5観測：読込待ち";
    }

    /**
     * 表示範囲を読込中の表示を返す。
     */
    static string loadingRange() {
        return "M5観測：表示範囲を読込中";
    }

    /**
     * チャート履歴の準備待ちの表示を返す。
     */
    static string waitingChart() {
        return "M5観測：チャート履歴の準備待ち";
    }

    /**
     * 差分表示の準備待ちの表示を返す。
     */
    static string waitingIncremental() {
        return "M5観測：差分表示の準備待ち";
    }

    /**
     * 表示用チャート履歴の準備待ちの表示を返す。
     */
    static string waitingDisplay() {
        return "M5観測：表示用チャート履歴の準備待ち";
    }

    /**
     * 読取失敗時はDB側の理由をそのまま残す。
     */
    static string readFailed(const string fromError) {
        return "M5観測：読取失敗 " + fromError;
    }
};

#endif // MSTNG_INDICATOR_M5_OBSERVATION_DISPLAY_STATUS_MQH
