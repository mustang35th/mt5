//+------------------------------------------------------------------+
//|                                            ElliotTableLayout.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ELLIOT_TABLE_LAYOUT_MQH
#define MSTNG_ELLIOT_TABLE_LAYOUT_MQH

#include <Mstng\Draw\Cache\DrawChartObjectRegistry.mqh>
#include <Mstng\Draw\Panel\Table\ElliotTableColumnDefinition.mqh>

/**
 * 共通5列の配置を保持し、チャート表と保存パネルの文字サイズ・背景を指定する。
 * 列の横位置はoriginXからの相対位置で、追加列の間隔も呼び出し側から指定できる。
 */
struct ElliotTableLayout {
    /** 表の左端。 */
    int originX;

    /** 行または見出しの上端。 */
    int originY;

    /** 表示フォント。 */
    string fontFace;

    /** 共通5列の相対横位置。 */
    int columnXs[5];

    /** 共通5列の幅。 */
    int columnWidths[5];

    /** 共通5列の文字サイズ。 */
    int columnFontSizes[5];

    /** 時間足見出しの短縮表示。空文字なら従来の見出しを使う。 */
    string timeFrameHeader;

    /** 時間足の文字色。指定しない場合は通常の売買方向色を使う。 */
    color timeFrameColor;

    /** 共通5列の文字の縦補正。 */
    int columnYOffsets[5];

    /** 共通5列の表示有無。 */
    bool columnVisible[5];

    /** セル固有の説明。空文字の場合は表示設定に従う。 */
    string tooltips[5];

    /** セル内の左右余白。 */
    int paddingX;

    /** セル内の上余白。 */
    int paddingY;

    /** 背景・区切りの高さ。 */
    int rowHeight;

    /** 行背景を表示する場合true。 */
    bool showBackground;

    /** 列間の縦区切りを表示する場合true。 */
    bool showSeparators;

    /** 列幅を超える文字を省略する場合true。 */
    bool clipText;

    /** コンパクト幅で波動・F/FE・pipsの3列にまとめる場合true。 */
    bool compactWave;

    /** Elliot列を項目ごとに分割して表示する場合true。 */
    bool splitElliot;

    /** 現在パネルのF/FEの隣に親F/FEを表示する場合true。 */
    bool showParentWave;

    /** 現在・保存パネルの値幅と価格の間にJPY換算を表示する場合true。 */
    bool showJpyPips;

    /** 取得済みレートで換算済みの表示値。 */
    string jpyPipsText;

    /** 保存時の換算率・取得元・時刻の説明。 */
    string jpyPipsTooltip;

    /** GMMAのTrend・Cross列を表示する場合true。 */
    bool showGmma;

    /** GMMA2列の相対横位置。 */
    int gmmaColumnXs[2];

    /** GMMA2列の幅。 */
    int gmmaColumnWidths[2];

    /** Elliot右隣の親波グループを表示する場合true。 */
    bool showParentGroup;

    /** 親波3列の相対横位置。 */
    int parentColumnXs[3];

    /** 親波3列の幅。 */
    int parentColumnWidths[3];

    /** 親区間の日時・価格・取得状態の説明。 */
    string parentTooltip;

    /** 見出し上段のグループ名領域の高さ。0は従来の一段見出し。 */
    int groupHeaderHeight;

    /** 行または見出しの背景色。 */
    color backgroundColor;

    /** 縦区切りの色。 */
    color separatorColor;

    /** 見出し文字の色。 */
    color headerColor;

    /** 背景・区切りのクリック優先度。 */
    long backgroundZOrder;

    /** セル文字のクリック優先度。 */
    long textZOrder;

    /** パネルが所有名を管理する場合の描画先。未指定時は従来の表として描画する。 */
    DrawChartObjectRegistry *objects;

    /**
     * 背景なし・省略なしの5列表示で初期化する。
     */
    ElliotTableLayout() {
        this.originX = 0;
        this.originY = 0;
        this.fontFace = "MS Gothic";
        this.timeFrameHeader = "";
        this.timeFrameColor = clrNONE;
        this.paddingX = 0;
        this.paddingY = 0;
        this.rowHeight = 26;
        this.showBackground = false;
        this.showSeparators = false;
        this.clipText = false;
        this.compactWave = false;
        this.splitElliot = false;
        this.showJpyPips = false;
        this.showParentWave = false;
        this.jpyPipsText = "—";
        this.jpyPipsTooltip = "JPY換算：未記録";
        this.showGmma = false;
        this.showParentGroup = false;
        this.parentTooltip = "";
        this.groupHeaderHeight = 0;
        this.backgroundColor = C'25,31,41';
        this.separatorColor = C'51,61,77';
        this.headerColor = clrWhite;
        this.backgroundZOrder = 20;
        this.textZOrder = 0;
        this.objects = NULL;
        for (int i = 0; i < 5; i++) {
            this.columnXs[i] = 0;
            this.columnWidths[i] = 0;
            this.columnFontSizes[i] = 11;
            this.columnYOffsets[i] = 0;
            this.columnVisible[i] = true;
            this.tooltips[i] = "";
        }

        for (int i = 0; i < 2; i++) {
            this.gmmaColumnXs[i] = 0;
            this.gmmaColumnWidths[i] = 0;
        }

        for (int i = 0; i < 3; i++) {
            this.parentColumnXs[i] = 0;
            this.parentColumnWidths[i] = 0;
        }
    }
};

#endif // MSTNG_ELLIOT_TABLE_LAYOUT_MQH
