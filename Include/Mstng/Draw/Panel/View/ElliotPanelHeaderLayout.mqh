//+------------------------------------------------------------------+
//|                                      ElliotPanelHeaderLayout.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ELLIOT_PANEL_HEADER_LAYOUT_MQH
#define MSTNG_ELLIOT_PANEL_HEADER_LAYOUT_MQH

#include <Mstng\Draw\Panel\ElliotPanelControls.mqh>
#include <Mstng\Draw\Panel\ElliotPanelCorrectionFilter.mqh>
#include <Mstng\Draw\Panel\ElliotPanelLayout.mqh>

/**
 * 波動パネルの見出しで履歴操作、補正比較と時刻に割り当てる領域を決める。
 */
class ElliotPanelHeaderLayout {
public:
    /** 履歴操作の見出し幅。 */
    int navigationLabelWidth;

    /** 履歴操作の横位置補正。 */
    int navigationOffset;

    /** タイトル幅。 */
    int titleWidth;

    /** 時刻の左端。 */
    int timeLeft;

    /** 時刻幅。 */
    int timeWidth;

    /** 補足情報の幅。 */
    int metadataWidth;

    /** 保存比較ボタンの左端。 */
    int buttonLeft;

    /** 保存比較ボタンの上端。 */
    int buttonTop;

    /** 絞り込みボタンの幅。 */
    int filterWidth;

    /** 絞り込みボタンの上端。 */
    int filterTop;

    /** 狭い幅で絞り込みの展開を閉じる場合true。 */
    bool closeFilter;

    /** 自動復帰ボタンの左端。非表示は0。 */
    int autoReturnLeft;

    /** 保存アラート絞り込みボタンの左端。非表示は0。 */
    int alertFilterLeft;

    /** 保存波動・アラート切替ボタンの左端。 */
    int savedSourceLeft;

    /**
     * 補足行の右側をボタンに割り当てる。時刻のみ更新するときも同じ幅を使用する。
     */
    void reserveOptions(const int fromLeft, const ElliotPanelControls &fromControls) {
        this.savedSourceLeft = 0;
        this.alertFilterLeft = 0;
        this.autoReturnLeft = 0;
        if (fromControls.alertFilterEnabled && this.metadataWidth >= 134) {
            this.metadataWidth -= 128;
            this.alertFilterLeft = fromLeft + this.metadataWidth + 4;
        }

        if (fromControls.autoReturnSeconds >= 0 && (fromControls.savedMode || fromControls.isManualComparison())
                && this.metadataWidth >= 110) {
            this.metadataWidth -= 104;
            this.autoReturnLeft = fromLeft + this.metadataWidth + 4;
        }

        if (fromControls.savedMode && fromControls.alertSourceCount != 0 && this.metadataWidth >= 144) {
            this.metadataWidth -= 136;
            this.savedSourceLeft = fromLeft + this.metadataWidth + 4;
        }
    }

    /**
     * パネルの基本配置に、保存モードと補正比較の有無を反映する。
     */
    void prepare(const ElliotPanelLayout &fromLayout, const bool fromSavedMode, const bool fromHasComparison) {
        bool wide = fromLayout.panelWidth >= 480;
        int comparisonWidth = 112;
        this.navigationLabelWidth = 0;
        this.navigationOffset = 0;
        this.titleWidth = fromLayout.titleWidth;
        if (fromSavedMode && wide) {
            this.navigationLabelWidth = comparisonWidth;
            if (fromLayout.isHeaderStacked()) {
                this.navigationOffset = comparisonWidth;
            } else {
                this.titleWidth -= comparisonWidth;
            }
        }

        this.timeLeft = fromLayout.contentLeft;
        this.timeWidth = fromLayout.contentWidth;
        this.metadataWidth = fromLayout.contentWidth;
        this.closeFilter = false;
        if (!fromHasComparison) {
            return;
        }

        this.buttonLeft = fromLayout.navigationLeft + this.navigationOffset - this.navigationLabelWidth;
        this.buttonTop = fromLayout.navigationTop;
        if (this.navigationLabelWidth == 0) {
            this.buttonLeft = this.timeLeft;
            this.buttonTop = fromLayout.timeTop;
            this.timeLeft += comparisonWidth;
            this.timeWidth = MathMax(1, this.timeWidth - comparisonWidth);
        }

        this.filterWidth = 82;
        if (wide) {
            this.filterWidth = 118;
            this.filterTop = fromLayout.timeTop;
            this.timeWidth -= this.filterWidth + 4;
        } else if (!ElliotPanelCorrectionFilter::isCompact(fromLayout.panelWidth)) {
            this.filterTop = fromLayout.navigationTop;
        } else {
            this.closeFilter = true;
            this.filterTop = fromLayout.metadataTop;
            this.metadataWidth -= this.filterWidth + 4;
        }
    }
};

#endif // MSTNG_ELLIOT_PANEL_HEADER_LAYOUT_MQH
