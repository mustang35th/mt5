//+------------------------------------------------------------------+
//|                                M5ObservationLegacyObjectName.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_M5_OBSERVATION_LEGACY_OBJECT_NAME_MQH
#define MSTNG_M5_OBSERVATION_LEGACY_OBJECT_NAME_MQH

/**
 * 旧版が作成した保存観測マーカー・ホバーの回収対象だけを判別する。
 * 所有する世代の検証と、現行の状態欄・選択線の判定は呼出側で行う。
 */
class M5ObservationLegacyObjectName {
public:
    /**
     * 世代別接頭辞を除いた名前とオブジェクト型を照合する。
     */
    static bool matches(const string fromKey, const ENUM_OBJECT fromType) {
        if (fromType == OBJ_RECTANGLE_LABEL) {
            return fromKey == "HoverBackground";
        }

        if (fromType != OBJ_LABEL) {
            return false;
        }

        return indexed(fromKey, MARKER_PREFIX) || fromKey == "HoverTitle"
            || fromKey == "HoverTime" || fromKey == "HoverMessage"
            || fromKey == "HoverCapture" || fromKey == "HoverHint" || fromKey == "HoverStrengthTitle"
            || fromKey == "HoverStrengthStatus" || fromKey == "HoverStrengthSmall"
            || indexed(fromKey, "HoverFrame") || indexed(fromKey, "HoverStrengthHeader")
            || indexed(fromKey, "HoverStrengthLongMediumCell") || indexed(fromKey, "HoverStrengthMediumShortCell");
    }

private:
    /** 旧版で保存時刻の前に付けた識別子。 */
    static const string MARKER_PREFIX;

    /**
     * 専用名に数字だけが続くラベルを回収する。空の添字は許可しない。
     */
    static bool indexed(const string fromKey, const string fromPrefix) {
        int start = StringLen(fromPrefix);
        int end = StringLen(fromKey);
        if (start >= end || StringFind(fromKey, fromPrefix) != 0) {
            return false;
        }

        for (int i = start; i < end; i++) {
            ushort character = StringGetCharacter(fromKey, i);
            if (character < '0' || character > '9') {
                return false;
            }
        }

        return true;
    }
};

const string M5ObservationLegacyObjectName::MARKER_PREFIX = "Marker-";

#endif // MSTNG_M5_OBSERVATION_LEGACY_OBJECT_NAME_MQH
