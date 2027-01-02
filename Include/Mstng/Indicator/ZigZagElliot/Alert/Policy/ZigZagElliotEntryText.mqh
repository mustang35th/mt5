//+------------------------------------------------------------------+
//|                                        ZigZagElliotEntryText.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZIG_ZAG_ELLIOT_ENTRY_TEXT_MQH
#define MSTNG_ZIG_ZAG_ELLIOT_ENTRY_TEXT_MQH

#include <Mstng\ExpertAdvisor\Alert\Mtf3In3AlertResult.mqh>
#include <Mstng\Util\TimeUtil.mqh>

/**
 * 通常版のM1・M5判定とMonitorの説明に使う条件名。
 */
class ZigZagElliotEntryText {
public:
    /**
     * 主波の上位足と判定足を順に返す。
     */
    static string wavePair(const ENUM_TIMEFRAMES fromFrame) {
        if (fromFrame == PERIOD_M5) {
            return "M15/M5";
        }

        return "M5/M1";
    }

    /**
     * 波動条件の通過理由を返す。
     */
    static string waveRule(const ENUM_TIMEFRAMES fromFrame) {
        return wavePair(fromFrame) + " 主波1・3・5";
    }

    /**
     * 見出しと明細で同じGMMA条件を案内する。
     */
    static string gmmaRule(const ENUM_TIMEFRAMES fromFrame, const bool fromTrend) {
        string name = "クロス";
        if (fromTrend) {
            name = "トレンド";
        }

        return TimeUtil::convertTimeFrameToString(fromFrame) + "のGMMA" + name + "。BUYは＋2以上、SELLは−2以下です。";
    }

    /**
     * 最初に止まった条件を返す。通過時は空文字。
     */
    static string reason(const ENUM_TIMEFRAMES fromFrame, const Mtf3In3JudgeStep fromStep) {
        string label = TimeUtil::convertTimeFrameToString(fromFrame);
        switch (fromStep) {
            case MTF3IN3_JUDGE_SPREAD:
                return "スプレッド超過";
            case MTF3IN3_JUDGE_WAVE_DIRECTION:
                return label + "波方向不一致";
            case MTF3IN3_JUDGE_ANALYSIS_DIRECTION:
            case MTF3IN3_JUDGE_DIRECTION_ALIGNMENT:
                return "時間足の方向不一致";
            case MTF3IN3_JUDGE_ZIGZAG:
                return label + " ZigZag追加中";
            case MTF3IN3_JUDGE_WAVE:
                return "D1方向・" + wavePair(fromFrame) + "波動未達";
            case MTF3IN3_JUDGE_GMMA_TREND:
                return label + " GMMAトレンド未達";
            case MTF3IN3_JUDGE_GMMA_CROSS:
                return label + " GMMAクロス未達";
            case MTF3IN3_JUDGE_EMA200:
                return "H1 EMA200方向未達・取得不可";
            case MTF3IN3_JUDGE_H4_EMA200_MISMATCH:
                return "H4 EMA200が逆方向";
            case MTF3IN3_JUDGE_H4_EMA200_NONE:
                return "H4 EMA200方向なし";
            case MTF3IN3_JUDGE_H4_EMA200_UNAVAILABLE:
                return "H4 EMA200取得不可";
            case MTF3IN3_JUDGE_NOT_EVALUATED:
                return label + "判定未実行";
            default:
                return "";
        }
    }
};

#endif // MSTNG_ZIG_ZAG_ELLIOT_ENTRY_TEXT_MQH
