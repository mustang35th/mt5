//+------------------------------------------------------------------+
//|                                  AlertMarkerTooltipFormatter.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ALERT_MARKER_TOOLTIP_FORMATTER_MQH
#define MSTNG_ALERT_MARKER_TOOLTIP_FORMATTER_MQH

#include <Mstng\Indicator\ZigZagElliotAlertHistory\ZigZagElliotAlertHistoryData.mqh>

/**
 * 採用波動と補正内容から、通常・保存アラート共通の表示文を作る。
 */
class AlertMarkerTooltipFormatter {
public:
    /**
     * 159文字を超える場合はServer行、副次波の順で省き、主波・元主波を個別に短縮する。
     * 全時間足とJST、および元主波の括弧を残す。
     */
    string tooltip(const ZigZagElliotAlertHistoryMarker &fromMarker) {
        string header = "採用 ";
        if (fromMarker.correctionStatus != "NONE" && fromMarker.correctionStatus != "APPLIED") {
            header = "元分析(未記録) ";
        }
        string entry = this.cellText(fromMarker.entryResult);
        if (StringLen(entry) > 12) {
            entry = "非ENTRY";
            if (fromMarker.isEntry == 1) {
                entry = "ENTRY";
            }
        }
        header += this.cellText(fromMarker.side, 4) + "/" + entry;

        string correction = "";
        if (fromMarker.correctionStatus == "APPLIED") {
            correction = fromMarker.correctionText;
            StringReplace(correction, "BUY", "B");
            StringReplace(correction, "SELL", "S");
            StringReplace(correction, "H1 ", "H1補正 ");
            StringReplace(correction, "H4 ", "H4補正 ");
            StringReplace(correction, "M15 ", "M15補正 ");
            StringReplace(correction, "D1 ", "D1補正 ");
            correction = "\n" + this.cellText(correction, 12);
        }

        string tail = correction + "\nJST " + this.timeText(fromMarker.jstTime);
        string text = header + this.waveRows(fromMarker, true) + tail
            + "\nSV " + this.timeText(fromMarker.serverTime);
        if (StringLen(text) <= 159) {
            return text;
        }

        text = header + this.waveRows(fromMarker, true) + tail;
        if (StringLen(text) <= 159) {
            return text;
        }

        text = header + this.waveRows(fromMarker, false) + tail;
        for (int i = 4; StringLen(text) > 159 && i >= 1; i--) {
            text = header + this.waveRows(fromMarker, false, i) + tail;
        }

        return text;
    }

private:
    /**
     * 保存された判定日時を月日・時分に短縮する。現在の時差では補完しない。
     */
    string timeText(const datetime fromTime) {
        MqlDateTime parts;
        if (fromTime <= 0 || !TimeToStruct(fromTime, parts)) {
            return "—";
        }

        return StringFormat("%02d/%02d %02d:%02d", parts.mon, parts.day, parts.hour, parts.min);
    }

    /**
     * セル内の改行を取り除く。極端に長い値は省略を明示する。
     */
    string cellText(string fromText, const int fromLimit = 0) {
        StringReplace(fromText, "\r", " ");
        StringReplace(fromText, "\n", " ");
        StringReplace(fromText, "\t", " ");
        StringTrimLeft(fromText);
        StringTrimRight(fromText);

        if (StringLen(fromText) == 0) {
            return "—";
        }

        if (fromLimit > 0 && StringLen(fromText) > fromLimit) {
            return StringSubstr(fromText, 0, fromLimit - 1) + "…";
        }

        return fromText;
    }

    /**
     * 有効な保存方向のみを表示する。
     */
    string directionText(const string fromDirection) {
        if (fromDirection == "B" || fromDirection == "S") {
            return fromDirection;
        }

        return "—";
    }

    /**
     * 採用分析のM1は8時間足、M5は7時間足、M15は6時間足、H1は5時間足を作る。
     */
    string waveRows(const ZigZagElliotAlertHistoryMarker &fromMarker, const bool fromIncludeSub,
            const int fromMainLimit = 0) {
        string frames[] = {"MN1", "W1", "D1", "H4", "H1", "M15", "M5", "M1"};
        string text = "\n足 分析/EMA 波動[元]";
        int frameCount = ArraySize(frames);
        if (fromMarker.timeFrame == PERIOD_H1) {
            frameCount = 5;
        } else if (fromMarker.timeFrame == PERIOD_M15) {
            frameCount = 6;
        } else if (fromMarker.timeFrame == PERIOD_M5) {
            frameCount = 7;
        }

        for (int i = 0; i < frameCount; i++) {
            string mainWave = this.cellText(fromMarker.waves[i].wave);
            string originalWave = this.cellText(fromMarker.waves[i].originalWave);
            string wave = this.cellText(mainWave, fromMainLimit);
            if (fromIncludeSub && wave != "—" && StringLen(fromMarker.waves[i].subWave) > 0) {
                wave += "." + this.cellText(fromMarker.waves[i].subWave);
            }
            if (mainWave != "—" && originalWave != "—" && originalWave != mainWave) {
                wave += "[" + this.cellText(originalWave, fromMainLimit) + "]";
            }
            string state = "—";
            if (fromMarker.waves[i].state == "確" || fromMarker.waves[i].state == "未") {
                state = fromMarker.waves[i].state;
            }
            string ema = "—";
            if (i > 0) {
                ema = this.directionText(fromMarker.waves[i].emaDirection);
            }

            text += "\n" + frames[i] + " " + this.directionText(fromMarker.waves[i].direction)
                + "/" + ema + " " + wave + state;
        }

        return text;
    }
};

#endif // MSTNG_ALERT_MARKER_TOOLTIP_FORMATTER_MQH
