//+------------------------------------------------------------------+
//|                                      M5ObservationObjectName.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_M5_OBSERVATION_OBJECT_NAME_MQH
#define MSTNG_M5_OBSERVATION_OBJECT_NAME_MQH

/**
 * 保存観測の描画名を判別し、チャートに保存された旧世代だけを回収できるようにする。
 */
class M5ObservationObjectName {
public:
    /** 保存観測の世代別接頭辞。 */
    static const string PREFIX;

    /**
     * 再起動直後でも前回の起動からの経過時間だけで世代が一致しないようにする。
     */
    static string createPrefix() {
        return PREFIX + IntegerToString((long)GetTickCount64())
            + IntegerToString((long)GetMicrosecondCount() % 1000000, 6, '0') + "-";
    }

    /**
     * 保存観測専用の数字の世代番号と末尾の区切りが揃った接頭辞だけを許可する。
     */
    static bool isGenerationPrefix(const string fromPrefix) {
        int start = StringLen(PREFIX);
        int end = StringLen(fromPrefix) - 1;

        return end > start && StringFind(fromPrefix, PREFIX) == 0
            && StringGetCharacter(fromPrefix, end) == '-' && digits(fromPrefix, start, end);
    }

    /**
     * 表示足によらず、記録したM5時刻から世代接頭辞を除く目印名を作る。
     */
    static string markerKey(const datetime fromTime) {
        return MARKER_PREFIX + IntegerToString((long)fromTime);
    }

    /**
     * 現在の世代で作成した目印名から保存時刻を取得する。表記が一致しなければ0を返す。
     */
    static datetime parseMarkerTime(const string fromPrefix, const string fromName) {
        if (fromPrefix == "" || StringFind(fromName, fromPrefix + MARKER_PREFIX) != 0) {
            return 0;
        }

        datetime recordTime = (datetime)StringToInteger(StringSubstr(fromName,
            StringLen(fromPrefix) + StringLen(MARKER_PREFIX)));
        if (recordTime <= 0 || fromName != fromPrefix + markerKey(recordTime)) {
            return 0;
        }

        return recordTime;
    }

    /**
     * 数字の世代番号と、描画処理が実際に使用する名前・型の組合せを確認する。
     */
    static bool matches(const string fromName, const ENUM_OBJECT fromType) {
        int start = StringLen(PREFIX);
        int end = StringFind(fromName, "-", start);
        if (StringFind(fromName, PREFIX) != 0 || end <= start || !digits(fromName, start, end)) {
            return false;
        }

        string key = StringSubstr(fromName, end + 1);
        if (fromType == OBJ_VLINE) {
            return key == "Selection";
        }

        if (fromType == OBJ_RECTANGLE_LABEL) {
            return key == "HoverBackground";
        }

        if (fromType != OBJ_LABEL) {
            return false;
        }

        return indexed(key, MARKER_PREFIX) || key == "Status" || key == "HoverTitle"
            || key == "HoverTime" || key == "HoverMessage"
            || key == "HoverCapture" || key == "HoverHint" || key == "HoverStrengthTitle"
            || key == "HoverStrengthStatus" || key == "HoverStrengthSmall"
            || indexed(key, "HoverFrame") || indexed(key, "HoverStrengthHeader")
            || indexed(key, "HoverStrengthLongMediumCell") || indexed(key, "HoverStrengthMediumShortCell");
    }

private:
    /** 保存時刻の前に付ける目印の識別子。 */
    static const string MARKER_PREFIX;

    /**
     * 行・列番号を末尾に持つラベルを判別する。
     */
    static bool indexed(const string fromKey, const string fromPrefix) {
        return StringFind(fromKey, fromPrefix) == 0 && digits(fromKey, StringLen(fromPrefix), StringLen(fromKey));
    }

    /**
     * 指定範囲に1文字以上の数字だけがあることを確認する。
     */
    static bool digits(const string fromText, const int fromStart, const int fromEnd) {
        for (int i = fromStart; i < fromEnd; i++) {
            ushort character = StringGetCharacter(fromText, i);
            if (character < '0' || character > '9') {
                return false;
            }
        }

        return fromStart < fromEnd;
    }
};

const string M5ObservationObjectName::PREFIX = "ZzeM5Obs-";
const string M5ObservationObjectName::MARKER_PREFIX = "Marker-";

#endif // MSTNG_M5_OBSERVATION_OBJECT_NAME_MQH
