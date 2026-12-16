//+------------------------------------------------------------------+
//|                                     MonitorStrengthFormatter.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_MONITOR_STRENGTH_FORMATTER_MQH
#define MSTNG_MONITOR_STRENGTH_FORMATTER_MQH

#include <Mstng\Draw\Monitor\MonitorTimeFormatter.mqh>
#include <Mstng\Indicator\ZigZagElliotMonitor\Snapshot\ZigZagElliotMonitorStrengthSnapshot.mqh>

/**
 * 通貨強弱の順位差・変化・色と詳細を組み立てる。
 */
class MonitorStrengthFormatter {
public:
    /**
     * 取得済みの順位差と、横ばいへ引き継いだ増減方向を表示する。
     */
    static string getStrengthText(const ZigZagElliotMonitorStrengthSnapshot &fromStrength,
            const bool fromLongMedium, const datetime fromCurrentM5BarTime) {
        if (!fromStrength.hasRanks(fromLongMedium)) {
            return "—";
        }

        string text = MonitorStrengthFormatter::formatRankGap(fromStrength.getRankDifference(fromLongMedium));
        if (fromStrength.isGapWaiting(fromLongMedium)) {
            text += " 待";
        } else {
            int direction = fromStrength.getDirection(fromLongMedium);
            if (direction == 1) {
                text += " ↑";
            } else if (direction == -1) {
                text += " ↓";
            } else {
                text += " ?";
            }
        }

        if (fromStrength.targetM5BarTime != fromCurrentM5BarTime) {
            text = "前回 " + text;
        }

        return text;
    }

    /**
     * 直近の変化時点の増減を括弧付きで返し、横ばいでも値を維持する。
     */
    static string getStrengthChangeText(const ZigZagElliotMonitorStrengthSnapshot &fromStrength,
            const bool fromLongMedium) {
        if (!fromStrength.hasGapChange(fromLongMedium)) {
            return "（—）";
        }

        int change = fromStrength.getGapChange(fromLongMedium);
        return "（" + MonitorStrengthFormatter::formatRankGap(change) + "）";
    }

    /**
     * 増減数値の符号で色を選び、根拠不明・前回M5を灰色にする。
     */
    static color getStrengthChangeColor(const ZigZagElliotMonitorStrengthSnapshot &fromStrength,
            const bool fromLongMedium, const datetime fromCurrentM5BarTime) {
        if (!fromStrength.hasGapChange(fromLongMedium)
                || fromStrength.targetM5BarTime != fromCurrentM5BarTime) {
            return C'158,170,185';
        }

        int change = fromStrength.getGapChange(fromLongMedium);
        if (change > 0) {
            return clrAqua;
        }

        if (change < 0) {
            return clrHotPink;
        }

        return C'158,170,185';
    }

    /**
     * 現在M5の順位差だけを正負の色で示し、未取得・同順位・前回値を灰色にする。
     */
    static color getStrengthColor(const ZigZagElliotMonitorStrengthSnapshot &fromStrength,
            const bool fromLongMedium, const datetime fromCurrentM5BarTime) {
        if (!fromStrength.hasRanks(fromLongMedium)
                || fromStrength.targetM5BarTime != fromCurrentM5BarTime) {
            return C'158,170,185';
        }

        int difference = fromStrength.getRankDifference(fromLongMedium);
        if (difference > 0) {
            return clrAqua;
        }

        if (difference < 0) {
            return clrHotPink;
        }

        return C'158,170,185';
    }

