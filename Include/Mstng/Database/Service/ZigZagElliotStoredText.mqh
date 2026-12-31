//+------------------------------------------------------------------+
//|                                       ZigZagElliotStoredText.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZIG_ZAG_ELLIOT_STORED_TEXT_MQH
#define MSTNG_ZIG_ZAG_ELLIOT_STORED_TEXT_MQH

#include <Mstng\Database\Entity\ZigZagElliotTimeFrameEntity.mqh>

/**
 * 保存前に未設定の文字列だけを空文字へ統一する。
 */
class ZigZagElliotStoredText {
public:
    /**
     * 通常の文字列は空白も含めてそのまま保持する。
     */
    static string normalizeText(const string fromText) {
        if (fromText == NULL) {
            return "";
        }

        return fromText;
    }

    /**
     * アラートと観測が共用する時間足の文字列を正規化する。
     */
    static void normalizeTimeFrame(ZigZagElliotTimeFrameEntity &fromEntity) {
        fromEntity.timeFrameText = normalizeText(fromEntity.timeFrameText);
        fromEntity.buySellLabel = normalizeText(fromEntity.buySellLabel);
        fromEntity.waveTrendLabel = normalizeText(fromEntity.waveTrendLabel);
        fromEntity.previousLastElliotLabel = normalizeText(fromEntity.previousLastElliotLabel);
        fromEntity.latestElliotLabel = normalizeText(fromEntity.latestElliotLabel);
        fromEntity.latestSubElliotLabel = normalizeText(fromEntity.latestSubElliotLabel);
        fromEntity.stochasticMainOrderText = normalizeText(fromEntity.stochasticMainOrderText);
        fromEntity.stochasticMainDirectionText = normalizeText(fromEntity.stochasticMainDirectionText);
        fromEntity.createdAtText = normalizeText(fromEntity.createdAtText);
    }
};

#endif // MSTNG_ZIG_ZAG_ELLIOT_STORED_TEXT_MQH
