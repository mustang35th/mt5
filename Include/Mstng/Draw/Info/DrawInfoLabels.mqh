//+------------------------------------------------------------------+
//|                                               DrawInfoLabels.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DRAW_INFO_LABELS_MQH
#define MSTNG_DRAW_INFO_LABELS_MQH

#include <Mstng\Constant\Constant.mqh>
#include <Mstng\Draw\Info\DrawZigZagElliotInfoLayout.mqh>
#include <Mstng\Util\Util.mqh>

/**
 * 右上情報欄の各ラベルに対応する差分描画用の管理番号。
 */
enum ElliotInfoLabelIndex {
    infoJst,
    infoServer,
    infoExecTime,
    infoSymbolPrefix,
    infoHigh,
    infoLow,
    infoDiff,
    infoDiffJpy,
    infoTimeFrame,
    infoHighTitle,
    infoLowTitle,
    infoDiffTitle,
    infoDiffJpyTitle,
    infoJstTitle,
    infoServerTitle,
    infoServerOffset,
    infoSymbolBase,
    infoSymbolQuote,
    infoSymbolSuffix,
    infoLabelCount
};

/**
 * 右上情報欄の固定ラベルの作成・差分反映と削除を管理する。
 */
class DrawInfoLabels {
public:
    /**
     * チャート上のラベルは残したまま、初回描画に備える。
     */
    DrawInfoLabels() {
        this.throttleClockChecks = !Util::isStrategyTester();
        this.reset();
    }

    /**
     * 余白またはフォントの設定後、次回の描画で固定属性を再反映する。
     */
    void configure(const int fromRightDistance, const string &fromFontFace) {
        this.infoRightDistance = fromRightDistance;
        this.fontFace = fromFontFace;
        for (int i = 0; i < infoLabelCount; i++) {
            this.invalidate(i);
        }
    }

    /**
     * 銘柄名の幅をラベルと同じフォントで計測するために返す。
     */
    string getFontFace() {
        return this.fontFace;
    }

    /**
     * 指定したラベルの座標や色を次回の描画で再設定する。
     */
    void invalidate(const int fromIndex) {
        this.infoLabelReady[fromIndex] = false;
    }

    /**
     * 指定したラベルを削除し、再表示時はすべての属性を設定する。
     *
     * @return 存在しない場合または削除要求に成功した場合true
     */
    bool remove(const int fromIndex, const string fromObjectName) {
        this.invalidate(fromIndex);
        this.infoLabelTexts[fromIndex] = "";
        this.infoLabelTooltips[fromIndex] = "";
        string objectName = this.getInfoLabelObjectName(fromObjectName);

        return ObjectFind(0, objectName) < 0 || ObjectDelete(0, objectName);
    }

    /**
     * 情報欄専用の固定接頭辞を持つラベルだけを削除し、反映履歴を破棄する。
     */
    void clear() {
        ObjectsDeleteAll(0, this.getInfoLabelObjectName(""), 0, -1);
        this.reset();
    }