    /**
     * 期間ごとの順位と増減根拠を、取得時刻・取得元とともに表示する。
     * レコード更新時刻だけはDBに保存されたUTCとして扱う。
     */
    static string getStrengthTooltip(const ZigZagElliotMonitorStrengthSnapshot &fromStrength,
            const string fromSymbolName, const bool fromActive, const bool fromLongMedium,
            const datetime fromCurrentM5BarTime) {
        string periodLabel = "長中期";
        int baseRank = fromStrength.pairRankInfo.baseLongMediumTermAverageRank;
        int quoteRank = fromStrength.pairRankInfo.quoteLongMediumTermAverageRank;
        CurrencyStrengthRankGapDirectionInfo gapInfo = fromStrength.longMediumGapDirection;
        if (!fromLongMedium) {
            periodLabel = "中短期";
            baseRank = fromStrength.pairRankInfo.baseMediumShortTermAverageRank;
            quoteRank = fromStrength.pairRankInfo.quoteMediumShortTermAverageRank;
            gapInfo = fromStrength.mediumShortGapDirection;
        }

        string text = fromSymbolName + " / " + periodLabel;
        bool ranksAvailable = fromStrength.hasRanks(fromLongMedium);
        if (ranksAvailable) {
            text += "\n一覧：" + MonitorStrengthFormatter::getStrengthText(fromStrength, fromLongMedium, fromCurrentM5BarTime)
                + MonitorStrengthFormatter::getStrengthChangeText(fromStrength, fromLongMedium)
                + StringFormat("\n基軸 %s：%d位 / 決済 %s：%d位",
                fromStrength.pairRankInfo.baseCurrency, baseRank,
                fromStrength.pairRankInfo.quoteCurrency, quoteRank)
                + "\n現在の順位差：" + MonitorStrengthFormatter::formatRankGap(fromStrength.getRankDifference(fromLongMedium))
                + "（決済順位 − 基軸順位）";
        } else if (fromStrength.queried) {
            text += "\n現在順位：未取得";
        } else {
            text += "\n現在順位：未照会";
        }

        if (fromStrength.hasGapChange(fromLongMedium)) {
            text += "\n直近変化の順位差：" + MonitorStrengthFormatter::formatRankGap(gapInfo.lastChangeBeforeGap)
                + " → " + MonitorStrengthFormatter::formatRankGap(gapInfo.lastChangeAfterGap)
                + " / 増減：" + MonitorStrengthFormatter::getStrengthChangeText(fromStrength, fromLongMedium)
                + "\n変化時刻：" + MonitorTimeFormatter::formatServerTime(gapInfo.directionChangedAt)
                + " SRV / " + MonitorTimeFormatter::formatJapanTime(gapInfo.directionChangedAt) + " JST";
        } else if (ranksAvailable) {
            text += "\n直近変化の増減：—（根拠データ未取得・不整合、または履歴内に変化なし）";
        }

        text += "\n括弧内は最後に順位差が変化したM5の増減（変化後 − 変化前）。"
            + "横ばいでは値を維持し、新しい変化で更新します。根拠不明は—です。";
        string directionText = "未取得";
        if (ranksAvailable) {
            directionText = "不明";
            if (fromStrength.isGapWaiting(fromLongMedium)) {
                directionText = "取得待ち";
            } else if (fromStrength.getDirection(fromLongMedium) == 1) {
                directionText = "上昇";
            } else if (fromStrength.getDirection(fromLongMedium) == -1) {
                directionText = "下降";
            }
        }

        text += "\n増減方向：" + directionText + "（横ばいは直近方向を引き継ぎ）";
        text += "\n増減は参考表示です。エントリーは両期間の現在順位の方向一致だけで判定します。";
        if (ranksAvailable && !fromStrength.hasGapChange(fromLongMedium)
                && fromStrength.getDirection(fromLongMedium) != 0) {
            text += "\n増減の根拠：" + MonitorTimeFormatter::formatServerTime(gapInfo.directionChangedAt) + " SRV";
        }

        text += "\n対象M5：" + MonitorTimeFormatter::formatServerTime(fromStrength.targetM5BarTime) + " SRV"
            + " / " + MonitorTimeFormatter::formatJapanTime(fromStrength.targetM5BarTime) + " JST"
            + "\n照会時刻：" + MonitorTimeFormatter::formatServerTime(fromStrength.retrievedAtSrv) + " SRV"
            + " / " + MonitorTimeFormatter::formatJapanTime(fromStrength.retrievedAtSrv) + " JST";
        if (ranksAvailable && fromStrength.pairRankInfo.updatedAt > 0) {
            text += "\nレコード更新：" + MonitorTimeFormatter::formatServerTime(fromStrength.pairRankInfo.updatedAt) + " UTC";
        }

        if (ranksAvailable && (fromStrength.sourceMode == "LIVE" || fromStrength.sourceMode == "TESTER")) {
            text += "\n現在順位の取得元：" + fromStrength.sourceMode
                + "\n現在順位のDB：" + fromStrength.sourceFileName;
        } else if (ranksAvailable) {
            text += "\n現在順位の取得元：不明";
        } else {
            text += "\n現在順位の取得元：未取得";
        }

        text += "\n取得元表示は現在順位のもので、増減履歴全件の由来を示すものではありません。";
        if (ranksAvailable && fromStrength.targetM5BarTime != fromCurrentM5BarTime) {
            text += "\n前回のM5の保存値です。現在の対象M5："
                + MonitorTimeFormatter::formatServerTime(fromCurrentM5BarTime) + " SRV";
        }

        if (fromActive) {
            text += "\n現在確認中です。この通貨強弱は直前の確認データです。";
        }

        return text;
    }

    /**
     * 順位差と変化時点の増減を、正負の符号付きで表示する。
     */
    static string formatRankGap(const int fromGap) {
        if (fromGap < 0) {
            return "−" + IntegerToString(-fromGap);
        }

        return "+" + IntegerToString(fromGap);
    }
};

#endif // MSTNG_MONITOR_STRENGTH_FORMATTER_MQH
