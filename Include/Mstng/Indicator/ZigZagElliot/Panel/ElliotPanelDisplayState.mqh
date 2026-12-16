//+------------------------------------------------------------------+
//|                                      ElliotPanelDisplayState.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZZE_ELLIOT_PANEL_DISPLAY_STATE_MQH
#define MSTNG_ZZE_ELLIOT_PANEL_DISPLAY_STATE_MQH

#include <Mstng\Draw\Panel\DrawElliotPanel.mqh>
#include <Mstng\Draw\Summary\DrawElliotButtons.mqh>

/**
 * 共通パネル接続中はパネルの状態を参照し、未接続時は通常表の表示状態を保持する。
 */
class ElliotPanelDisplayState {
public:
    /**
     * 終了時は外部パネルを参照せず、初期表示に戻す。
     */
    void reset() {
        this.elliotPanel = NULL;
        this.elliotInfoVisible = true;
        this.elliotInfoSimple = true;
    }

    /**
     * 外部パネルを接続する。切断時は最後の表示状態を通常表に引き継ぐ。
     */
    void setPanel(DrawElliotPanel *fromPanel) {
        if (fromPanel == NULL && this.elliotPanel != NULL) {
            this.elliotInfoVisible = this.elliotPanel.isVisible();
            this.elliotInfoSimple = !this.elliotPanel.isExpanded();
        }

        this.elliotPanel = fromPanel;
    }

    /**
     * 通常表は共通パネルと同時に描画しない。
     */
    bool shouldDrawTable() {
        return this.elliotInfoVisible && this.elliotPanel == NULL;
    }

    /**
     * 共通パネル接続中はパネル自身の表示状態を使う。
     */
    bool isElliotInfoVisible() {
        if (this.elliotPanel != NULL) {
            return this.elliotPanel.isVisible();
        }

        return this.elliotInfoVisible;
    }

    /**
     * 共通パネル接続中は詳細欄を閉じた状態を簡易表示とする。
     */
    bool isElliotInfoSimple() {
        if (this.elliotPanel != NULL) {
            return !this.elliotPanel.isExpanded();
        }

        return this.elliotInfoSimple;
    }

    /**
     * パネル側の操作を両方のボタンへ反映する。
     */
    void syncButtons(DrawElliotButtons &fromButtons) {
        if (this.elliotPanel == NULL) {
            return;
        }

        fromButtons.updateElliotInfoButton(this.isElliotInfoVisible());
        fromButtons.updateElliotInfoModeButton(this.isElliotInfoSimple());
    }

    /**
     * 表示切り替えを処理した場合だけ、呼出元へ再描画を依頼する。
     */
    bool onButtonClick(const string fromObjectName, DrawElliotButtons &fromButtons) {
        if (fromObjectName == fromButtons.getElliotInfoModeButtonName()) {
            if (this.elliotPanel != NULL) {
                this.elliotPanel.setExpanded(!this.elliotPanel.isExpanded());
            } else {
                this.elliotInfoSimple = !this.elliotInfoSimple;
            }

            fromButtons.updateElliotInfoModeButton(this.isElliotInfoSimple());

            return true;
        }

        if (fromObjectName == fromButtons.getElliotInfoButtonName()) {
            if (this.elliotPanel != NULL) {
                this.elliotPanel.setVisible(!this.elliotPanel.isVisible());
            } else {
                this.elliotInfoVisible = !this.elliotInfoVisible;
            }

            fromButtons.updateElliotInfoButton(this.isElliotInfoVisible());

            return true;
        }

        return false;
    }

private:
    /** 通常版が所有する共通パネルへの非所有参照。 */
    DrawElliotPanel *elliotPanel;

    /** 共通パネル未接続時の情報表の表示状態。 */
    bool elliotInfoVisible;

    /** 共通パネル未接続時の情報表の簡易表示状態。 */
    bool elliotInfoSimple;
};

#endif // MSTNG_ZZE_ELLIOT_PANEL_DISPLAY_STATE_MQH
