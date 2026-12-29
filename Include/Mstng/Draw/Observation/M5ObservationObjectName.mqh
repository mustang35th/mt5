//+------------------------------------------------------------------+
//|                                      M5ObservationObjectName.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_M5_OBSERVATION_OBJECT_NAME_MQH
#define MSTNG_M5_OBSERVATION_OBJECT_NAME_MQH

#include <Mstng\Draw\Observation\M5ObservationLegacyObjectName.mqh>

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
     * 数字の世代番号と、旧版の目印・ホバーを含む名前・型の組合せを確認する。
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

        if (fromType == OBJ_EDIT && (key == "SelectionTime" || key == "SelectionTimeSvr")) {
            return true;
        }

        if (fromType == OBJ_LABEL && key == "Status") {
            return true;
        }

        return M5ObservationLegacyObjectName::matches(key, fromType);
    }

private:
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