    /**
     * 情報ラベルを再利用し、表示文字と説明文をそれぞれ変更時だけ更新する。
     * 各ラベルの色・フォント・サイズ・座標は固定し、初回と再試行時だけ反映する。
     * 手動削除時は再作成し、設定に失敗した場合は次回に全属性を再試行する。
     * 通常チャートの時計と更新診断は、設定済みなら存在確認だけを5秒間隔にする。
     *
     * @param fromIndex 時計・銘柄・当日レートの項目名と値に対応するキャッシュ番号
     * @param fromObjectName 接頭辞を除いたラベル名
     * @param fromColor 文字色
     * @param fromFontSize 文字サイズ
     * @param fromText 表示文字
     * @param fromX 情報欄左端からのX位置
     * @param fromY Y座標
     * @param fromTooltip 説明文。空文字の場合は標準の説明を使用する。
     * @param fromAnchor 左揃え・右揃えの基準点
     * @param fromTimingEnabled 更新診断を表示する場合true
     */
    void update(
        int fromIndex,
        string fromObjectName,
        color fromColor,
        int fromFontSize,
        string fromText,
        int fromX,
        int fromY,
        string fromTooltip = "",
        ENUM_ANCHOR_POINT fromAnchor = ANCHOR_LEFT_UPPER,
        bool fromTimingEnabled = false
    ) {
        bool checkExistence = true;
        if ((fromIndex == infoExecTime && fromTimingEnabled)
                || (this.throttleClockChecks && this.isClockLabel(fromIndex))) {
            ulong currentTick = GetTickCount64();
            checkExistence = !this.infoLabelReady[fromIndex]
                || currentTick < this.lastLabelCheckTicks[fromIndex]
                || currentTick - this.lastLabelCheckTicks[fromIndex] >= 5000;
            if (checkExistence) {
                this.lastLabelCheckTicks[fromIndex] = currentTick;
            } else if (this.infoLabelTexts[fromIndex] == fromText && this.infoLabelTooltips[fromIndex] == fromTooltip) {
                return;
            }
        }

        string objectName = this.getInfoLabelObjectName(fromObjectName);
        if (checkExistence && ObjectFind(0, objectName) < 0) {
            this.infoLabelReady[fromIndex] = false;
            if (!ObjectCreate(0, objectName, OBJ_LABEL, 0, 0, 0)) {
                return;
            }
        }

        bool initializeProperties = !this.infoLabelReady[fromIndex];
        this.infoLabelReady[fromIndex] = false;
        if (initializeProperties) {
            if (!ObjectSetInteger(0, objectName, OBJPROP_CORNER, CORNER_RIGHT_UPPER)
                    || !ObjectSetInteger(0, objectName, OBJPROP_ANCHOR, fromAnchor)
                    || !ObjectSetInteger(0, objectName, OBJPROP_COLOR, fromColor)
                    || !ObjectSetString(0, objectName, OBJPROP_FONT, this.fontFace)
                    || !ObjectSetInteger(0, objectName, OBJPROP_FONTSIZE, fromFontSize)
                    || !ObjectSetInteger(0, objectName, OBJPROP_XDISTANCE,
                        DrawZigZagElliotInfoLayout::getXDistance(this.infoRightDistance, fromX))
                    || !ObjectSetInteger(0, objectName, OBJPROP_YDISTANCE, fromY)) {
                return;
            }
        }

        if (initializeProperties || this.infoLabelTexts[fromIndex] != fromText) {
            if (!ObjectSetString(0, objectName, OBJPROP_TEXT, fromText)) {
                return;
            }
        }

        if ((initializeProperties && fromTooltip != "") || this.infoLabelTooltips[fromIndex] != fromTooltip) {
            if (!ObjectSetString(0, objectName, OBJPROP_TOOLTIP, fromTooltip)) {
                return;
            }
        }

        this.infoLabelTexts[fromIndex] = fromText;
        this.infoLabelTooltips[fromIndex] = fromTooltip;
        this.infoLabelReady[fromIndex] = true;
    }

private:
    /** 情報欄の右余白。 */
    int infoRightDistance;

    /** 情報欄のフォント。 */
    string fontFace;

    /** 時計6個・銘柄5個・当日レート8個の固定設定・文字反映が成功した場合true。 */
    bool infoLabelReady[infoLabelCount];

    /** 情報ラベルへ最後に反映した文字。 */
    string infoLabelTexts[infoLabelCount];

    /** 情報ラベルへ最後に反映した説明文。 */
    string infoLabelTooltips[infoLabelCount];

    /** 通常チャートで時計の存在確認を間引く場合true。 */
    bool throttleClockChecks;

    /** 時計・更新診断のラベルごとの最終確認時刻（ミリ秒）。 */
    ulong lastLabelCheckTicks[infoLabelCount];

    /**
     * 時計の値・項目名・サーバー時差と、診断開始前の実行時間を対象にする。
     */
    bool isClockLabel(const int fromIndex) {
        return fromIndex == infoJst || fromIndex == infoServer || fromIndex == infoExecTime
            || fromIndex == infoJstTitle || fromIndex == infoServerTitle || fromIndex == infoServerOffset;
    }

    /**
     * 各ラベルの反映履歴と確認時刻を初期化する。
     */
    void reset() {
        for (int i = 0; i < infoLabelCount; i++) {
            this.lastLabelCheckTicks[i] = 0;
            this.infoLabelReady[i] = false;
            this.infoLabelTexts[i] = "";
            this.infoLabelTooltips[i] = "";
        }
    }

    /**
     * 全体描画の削除対象から除外する情報ラベル名を返す。
     *
     * @param fromObjectName 接頭辞を除いたラベル名
     * @return 専用の固定接頭辞を付けたオブジェクト名
     */
    string getInfoLabelObjectName(string fromObjectName) {
        return Constant::PREFIX_FIXED + "ZigZagElliotInfo" + fromObjectName;
    }
};

#endif // MSTNG_DRAW_INFO_LABELS_MQH
