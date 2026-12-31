//+------------------------------------------------------------------+
//|                                     AlertCorrectionTimeFrame.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ALERT_CORRECTION_TIME_FRAME_MQH
#define MSTNG_ALERT_CORRECTION_TIME_FRAME_MQH

/**
 * アラートの保存・読込・ライブ表示で許可する方向補正の組合せ。
 * 用途固有の表示対象や補正データの整合性は呼出元で確認する。
 */
class AlertCorrectionTimeFrame {
public:
    /**
     * 現在足ごとに許可した上位足かを確認する。
     */
    static bool isAllowed(const int fromCurrentTimeFrame, const int fromCorrectionTimeFrame) {
        if (fromCurrentTimeFrame == PERIOD_H1 || fromCurrentTimeFrame == PERIOD_M15) {
            return fromCorrectionTimeFrame == PERIOD_D1 || fromCorrectionTimeFrame == PERIOD_H4
                || (fromCurrentTimeFrame == PERIOD_M15 && fromCorrectionTimeFrame == PERIOD_H1);
        }

        return (fromCurrentTimeFrame == PERIOD_M5 || fromCurrentTimeFrame == PERIOD_M1)
            && (fromCorrectionTimeFrame == PERIOD_D1 || fromCorrectionTimeFrame == PERIOD_H4 || fromCorrectionTimeFrame == PERIOD_H1
                || fromCorrectionTimeFrame == PERIOD_M15);
    }

    /**
     * 2足は対象範囲内の異なる時間足を上位から指定する。
     */
    static bool isPair(const int fromCurrent, const int fromFirst, const int fromSecond) {
        return isAllowed(fromCurrent, fromFirst) && isAllowed(fromCurrent, fromSecond)
            && fromFirst > fromSecond;
    }

    /**
     * 1足または2足の補正対象を上位足から並べる。
     */
    static string label(const int fromFirst, const int fromSecond = PERIOD_CURRENT) {
        string text = StringSubstr(EnumToString((ENUM_TIMEFRAMES)fromFirst), 7);
        if (fromSecond != PERIOD_CURRENT) {
            text += "+" + StringSubstr(EnumToString((ENUM_TIMEFRAMES)fromSecond), 7);
        }

        return text;
    }

    /**
     * 既存の採用アラート文字列に保存する2足補正の識別子。
     */
    static string pairSuffix(const int fromFirst, const int fromSecond) {
        return " [" + label(fromFirst, fromSecond) + "補正]";
    }

    /**
     * 2足補正は履歴の復元にも使う表記、1足補正は各判定の表示形式で返す。
     */
    static string chartSuffix(const int fromFirst, const int fromSecond, const bool fromCompact) {
        if (fromSecond != PERIOD_CURRENT) {
            return pairSuffix(fromFirst, fromSecond);
        }

        if (fromCompact) {
            return " [" + label(fromFirst) + "C]";
        }

        return " [" + label(fromFirst) + "補正]";
    }

    /**
     * 旧記録は1足扱い。上位側と末尾が一致する組のみを復元し、方向差は明細で別途検査する。
     */
    static ENUM_TIMEFRAMES secondFromText(const int fromCurrent, const int fromFirst, const string fromText) {
        ENUM_TIMEFRAMES candidates[] = {PERIOD_H4, PERIOD_H1, PERIOD_M15};
        for (int i = 0; i < ArraySize(candidates); i++) {
            if (!isPair(fromCurrent, fromFirst, candidates[i])) {
                continue;
            }

            string suffix = pairSuffix(fromFirst, candidates[i]);
            int start = StringLen(fromText) - StringLen(suffix);
            if (start >= 0 && StringSubstr(fromText, start) == suffix) {
                return candidates[i];
            }
        }

        return PERIOD_CURRENT;
    }
};

#endif // MSTNG_ALERT_CORRECTION_TIME_FRAME_MQH
