//+------------------------------------------------------------------+
//|                                         ElliotTimeFrameRange.mqh |
//|                                  Copyright 2025, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#property copyright "Copyright 2025, MetaQuotes Ltd."
#property link      "https://www.mql5.com"

#ifndef ELLIOT_TIME_FRAME_RANGE_MQH
#define ELLIOT_TIME_FRAME_RANGE_MQH

/**
 * Elliott分析で使用する時間足範囲を生成するクラス。
 */
class ElliotTimeFrameRange {
public:
    /**
     * 対応時間足の数を返す。
     */
    static int size() {
        return 8;
    }

    /**
     * MN1からM1までの共通順序で時間足を取得する。
     */
    static ENUM_TIMEFRAMES at(const int fromIndex) {
        static ENUM_TIMEFRAMES supportedTimeFrames[] = {
            PERIOD_MN1,
            PERIOD_W1,
            PERIOD_D1,
            PERIOD_H4,
            PERIOD_H1,
            PERIOD_M15,
            PERIOD_M5,
            PERIOD_M1
        };

        if (fromIndex < 0 || fromIndex >= ArraySize(supportedTimeFrames)) {
            return PERIOD_CURRENT;
        }

        return supportedTimeFrames[fromIndex];
    }

    /**
     * 共通順序での位置を返す。未対応の時間足は-1とする。
     */
    static int indexOf(const ENUM_TIMEFRAMES fromTimeFrame) {
        for (int i = 0; i < ElliotTimeFrameRange::size(); i++) {
            if (ElliotTimeFrameRange::at(i) == fromTimeFrame) {
                return i;
            }
        }

        return -1;
    }

    /**
     * MN1から指定足までの行数を返す。対象外の時間足では0行。
     */
    static int countThrough(const ENUM_TIMEFRAMES fromTimeFrame) {
        return ElliotTimeFrameRange::indexOf(fromTimeFrame) + 1;
    }

    /**
     * 補正時に元分析と保存行の双方で必要なMN1から現在足までの件数を返す。
     * 補正対象外の時間足では0件とする。
     */
    static int correctionCount(const int fromCurrentTimeFrame) {
        if (fromCurrentTimeFrame != PERIOD_H1 && fromCurrentTimeFrame != PERIOD_M15
                && fromCurrentTimeFrame != PERIOD_M5 && fromCurrentTimeFrame != PERIOD_M1) {
            return 0;
        }

        return ElliotTimeFrameRange::indexOf((ENUM_TIMEFRAMES)fromCurrentTimeFrame) + 1;
    }

    /**
     * MN1はEMA60の現在値と前値、他の足はEMA200の参照位置と余裕分を含む本数を返す。
     */
    static int requiredBars(const ENUM_TIMEFRAMES fromTimeFrame) {
        if (fromTimeFrame == PERIOD_MN1) {
            return 61;
        }

        return 206;
    }

    /**
     * 開始時間足から現在時間足までの時間足一覧を生成する。
     *
     * @param fromStartTimeFrame 開始時間足
     * @param fromCurrentTimeFrame 現在時間足
     * @param fromTimeFrames 対象時間足一覧の格納先
     * @return 対応する正しい範囲の場合true
     */
    static bool build(
        ENUM_TIMEFRAMES fromStartTimeFrame,
        ENUM_TIMEFRAMES fromCurrentTimeFrame,
        ENUM_TIMEFRAMES &fromTimeFrames[]
    ) {
        ArrayResize(fromTimeFrames, 0);

        int startIndex = ElliotTimeFrameRange::indexOf(fromStartTimeFrame);
        int currentIndex = ElliotTimeFrameRange::indexOf(fromCurrentTimeFrame);

        if (startIndex < 0 || currentIndex < 0) {
            return false;
        }

        if (startIndex > currentIndex) {
            return false;
        }

        int targetCount = currentIndex - startIndex + 1;
        ArrayResize(fromTimeFrames, targetCount);

        for (int i = 0; i < targetCount; i++) {
            fromTimeFrames[i] = ElliotTimeFrameRange::at(startIndex + i);
        }

        return true;
    }
};

#endif
