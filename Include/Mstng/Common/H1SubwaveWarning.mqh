//+------------------------------------------------------------------+
//|                                             H1SubwaveWarning.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_H1_SUBWAVE_WARNING_MQH
#define MSTNG_H1_SUBWAVE_WARNING_MQH

#include <Mstng\Util\StringUtil.mqh>

/**
 * 通常版の表示とメールで共有するH1副次波の注意。売買判定には使用しない。
 */
class H1SubwaveWarning {
public:
    /**
     * エントリー対象足のうちH1副次波を確認する足だけを返す。
     */
    static bool isTarget(const int fromTimeFrame) {
        return fromTimeFrame == PERIOD_M1 || fromTimeFrame == PERIOD_M5 || fromTimeFrame == PERIOD_M15;
    }

    /**
     * 最新の副次波が上限を超えている場合に番号を返す。欠損・不整合は対象外。
     * 保存観測・保存補正の表示データがラベルのみの場合は既存のローマ数字表記で照合する。
     */
    static int warningIndex(const int fromIndex, const string fromLabel) {
        if (StringLen(fromLabel) == 0) {
            return 0;
        }

        if (fromIndex == -1) {
            for (int i = 1; i <= 99; i++) {
                if (StringUtil::toRoman(i) == fromLabel) {
                    if (i > limit) {
                        return i;
                    }

                    return 0;
                }
            }

            return 0;
        }

        if (fromIndex > limit && StringUtil::toRoman(fromIndex) == fromLabel) {
            return fromIndex;
        }

        return 0;
    }

    /**
     * パネルとメールに共通の注意基準を返す。
     */
    static string thresholdText() {
        return StringUtil::toRoman(limit) + "超";
    }

private:
    /** 注意を出さない最大の副次波番号。 */
    static const int limit;
};

const int H1SubwaveWarning::limit = 5;

#endif // MSTNG_H1_SUBWAVE_WARNING_MQH
