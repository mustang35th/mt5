//+------------------------------------------------------------------+
//|                                        ElliotAlertObjectName.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DRAW_ELLIOT_ALERT_OBJECT_NAME_MQH
#define MSTNG_DRAW_ELLIOT_ALERT_OBJECT_NAME_MQH

/**
 * 保存アラートと通常描画で共有する名前の構成要素。
 * 描画元別の所有接頭辞や既存のオブジェクト名は呼び出し側で維持する。
 */
class ElliotAlertObjectName {
public:
    /** 保存アラートの世代別接頭辞。 */
    static const string DB_PREFIX;

    /** 保存ラベルの種別。 */
    static const string MARKER;

    /** 保存ラベルの引出線の種別。 */
    static const string LINK;

    /** 保存ENTRY縦線の種別。 */
    static const string ENTRY;

    /** 通常アラート矢印の固定名部分。 */
    static const string LIVE_ARROW;

    /** 通常ラベルの固定名部分。 */
    static const string LIVE_TEXT;

    /** 通常ENTRY縦線の固定名部分。 */
    static const string LIVE_ENTRY;

    /**
     * 通常・保存のENTRY縦線を同じ時間足・売買方向・発生足で照合する。
     */
    static string lineKey(const ENUM_TIMEFRAMES fromTimeFrame, const string fromSide, const datetime fromBarTime) {
        return IntegerToString((int)fromTimeFrame) + fromSide + IntegerToString((long)fromBarTime);
    }

    /**
     * クリック名から照合用のキーを取り出す。保存と通常の縦線は同じ種別として扱う。
     * @param fromKey 接頭辞を除いた文字列。数値化せず完全一致で比較する。
     * @return 保存IDはMARKER、通常ラベルはLIVE_TEXT、縦線はENTRY、対象外は空文字。
     */
    static string resolveClick(const string fromName, const string fromSavedPrefix,
            const string fromLivePrefix, string &fromKey) {
        if (extractKey(fromName, fromSavedPrefix + MARKER, fromKey)
                || extractKey(fromName, fromSavedPrefix + LINK, fromKey)) {
            return MARKER;
        }

        if (extractKey(fromName, fromSavedPrefix + ENTRY, fromKey)
                || extractKey(fromName, fromLivePrefix + LIVE_ENTRY, fromKey)) {
            return ENTRY;
        }

        if (extractKey(fromName, fromLivePrefix + LIVE_TEXT, fromKey)) {
            return LIVE_TEXT;
        }

        fromKey = "";

        return "";
    }

private:
    /**
     * 接頭辞が一致し、後ろに照合用の文字列が存在する場合だけ取り出す。
     */
    static bool extractKey(const string fromName, const string fromPrefix, string &fromKey) {
        if (StringFind(fromName, fromPrefix) != 0 || StringLen(fromName) <= StringLen(fromPrefix)) {
            return false;
        }

        fromKey = StringSubstr(fromName, StringLen(fromPrefix));

        return true;
    }
};

const string ElliotAlertObjectName::DB_PREFIX = "ZzeDbAlert-";
const string ElliotAlertObjectName::MARKER = "Marker-";
const string ElliotAlertObjectName::LINK = "MarkerLink-";
const string ElliotAlertObjectName::ENTRY = "EntryLine-";
const string ElliotAlertObjectName::LIVE_ARROW = "ArrowMTF_3in3";
const string ElliotAlertObjectName::LIVE_TEXT = "TextMTF_3in3";
const string ElliotAlertObjectName::LIVE_ENTRY = "EntryLineMTF3in3";

#endif // MSTNG_DRAW_ELLIOT_ALERT_OBJECT_NAME_MQH
