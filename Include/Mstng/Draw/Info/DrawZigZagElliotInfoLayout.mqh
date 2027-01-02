//+------------------------------------------------------------------+
//|                                   DrawZigZagElliotInfoLayout.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DRAW_ZIGZAG_ELLIOT_INFO_LAYOUT_MQH
#define MSTNG_DRAW_ZIGZAG_ELLIOT_INFO_LAYOUT_MQH

/**
 * ZigZagElliotの右側情報欄で共用する幅・余白・縦位置を定義する。
 * 右端基準の座標と各ラベルのアンカーを組み合わせ、画面幅に追従する。
 */
class DrawZigZagElliotInfoLayout {
public:
    /**
     * 通常版の起動時に、チャートとテスターで同じ表示幅を設定する。
     */
    static void configure(const bool fromCompact) {
        compact = fromCompact;
    }

    /**
     * 日時の見出しと銘柄名をコンパクトに配置する場合true。
     */
    static bool isCompact() { return compact; }

    /**
     * 情報欄の共通幅を返す。
     */
    static int getWidth() {
        if (compact) {
            return 240;
        }

        return 280;
    }

    /**
     * チャート右端に確保する最小余白を返す。
     */
    static int getMinimumRightDistance() { return 5; }

    /**
     * 銘柄の右に時間足を表示する。コンパクト時は接頭辞・接尾辞と[G]を含めて調整する。
     * MS Gothicの半角文字に対し、時間足と間隔を除いた約170pxを割り当てる。
     */
    static int getHeaderFontSize(const int fromSymbolLength = 0) {
        if (!compact) {
            return 30;
        }

        if (fromSymbolLength <= 10) {
            return 24;
        }

        return MathMax(8, 255 / fromSymbolLength);
    }

    /**
     * 項目名の右に揃える日時・方式の開始位置を返す。
     */
    static int getTimeValueLeftOffset() { return 40; }

    /**
     * JST・サーバー・M5日時に共用する文字サイズを返す。
     */
    static int getTimeFontSize() {
        if (compact) {
            return 13;
        }

        return 14;
    }

    /**
     * H・L・A・Bの価格を右揃えする位置を返す。
     */
    static int getPriceValueRightOffset() {
        if (compact) {
            return 128;
        }

        return getWidth() / 2 - 8;
    }

    /**
     * D・S・円換算値幅の項目名を置く右列の開始位置を返す。
     */
    static int getSecondaryTitleLeftOffset() {
        if (compact) {
            return 134;
        }

        return getWidth() / 2 + 8;
    }

    /**
     * D・Sの項目名のすぐ右に揃える数値の開始位置を返す。
     */
    static int getSecondaryValueLeftOffset() { return getSecondaryTitleLeftOffset() + 32; }

    /**
     * D Jpyの項目名のすぐ右に揃える数値の開始位置を返す。
     */
    static int getJpyValueLeftOffset() { return getSecondaryTitleLeftOffset() + 64; }

    /**
     * 情報欄内の左位置を、チャート右端からの距離へ変換する。
     *
     * @param fromRightDistance 情報欄とチャート右端の間の余白
     * @param fromLeftOffset 情報欄の左端からの位置
     * @return 右上・右下基準のオブジェクトへ設定するX距離
     */
    static int getXDistance(int fromRightDistance, int fromLeftOffset = 0) {
        int rightDistance = fromRightDistance;
        if (rightDistance < getMinimumRightDistance()) {
            rightDistance = getMinimumRightDistance();
        }

        return rightDistance + getWidth() - fromLeftOffset;
    }

    /**
     * コンパクト時は時差を独立した見出しに置き、日時には年と秒を残す。
     */
    static int getJstTop() {
        if (compact) {
            return 191;
        }

        return 180;
    }

    /**
     * 秒までの日時と実行時間を重ねずに配置する行間を返す。
     */
    static int getTimeRowHeight() {
        if (compact) {
            return 19;
        }

        return 22;
    }

    /**
     * サーバー日時の上端を返す。
     */
    static int getServerTop() { return getJstTop() + getTimeRowHeight(); }

    /**
     * 更新診断の上端を返す。
     */
    static int getExecutionTop() { return getServerTop() + getTimeRowHeight(); }

    /**
     * 時計の下に置く処理時間欄の上端を返す。
     */
    static int getProcessingTop() { return 248; }

    /**
     * 処理時間欄の2行を含む下端を返す。
     */
    static int getProcessingBottom() { return getProcessingTop() + 32; }

    /**
     * 処理時間欄の下へ8px空けた通貨強弱欄の上端を返す。
     */
    static int getStrengthTop() { return getProcessingBottom() + 8; }

    /**
     * 情報欄の幅から横の余白を引き、上段は2個、下段は3個で等分する。
     */
    static int getButtonWidth(const bool fromUpperRow = false) {
        if (fromUpperRow) {
            return (getWidth() - getButtonGap()) / 2;
        }

        return (getWidth() - 2 * getButtonGap()) / 3;
    }

    /**
     * 操作ボタン間の余白を返す。
     */
    static int getButtonGap() {
        if (compact) {
            return 6;
        }

        return 8;
    }

    /**
     * 最長の「波動情報:OFF」がボタン内に収まる文字サイズを返す。
     */
    static int getButtonFontSize() {
        if (compact) {
            return 8;
        }

        return 9;
    }

private:
    /** プログラムごとの表示設定。設定を行わない既存の呼び出し元は標準幅を使う。 */
    static bool compact;
};

bool DrawZigZagElliotInfoLayout::compact = false;

#endif
