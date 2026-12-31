//+------------------------------------------------------------------+
//|                                          ElliotSnapshotValue.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ELLIOT_SNAPSHOT_VALUE_MQH
#define MSTNG_ELLIOT_SNAPSHOT_VALUE_MQH

#include <Mstng\Util\TimeUtil.mqh>


/**
 * アラートと観測で共通のDB保存用の値に変換する。
 */
class ElliotSnapshotValue {
public:
    /**
     * DB保存時刻を取得する。取引時刻が無効なら分析時のサーバー時刻、端末時刻の順に補う。
     */
    static datetime getCreatedAt(const datetime fromServerTime) {
        datetime createdAt = TimeCurrent();

        if (createdAt <= 0) {
            createdAt = fromServerTime;
        }

        if (createdAt <= 0) {
            createdAt = TimeLocal();
        }

        return createdAt;
    }

    /**
     * datetimeをDB確認用文字列へ変換する。
     *
     * @param fromDateTime 変換対象日時
     * @return 日時文字列。未設定の場合は空文字列
     */
    static string formatDateTime(const datetime fromDateTime) {
        return TimeUtil::formatDateTimeOrEmpty(fromDateTime);
    }

    /**
     * DB保存用文字列のNULLを空文字列へ変換する。
     *
     * @param fromText 対象文字列
     * @return NULLの場合は空文字列、それ以外は元の文字列
     */
    static string normalizeText(const string fromText) {
        if (fromText == NULL) {
            return "";
        }

        return fromText;
    }

    /**
     * bool値をDB保存用整数へ変換する。
     *
     * @param fromValue 変換対象値
     * @return trueの場合1、falseの場合0
     */
    static int boolToInteger(const bool fromValue) {
        if (fromValue) {
            return 1;
        }

        return 0;
    }
};

#endif
