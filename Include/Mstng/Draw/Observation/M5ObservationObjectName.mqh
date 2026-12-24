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
     * 数字の世代番号と、描画処理が実際に使用する名前・型の組合せを確認する。
     */
    static bool matches(const string fromName, const ENUM_OBJECT fromType) {
        int start = StringLen(PREFIX);
        int end = StringFind(fromName, "-", start);
        if (StringFind(fromName, PREFIX) != 0 || end <= start || !digits(fromName, start, end)) {
            return false;
        }

        string key = StringSubstr(fromName, end + 1);
        if (fromType == OBJ_RECTANGLE_LABEL) {
            return key == "HoverBackground";
        }

        if (fromType != OBJ_LABEL) {
            return false;
        }

        if (StringFind(key, "Marker-") == 0) {
            return digits(key, StringLen("Marker-"), StringLen(key));
        }

        return key == "Status" || key == "HoverTitle" || key == "HoverTime" || key == "HoverMessage"
            || key == "HoverCapture" || key == "HoverHint" || key == "HoverStrengthTitle"
            || key == "HoverStrengthStatus" || key == "HoverStrengthSmall"
            || indexed(key, "HoverFrame") || indexed(key, "HoverStrengthHeader")
            || indexed(key, "HoverStrengthLongMediumCell") || indexed(key, "HoverStrengthMediumShortCell");
    }

private:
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

#endif // MSTNG_M5_OBSERVATION_OBJECT_NAME_MQH
