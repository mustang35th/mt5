//+------------------------------------------------------------------+
//|                           ZigZagElliotAlertHistoryNavigation.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZIGZAG_ELLIOT_ALERT_HISTORY_NAVIGATION_MQH
#define MSTNG_ZIGZAG_ELLIOT_ALERT_HISTORY_NAVIGATION_MQH

#include <Mstng\Indicator\ZigZagElliotAlertHistory\ZigZagElliotAlertHistoryData.mqh>

/**
 * 保存アラートの検索条件・直接移動に使う入力検証と一覧検索。
 */
class ZigZagElliotAlertHistoryNavigation {
public:
    /**
     * Run・期間の入力を検証する。Runの0は最新、日付の空欄・0は無制限。
     * 出力日付はサーバー日付の午前0時。検索終了の翌日への変換はConfigで行う。
     */
    static bool parseScope(string fromRunText, string fromStartText, string fromEndText,
            long &fromRunId, datetime &fromStartDate, datetime &fromEndDate, string &fromError) {
        StringTrimLeft(fromRunText);
        StringTrimRight(fromRunText);
        fromError = "";
        fromRunId = parseId(fromRunText);
        fromStartDate = parseDateInput(fromStartText);
        fromEndDate = parseDateInput(fromEndText);
        if (fromRunId == 0 && fromRunText != "0") {
            fromError = "Run IDは0（最新）または正の整数で入力してください。";
            return false;
        }

        if (fromStartDate < 0 || fromEndDate < 0) {
            fromError = "開始日・終了日は YYYY.MM.DD（サーバー日付）、制限なしは空欄です。";
            return false;
        }

        if (fromStartDate > 0 && fromEndDate > 0 && fromStartDate > fromEndDate) {
            fromError = "開始日を終了日以前にしてください。";
            return false;
        }

        return true;
    }

    /**
     * 正の10進Alert IDを返す。不正・long範囲外は0。
     */
    static long parseId(string fromText) {
        StringTrimLeft(fromText);
        StringTrimRight(fromText);
        int length = StringLen(fromText);
        if (length == 0 || length > 19) {
            return 0;
        }

        long result = 0;
        for (int i = 0; i < length; i++) {
            int digit = (int)StringGetCharacter(fromText, i) - 48;
            if (digit < 0 || digit > 9 || result > (LONG_MAX - digit) / 10) {
                return 0;
            }

            result = result * 10 + digit;
        }

        return result;
    }

    /**
     * YYYY.MM.DD [HH:MM[:SS]]を厳密に検証する。日付のみは午前0時。不正は0。
     */
    static datetime parseTime(string fromText) {
        StringTrimLeft(fromText);
        StringTrimRight(fromText);
        int length = StringLen(fromText);
        if (length != 10 && length != 16 && length != 19) {
            return 0;
        }

        for (int i = 0; i < length; i++) {
            int character = (int)StringGetCharacter(fromText, i);
            if (i == 4 || i == 7) {
                if (character != 46) {
                    return 0;
                }
            } else if (i == 10) {
                if (character != 32) {
                    return 0;
                }
            } else if (i == 13 || i == 16) {
                if (character != 58) {
                    return 0;
                }
            } else if (character < 48 || character > 57) {
                return 0;
            }
        }

        if (length == 10) {
            fromText += " 00:00:00";
        } else if (length == 16) {
            fromText += ":00";
        }

        datetime result = StringToTime(fromText);
        if (result <= 0 || TimeToString(result, TIME_DATE | TIME_SECONDS) != fromText) {
            return 0;
        }

        return result;
    }

    /**
     * 一覧内のAlert ID一致位置を返す。対象外は-1。
     */
    static int findId(const ZigZagElliotAlertHistoryMarker &fromMarkers[], const long fromId) {
        for (int i = 0; i < ArraySize(fromMarkers); i++) {
            if (fromMarkers[i].alertId == fromId) {
                return i;
            }
        }

        return -1;
    }

    /**
     * 指定サーバー日時以降で最初の発生足を返す。同時刻は小さいAlert IDを優先。
     */
    static int findTime(const ZigZagElliotAlertHistoryMarker &fromMarkers[], const datetime fromTime) {
        int result = -1;
        for (int i = 0; i < ArraySize(fromMarkers); i++) {
            if (fromMarkers[i].barTime < fromTime) {
                continue;
            }

            if (result < 0 || fromMarkers[i].barTime < fromMarkers[result].barTime
                    || (fromMarkers[i].barTime == fromMarkers[result].barTime
                        && fromMarkers[i].alertId < fromMarkers[result].alertId)) {
                result = i;
            }
        }

        return result;
    }
private:
    /**
     * 期間欄の日付を検証する。空欄・0は無制限、不正な日付は-1。
     */
    static datetime parseDateInput(string fromText) {
        StringTrimLeft(fromText);
        StringTrimRight(fromText);
        if (fromText == "" || fromText == "0") {
            return 0;
        }

        if (StringLen(fromText) != 10) {
            return -1;
        }

        datetime result = parseTime(fromText);
        if (result == 0) {
            return -1;
        }

        return result;
    }
};

#endif
