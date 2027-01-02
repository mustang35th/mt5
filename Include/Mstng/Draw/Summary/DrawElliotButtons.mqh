//+------------------------------------------------------------------+
//|                                            DrawElliotButtons.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DRAW_ELLIOT_BUTTONS_MQH
#define MSTNG_DRAW_ELLIOT_BUTTONS_MQH

#include <Mstng\Constant\Constant.mqh>
#include <Mstng\Draw\Info\DrawZigZagElliotInfoLayout.mqh>

/**
 * 波動情報・簡易詳細・上下FIT・再描画・情報幅ボタンの作成と差分表示を管理する。
 * 表示状態の変更と上下FITの実行は呼び出し元が担当する。
 */
class DrawElliotButtons {
public:
    /**
     * 表示キャッシュを初期化する。
     */
    DrawElliotButtons() {
        this.reset();
    }

    /**
     * 次回に全表示設定を送信する。オブジェクトは削除しない。
     */
    void reset() {
        ArrayInitialize(this.buttonAppearanceReady, false);
        ArrayInitialize(this.buttonAppearanceStates, false);
    }

    /**
     * 所有する操作ボタンを削除する。
     */
    void clear() {
        this.reset();
        ObjectDelete(0, this.getElliotInfoButtonName());
        ObjectDelete(0, this.getElliotInfoModeButtonName());
        ObjectDelete(0, this.getElliotVerticalFitButtonName());
        ObjectDelete(0, this.getWaveRedrawButtonName());
        ObjectDelete(0, this.getInfoWidthButtonName());
    }

    /**
     * 右側情報欄の幅切替ボタン名を返す。
     */
    string getInfoWidthButtonName() {
        return Constant::PREFIX_FIXED + "ElliotInfoWidthButton";
    }

    /**
     * 上段右に現在の幅を表示する。押下状態は切替のたびに解除する。
     */
    void createInfoWidthButton(const int fromRightDistance) {
        string name = this.getInfoWidthButtonName();
        if (!this.createButton(4, name, fromRightDistance, 1, true)) {
            return;
        }

        string text = "幅:標準";
        if (DrawZigZagElliotInfoLayout::isCompact()) {
            text = "幅:狭";
        }

        this.updateButtonAppearance(4, name, false, text, clrNavy);
        ObjectSetString(0, name, OBJPROP_TOOLTIP, "右側情報欄の幅を切替（狭 240px ／ 標準 280px）");
    }

    /**
     * 波動再描画ボタンの所有名を返す。
     */
    string getWaveRedrawButtonName() {
        return Constant::PREFIX_FIXED + "ElliotWaveRedrawButton";
    }

    /**
     * 上段左に波動再描画ボタンを置く。
     */
    void createWaveRedrawButton(const int fromRightDistance) {
        string name = this.getWaveRedrawButtonName();
        if (this.createButton(3, name, fromRightDistance, 0, true)) {
            this.updateButtonAppearance(3, name, false, "波動再描画", clrNavy);
            ObjectSetString(0, name, OBJPROP_TOOLTIP, "最新の分析結果からZigZag線・波動ラベル・水平線・FEを再描画");
        }
    }

    /**
     * 再描画ボタンを押下前の状態に戻す。
     */
    void releaseWaveRedrawButton() {
        ObjectSetInteger(0, this.getWaveRedrawButtonName(), OBJPROP_STATE, false);
    }

    /**
     * エリオット情報表示ボタン名を取得する。
     *
     * @return ボタン名
     */
    string getElliotInfoButtonName() {
        return Constant::PREFIX_FIXED + "ElliotInfoButton";
    }

    /**
     * Elliott情報表示モード切替ボタン名を取得する。
     *
     * @return ボタン名
     */
    string getElliotInfoModeButtonName() {
        return Constant::PREFIX_FIXED + "ElliotInfoModeButton";
    }

    /**
     * Elliott上下FITボタン名を取得する。
     *
     * @return ボタン名
     */
    string getElliotVerticalFitButtonName() {
        return Constant::PREFIX_FIXED + "ElliotVerticalFitButton";
    }

    /**
     * 共通配置でボタンを作成し、現在の表示状態を反映する。
     */
    void createElliotInfoButton(const int fromRightDistance, const bool fromVisible) {
        if (this.createButton(0, this.getElliotInfoButtonName(), fromRightDistance, 2)) {
            this.updateElliotInfoButton(fromVisible);
        }
    }

    /**
     * 共通配置でボタンを作成し、現在の表示状態を反映する。
     */
    void createElliotInfoModeButton(const int fromRightDistance, const bool fromSimple) {
        if (this.createButton(1, this.getElliotInfoModeButtonName(), fromRightDistance, 0)) {
            this.updateElliotInfoModeButton(fromSimple);
        }
    }

    /**
     * 共通配置でボタンを作成し、現在の表示状態を反映する。
     */
    void createElliotVerticalFitButton(const int fromRightDistance, const bool fromEnabled) {
        if (this.createButton(2, this.getElliotVerticalFitButtonName(), fromRightDistance, 1)) {
            this.updateElliotVerticalFitButton(fromEnabled);
        }
    }

