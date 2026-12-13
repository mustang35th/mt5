//+------------------------------------------------------------------+
//|                             ZigZagElliotAlertHistoryJudgment.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZIGZAG_ELLIOT_ALERT_HISTORY_JUDGMENT_MQH
#define MSTNG_ZIGZAG_ELLIOT_ALERT_HISTORY_JUDGMENT_MQH

#include <Mstng\Indicator\ZigZagElliotAlertHistory\ZigZagElliotAlertHistoryData.mqh>

/**
 * 保存された最終判定と採用分析の値を、再判定せず詳細表示へ変換する。
 * 個別合否が保存されていない指標は、基本判定の通過から合格を推定しない。
 */
class ZigZagElliotAlertHistoryJudgment {
public:
    /**
     * 表の補正前後切替にかかわらず、ENTRY判定に採用した保存分析を表示する。
     */
    static string format(ZigZagElliotAlertHistorySnapshot &fromSnapshot) {
        string finalState = "未成立";
        if (fromSnapshot.alert.isEntryEvaluated != 1) {
            finalState = "未評価";
        } else if (fromSnapshot.alert.isEntry == 1) {
            finalState = "成立";
        }

        string result = fromSnapshot.alert.entryResult;
        if (result == "") {
            result = "結果コード未記録";
        }

        string text = "ENTRY：" + finalState + " / " + fromSnapshot.alert.side + " / " + result;
        text += "\n" + fromSnapshot.alert.h1RangeWarning.text();
        text += "\n基本判定：" + verdict(fromSnapshot, fromSnapshot.alert.isJudge, false);
        text += "\n回数一致：" + verdict(fromSnapshot, fromSnapshot.alert.isEntryCountMatch, false)
            + " / 発生 " + IntegerToString(fromSnapshot.alert.signalCount)
            + " / 対象 " + IntegerToString(fromSnapshot.alert.entryCount);
        string evaluated = "未実施";
        if (fromSnapshot.alert.isEntryEvaluated == 1) {
            evaluated = "実施済み";
        }

        text += "\nENTRY追加判定：" + evaluated;
        bool selectedAvailable = false;
        string analysisValues = "方向：採用分析を特定できません\n波動：採用分析を特定できません"
            + "\nH1 EMA200：採用分析を特定できません\nM5 GMMA：採用分析を特定できません";
        if (fromSnapshot.correctionStatus == "APPLIED") {
            text += "\n採用分析：補正後 / " + fromSnapshot.correction.originalDirection
                + "→" + fromSnapshot.correction.correctedDirection;
            analysisValues = analysis(fromSnapshot.correctedTimeFrames);
            selectedAvailable = true;
        } else if (fromSnapshot.correctionStatus == "NONE" && fromSnapshot.originalAvailable) {
            text += "\n採用分析：元分析（補正なし）";
            analysisValues = analysis(fromSnapshot.originalTimeFrames);
            selectedAvailable = true;
        }

        if (!selectedAvailable) {
            text += "\n採用分析：未記録または不完全";
        }

        text += "\n" + analysisValues;
        text += "\n現在足の波動判定：" + verdict(fromSnapshot, fromSnapshot.alert.isEntryWave, true);
        text += "\n通貨強弱：" + fromSnapshot.strengthState + " / 個別合否未記録";
        if (fromSnapshot.strengthState == "取得済み") {
            text += "\n順位（基軸/決済）：長中期 " + IntegerToString(fromSnapshot.alert.baseLongMediumRank)
                + "/" + IntegerToString(fromSnapshot.alert.quoteLongMediumRank)
                + " / 中短期 " + IntegerToString(fromSnapshot.alert.baseMediumShortRank)
                + "/" + IntegerToString(fromSnapshot.alert.quoteMediumShortRank);
        } else {
            text += "\n通貨順位：表示できる保存値なし";
        }

        text += "\nスプレッド：保存値 " + DoubleToString(fromSnapshot.alert.spreadPips, 2)
            + " pips / 個別合否未記録";
        if (fromSnapshot.alert.isEntryEvaluated != 1) {
            text += "\nEMA200距離：未評価";
        } else if (fromSnapshot.judgmentState != "取得済み") {
            text += "\nEMA200距離：" + fromSnapshot.judgmentState;
        } else {
            text += "\nEMA200距離：保存値 " + DoubleToString(fromSnapshot.alert.closeEma200DiffPips, 2)
                + " / 閾値 " + DoubleToString(fromSnapshot.alert.maxCloseEma200DiffPips, 2)
                + " pips（適用有無は未記録）";
        }

        return text;
    }

private:
    /**
     * 未読・未評価を保存値0の不合格と区別する。
     */
    static string verdict(ZigZagElliotAlertHistorySnapshot &fromSnapshot,
            const int fromValue, const bool fromRequiresEntryEvaluation) {
        if (fromRequiresEntryEvaluation && fromSnapshot.alert.isEntryEvaluated != 1) {
            return "未評価";
        }

        if (fromSnapshot.judgmentState != "取得済み") {
            return fromSnapshot.judgmentState;
        }

        if (fromValue == 1) {
            return "合格";
        }

        if (fromValue == 0) {
            return "不合格";
        }

        return "保存値不正";
    }

