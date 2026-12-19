//+------------------------------------------------------------------+
//|                                         ObservationLogFormat.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZZE_OBSERVATION_LOG_FORMAT_MQH
#define MSTNG_ZZE_OBSERVATION_LOG_FORMAT_MQH

/**
 * H1・M5観測の基準足名と、時刻未取得時を含む日時表記を統一する。
 */
class ObservationLogFormat {
public:
    /**
     * @return 表示・ログ用の固定基準足名。
     */
    static string getAnchorTimeFrameText(const bool fromM5) {
        if (fromM5) {
            return "M5";
        }

        return "H1";
    }

    /**
     * datetimeをログ表示用文字列へ変換する。
     *
     * @param fromDateTime 変換対象日時
     * @return 日時文字列
     */
    static string formatDateTime(const datetime fromDateTime) {
        if (fromDateTime <= 0) {
            return "";
        }

        return TimeToString(fromDateTime, TIME_DATE | TIME_SECONDS);
    }
};

#endif // MSTNG_ZZE_OBSERVATION_LOG_FORMAT_MQH
