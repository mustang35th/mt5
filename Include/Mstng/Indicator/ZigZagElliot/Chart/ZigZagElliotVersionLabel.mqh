//+------------------------------------------------------------------+
//|                                     ZigZagElliotVersionLabel.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZIGZAG_ELLIOT_VERSION_LABEL_MQH
#define MSTNG_ZIGZAG_ELLIOT_VERSION_LABEL_MQH

#include <Mstng\Common\DrawSyncTiming.mqh>
#include <Mstng\Constant\Constant.mqh>
#include <Mstng\Draw\Chart\DrawChartRedrawBatch.mqh>
#include <Mstng\Elliot\Profile\ZigZagElliotVersion.mqh>
#include <Mstng\Log\Logger.mqh>

/**
 * 稼働中の通常版のバージョンをメインチャート左下に固定する。
 * 情報ラベルの共通接頭辞を使い、終了時は既存の一括回収に任せる。
 */
class ZigZagElliotVersionLabel {
public:
    /**
     * 通常チャートとビジュアルテスターで、分析完了を待たずに表示する。
     */
    void initialize(const bool fromTimerMode, Logger &fromLogger) {
        if (!fromTimerMode && !MQLInfoInteger(MQL_VISUAL_MODE)) {
            return;
        }

        this.labelName = Constant::PREFIX_FIXED + "ZigZagElliotInfoVersion";
        this.backgroundName = this.labelName + "Background";
        this.draw(fromLogger);
    }

    /**
     * 自分の削除通知だけを確認する。再初期化前の古い通知では再作成しない。
     */
    void restoreIfDeleted(const string &fromName, Logger &fromLogger) {
        if (this.labelName == "" || (fromName != this.labelName && fromName != this.backgroundName)) {
            return;
        }

        if (DrawSyncTiming::findObject(0, fromName) >= 0) {
            return;
        }

        // 背景が消えた場合も、必ず背景の後に文字を作成する。
        if (fromName == this.backgroundName) {
            ObjectDelete(0, this.labelName);
        }

        this.draw(fromLogger);
    }

private:
    /** 稼働版を表示するラベル名。 */
    string labelName;

    /** 日本時間の目盛りと文字が重なる部分を覆う背景名。 */
    string backgroundName;

    /**
     * 版番号とビルド日時は、読み込まれたEX5のコンパイル時の値を使う。
     */
    void draw(Logger &fromLogger) {
        string text = "ZigZagElliot v" + ZIGZAG_ELLIOT_PROGRAM_VERSION;
        string tooltip = text + "\nコンパイル日時：" + TimeToString(__DATETIME__, TIME_DATE | TIME_SECONDS);
        const string font = "Arial";
        const int fontSize = 9;
        const int margin = 8;
        uint width = 0;
        uint height = 0;
        color background = (color)ChartGetInteger(0, CHART_COLOR_BACKGROUND);

        ResetLastError();
        if (!TextSetFont(font, -10 * fontSize) || !TextGetSize(text, width, height)
                || !this.create(this.backgroundName, OBJ_RECTANGLE_LABEL, margin - 2, margin + (int)height + 1, tooltip)
                || !ObjectSetInteger(0, this.backgroundName, OBJPROP_XSIZE, (int)width + 4)
                || !ObjectSetInteger(0, this.backgroundName, OBJPROP_YSIZE, (int)height + 2)
                || !ObjectSetInteger(0, this.backgroundName, OBJPROP_BORDER_TYPE, BORDER_FLAT)
                || !ObjectSetInteger(0, this.backgroundName, OBJPROP_COLOR, background)
                || !ObjectSetInteger(0, this.backgroundName, OBJPROP_BGCOLOR, background)
                || !this.create(this.labelName, OBJ_LABEL, margin, margin, tooltip)
                || !ObjectSetInteger(0, this.labelName, OBJPROP_ANCHOR, ANCHOR_LEFT_LOWER)
                || !ObjectSetInteger(0, this.labelName, OBJPROP_COLOR, clrDarkGray)
                || !ObjectSetInteger(0, this.labelName, OBJPROP_FONTSIZE, fontSize)
                || !ObjectSetString(0, this.labelName, OBJPROP_FONT, font)
                || !ObjectSetString(0, this.labelName, OBJPROP_TEXT, text)) {
            fromLogger.error(__FUNCTION__, StringFormat("Version label draw failed. error=%d", GetLastError()));
            // 失敗後の片付けによる削除通知で再作成を繰り返さない。
            ObjectDelete(0, this.labelName);
            ObjectDelete(0, this.backgroundName);
            this.labelName = "";
        }

        DrawChartRedrawBatch::request();
    }

    /**
     * メインチャートの左下を基準に、移動・選択できない固定表示を作成する。
     */
    bool create(const string &fromName, const ENUM_OBJECT fromType, const int fromX,
            const int fromY, const string &fromTooltip) {
        return ObjectCreate(0, fromName, fromType, 0, 0, 0)
            && ObjectSetInteger(0, fromName, OBJPROP_CORNER, CORNER_LEFT_LOWER)
            && ObjectSetInteger(0, fromName, OBJPROP_XDISTANCE, fromX)
            && ObjectSetInteger(0, fromName, OBJPROP_YDISTANCE, fromY)
            && ObjectSetInteger(0, fromName, OBJPROP_SELECTABLE, false)
            && ObjectSetInteger(0, fromName, OBJPROP_HIDDEN, true)
            && ObjectSetString(0, fromName, OBJPROP_TOOLTIP, fromTooltip);
    }
};

#endif // MSTNG_ZIGZAG_ELLIOT_VERSION_LABEL_MQH