    /**
     * 採用分析の時間足を取得する。重複・欠損では代替しない。
     */
    static int findFrame(const ZigZagElliotAlertTimeFrameEntity &fromFrames[], const int fromTimeFrame) {
        int found = -1;
        for (int i = 0; i < ArraySize(fromFrames); i++) {
            if (fromFrames[i].timeFrame == fromTimeFrame) {
                if (found >= 0) {
                    return -1;
                }

                found = i;
            }
        }

        return found;
    }

    /**
     * 波動・分析方向・EMA方向・GMMAの保存値を表示する。閾値で再評価しない。
     */
    static string analysis(const ZigZagElliotAlertTimeFrameEntity &fromFrames[]) {
        int frames[] = { PERIOD_D1, PERIOD_H4, PERIOD_H1, PERIOD_M15, PERIOD_M5 };
        string names[] = { "D1", "H4", "H1", "M15", "M5" };
        string directions = "方向（個別合否未記録）：";
        for (int i = 0; i < ArraySize(frames); i++) {
            int index = findFrame(fromFrames, frames[i]);
            string side = "—";
            if (index >= 0) {
                if (fromFrames[index].isBuy == 1 && fromFrames[index].buySellLabel == "BUY") {
                    side = "B";
                } else if (fromFrames[index].isBuy == 0 && fromFrames[index].buySellLabel == "SELL") {
                    side = "S";
                }
            }

            directions += " " + names[i] + " " + side;
        }

        int m15Index = findFrame(fromFrames, PERIOD_M15);
        int m5Index = findFrame(fromFrames, PERIOD_M5);
        int h1Index = findFrame(fromFrames, PERIOD_H1);
        string m15Wave = "未記録";
        string m5Wave = "未記録";
        if (m15Index >= 0 && fromFrames[m15Index].latestElliotLabel != "") {
            m15Wave = fromFrames[m15Index].latestElliotLabel;
        }
        if (m5Index >= 0 && fromFrames[m5Index].latestElliotLabel != "") {
            m5Wave = fromFrames[m5Index].latestElliotLabel;
        }

        string text = directions + "\n波動（保存値）：M15 " + m15Wave + " / M5 " + m5Wave;
        string ema = "方向不明・未記録";
        if (h1Index >= 0) {
            if (fromFrames[h1Index].isEma200Buy == 1 && fromFrames[h1Index].isEma200Sell == 0) {
                ema = "BUY";
            } else if (fromFrames[h1Index].isEma200Buy == 0 && fromFrames[h1Index].isEma200Sell == 1) {
                ema = "SELL";
            }
        }

        text += "\nH1 EMA200：" + ema + " / 個別合否未記録";
        if (m5Index < 0) {
            text += "\nM5 GMMA：未記録";
        } else {
            text += "\nM5 GMMA：Trend " + IntegerToString(fromFrames[m5Index].gmmaTrendCount)
                + " / Cross " + IntegerToString(fromFrames[m5Index].gmmaCrossCount)
                + " / 個別合否未記録";
        }

        return text;
    }
};

#endif
