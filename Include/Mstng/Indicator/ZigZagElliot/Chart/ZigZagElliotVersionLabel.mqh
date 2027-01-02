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
#include <Mstng\Util\Util.mqh>

/**
 * 稼働中の各インジケーターの版をメインチャート左下に固定する。
 * 通常版は既存の情報ラベルと一括回収し、他の画面は専用名で個別に解放する。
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

        this.text = "ZigZagElliot v" + ZIGZAG_ELLIOT_PROGRAM_VERSION;
        this.bottom = this.resolveBottom(true);
        this.labelName = Constant::PREFIX_FIXED + "ZigZagElliotInfoVersion";
        this.backgroundName = this.labelName + "Background";
        this.draw(fromLogger);
    }

    /**
     * 一覧・監視・観測・履歴画面の版を、通常版の回収対象から分けて表示する。
     */
    void show(const string fromProgram, const string fromVersion) {
        if (Util::isStrategyTester() && !MQLInfoInteger(MQL_VISUAL_MODE)) {
            return;
        }

        this.text = fromProgram + " v" + fromVersion;
        this.labelName = Constant::PREFIX_FIXED + fromProgram + "Version";
        this.backgroundName = this.labelName + "Background";
        this.bottom = this.resolveBottom();

        Logger logger;
        this.draw(logger);
    }

    /**
     * 初期化に成功した自分の表示だけを削除する。
     */
    void destroy() {
        if (this.labelName == "") {
            return;
        }

        ObjectDelete(0, this.labelName);
        ObjectDelete(0, this.backgroundName);
        this.labelName = "";
    }

    /**
     * 削除通知のあるチャートで自分の版表示だけを復旧する。
     */
    void onChartEvent(const int fromId, const string &fromName) {
        if (fromId != CHARTEVENT_OBJECT_DELETE || !this.prepareRestore(fromName)) {
            return;
        }

        Logger logger;
        this.draw(logger);
    }

    /**
     * 自分の削除通知だけを確認する。再初期化前の古い通知では再作成しない。
     */
    void restoreIfDeleted(const string &fromName, Logger &fromLogger) {
        if (this.prepareRestore(fromName)) {
            this.draw(fromLogger);
        }
    }

private:
    /** プログラム名と版番号。 */
    string text;

    /** ラベル下端の位置。 */
    int bottom;

    /** 稼働版を表示するラベル名。 */
    string labelName;

    /** 日本時間の目盛りと文字が重なる部分を覆う背景名。 */
    string backgroundName;

    /**
     * 通常版と関連画面で削除通知を絞り込み、復旧時の重なり順を揃える。
     */
    bool prepareRestore(const string &fromName) {
        if (this.labelName == "" || (fromName != this.labelName && fromName != this.backgroundName)) {
            return false;
        }

        if (DrawSyncTiming::findObject(0, fromName) >= 0) {
            return false;
        }

        // 背景が消えた場合も、必ず背景の後に文字を作成する。
        if (fromName == this.backgroundName) {
            ObjectDelete(0, this.labelName);
        }

        return true;
    }

    /**
     * 通常版の行を空け、同居する別画面のラベルの上に配置する。初期化時だけ調べる。
     */
    int resolveBottom(const bool fromMain = false) {
        const int mainBottom = 8;
        const int spacing = 20;
        if (fromMain) {
            return mainBottom;
        }

        const int first = mainBottom + spacing;
        if (ChartIndicatorsTotal(0, 0) <= 1) {
            return first;
        }

        string names[] = {"List", "Monitor", "M5ObservationAll", "H1ObservationAll", "AlertHistory", "CorrectionHistory"};
        bool occupied[];
        if (ArrayResize(occupied, ArraySize(names)) != ArraySize(names)) {
            return first;
        }

        ArrayInitialize(occupied, false);
        for (int i = 0; i < ArraySize(names); i++) {
            string name = Constant::PREFIX_FIXED + "ZigZagElliot" + names[i] + "Version";
            long other = 0;
            if (name != this.labelName && ObjectGetInteger(0, name, OBJPROP_YDISTANCE, 0, other)) {
                int row = ((int)other - first) / spacing;
                if (row >= 0 && row < ArraySize(occupied)) {
                    occupied[row] = true;
                }
            }
        }

        for (int i = 0; i < ArraySize(occupied); i++) {
            if (!occupied[i]) {
                return first + i * spacing;
            }
        }

        return first;
    }

    /**
     * 版番号とビルド日時は、読み込まれたEX5のコンパイル時の値を使う。
     */
    void draw(Logger &fromLogger) {
        string tooltip = this.text + "\nコンパイル日時：" + TimeToString(__DATETIME__, TIME_DATE | TIME_SECONDS);
        const string font = "Arial";
        const int fontSize = 9;
        const int margin = 8;
        uint width = 0;
        uint height = 0;
        color background = (color)ChartGetInteger(0, CHART_COLOR_BACKGROUND);

        ResetLastError();
        if (!TextSetFont(font, -10 * fontSize) || !TextGetSize(this.text, width, height)
                || !this.create(this.backgroundName, OBJ_RECTANGLE_LABEL, margin - 2, this.bottom + (int)height + 1, tooltip)
                || !ObjectSetInteger(0, this.backgroundName, OBJPROP_XSIZE, (int)width + 4)
                || !ObjectSetInteger(0, this.backgroundName, OBJPROP_YSIZE, (int)height + 2)
                || !ObjectSetInteger(0, this.backgroundName, OBJPROP_BORDER_TYPE, BORDER_FLAT)
                || !ObjectSetInteger(0, this.backgroundName, OBJPROP_COLOR, background)
                || !ObjectSetInteger(0, this.backgroundName, OBJPROP_BGCOLOR, background)
                || !this.create(this.labelName, OBJ_LABEL, margin, this.bottom, tooltip)
                || !ObjectSetInteger(0, this.labelName, OBJPROP_ANCHOR, ANCHOR_LEFT_LOWER)
                || !ObjectSetInteger(0, this.labelName, OBJPROP_COLOR, clrDarkGray)
                || !ObjectSetInteger(0, this.labelName, OBJPROP_FONTSIZE, fontSize)
                || !ObjectSetString(0, this.labelName, OBJPROP_FONT, font)
                || !ObjectSetString(0, this.labelName, OBJPROP_TEXT, this.text)) {
            fromLogger.error(__FUNCTION__, StringFormat("Version label draw failed. error=%d", GetLastError()));
            // 失敗後の片付けによる削除通知で再作成を繰り返さない。
            this.destroy();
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