    /**
     * エリオット情報表の表示状態をボタンへ反映する。
     */
    void updateElliotInfoButton(const bool fromVisible) {
        string objectName = this.getElliotInfoButtonName();

        string text = "波動情報:ON";
        color backgroundColor = clrDarkGreen;

        if (!fromVisible) {
            text = "波動情報:OFF";
            backgroundColor = clrDimGray;
        }

        this.updateButtonAppearance(0, objectName, fromVisible, text, backgroundColor);
    }

    /**
     * Elliott情報表示モードをボタンへ反映する。
     */
    void updateElliotInfoModeButton(const bool fromSimple) {
        string objectName = this.getElliotInfoModeButtonName();

        string text = "表示: 詳細";
        color backgroundColor = clrNavy;

        if (fromSimple) {
            text = "表示: 簡易";
            backgroundColor = clrDarkGreen;
        }

        this.updateButtonAppearance(1, objectName, fromSimple, text, backgroundColor);
    }

    /**
     * Elliott上下FIT状態をボタンへ反映する。
     */
    void updateElliotVerticalFitButton(const bool fromEnabled) {
        string objectName = this.getElliotVerticalFitButtonName();

        bool isEnabled = fromEnabled;

        string text = "波動上下FIT";
        color backgroundColor = clrDimGray;

        if (isEnabled) {
            text = "上下FIT解除";
            backgroundColor = clrDarkGreen;
        }

        this.updateButtonAppearance(2, objectName, isEnabled, text, backgroundColor);
    }

private:
    /** 各ボタンの文字・配色を反映済みの場合true。 */
    bool buttonAppearanceReady[5];

    /** 最後に反映した状態。 */
    bool buttonAppearanceStates[5];

    /**
     * 共通属性と右端基準の位置を設定する。作成失敗時は表示更新しない。
     */
    bool createButton(const int fromIndex, const string fromObjectName,
            const int fromRightDistance, const int fromPosition, const bool fromUpperRow = false) {
        this.buttonAppearanceReady[fromIndex] = false;

        ObjectDelete(0, fromObjectName);

        if (!ObjectCreate(0, fromObjectName, OBJ_BUTTON, 0, 0, 0)) {
            return false;
        }

        const int height = 24;
        int width = DrawZigZagElliotInfoLayout::getButtonWidth(fromUpperRow);
        int left = fromPosition * (width + DrawZigZagElliotInfoLayout::getButtonGap());
        int bottom = 45;
        if (fromUpperRow) {
            bottom += height + 4;
        }

        ObjectSetInteger(0, fromObjectName, OBJPROP_CORNER, CORNER_RIGHT_LOWER);
        ObjectSetInteger(0, fromObjectName, OBJPROP_XDISTANCE,
            DrawZigZagElliotInfoLayout::getXDistance(fromRightDistance, left));
        ObjectSetInteger(0, fromObjectName, OBJPROP_YDISTANCE, bottom);
        ObjectSetInteger(0, fromObjectName, OBJPROP_XSIZE, width);
        ObjectSetInteger(0, fromObjectName, OBJPROP_YSIZE, height);
        ObjectSetInteger(0, fromObjectName, OBJPROP_FONTSIZE, DrawZigZagElliotInfoLayout::getButtonFontSize());
        ObjectSetInteger(0, fromObjectName, OBJPROP_SELECTABLE, false);
        ObjectSetInteger(0, fromObjectName, OBJPROP_HIDDEN, true);
        ObjectSetInteger(0, fromObjectName, OBJPROP_BACK, false);
        ObjectSetInteger(0, fromObjectName, OBJPROP_ZORDER, 1000);
        ObjectSetInteger(
            0,
            fromObjectName,
            OBJPROP_BORDER_COLOR,
            clrWhite
        );
        ObjectSetString(0, fromObjectName, OBJPROP_FONT, "Meiryo UI");

        return true;
    }

    /**
     * 操作で変わる押下状態を同期し、文字と配色は状態変更時だけ送信する。
     * 作成直後・オブジェクト不在・設定失敗後は全表示設定を反映し直す。
     */
    void updateButtonAppearance(const int fromIndex, const string fromObjectName,
            const bool fromState, const string fromText, const color fromBackground) {
        if (ObjectFind(0, fromObjectName) < 0) {
            this.buttonAppearanceReady[fromIndex] = false;

            return;
        }

        if (!ObjectSetInteger(0, fromObjectName, OBJPROP_STATE, fromState)) {
            this.buttonAppearanceReady[fromIndex] = false;

            return;
        }

        if (this.buttonAppearanceReady[fromIndex] && this.buttonAppearanceStates[fromIndex] == fromState) {
            return;
        }

        this.buttonAppearanceReady[fromIndex] = false;
        if (!ObjectSetInteger(0, fromObjectName, OBJPROP_COLOR, clrWhite)
                || !ObjectSetInteger(0, fromObjectName, OBJPROP_BGCOLOR, fromBackground)
                || !ObjectSetString(0, fromObjectName, OBJPROP_TEXT, fromText)) {
            return;
        }

        this.buttonAppearanceStates[fromIndex] = fromState;
        this.buttonAppearanceReady[fromIndex] = true;
    }
};

#endif
