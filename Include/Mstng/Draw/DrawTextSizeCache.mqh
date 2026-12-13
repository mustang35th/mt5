//+------------------------------------------------------------------+
//|                                            DrawTextSizeCache.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DRAW_TEXT_SIZE_CACHE_MQH
#define MSTNG_DRAW_TEXT_SIZE_CACHE_MQH

/**
 * 同じフォント設定で実測した文字列とサイズ。
 */
struct DrawTextSizeEntry {
    /** 実測対象の文字列。 */
    string text;

    /** 実測幅。 */
    uint width;

    /** 実測高さ。 */
    uint height;
};

/**
 * フォント・サイズ・DPIが同じ文字列の実測サイズを最大256件保持する。
 * 利用前にprepareを呼び、取得までの間に他のフォントを選択しないこと。
 */
class DrawTextSizeCache {
public:
    /**
     * 未選択状態で初期化する。
     */
    DrawTextSizeCache() {
        this.prepared = false;
        this.fontSize = 0;
        this.dpi = 0;
    }

    /**
     * 描画用フォントを選択し、計測条件が変わった場合だけ保持サイズを破棄する。
     */
    bool prepare(const string fromFontName, const int fromFontSize) {
        this.prepared = false;
        int currentDpi = (int)TerminalInfoInteger(TERMINAL_SCREEN_DPI);
        if (!TextSetFont(fromFontName, fromFontSize)) {
            return false;
        }

        if (this.fontName != fromFontName || this.fontSize != fromFontSize || this.dpi != currentDpi) {
            ArrayFree(this.entries);
            this.fontName = fromFontName;
            this.fontSize = fromFontSize;
            this.dpi = currentDpi;
        }

        this.prepared = true;

        return true;
    }

    /**
     * フォント条件を描画キーへ含め、DPI変更時もラベルを再配置できるようにする。
     */
    string getContextKey() {
        return StringFormat("%s:%d:%d", this.fontName, this.fontSize, this.dpi);
    }

    /**
     * 成功した正の実測サイズだけを再利用する。上限・確保失敗時も実測値は返す。
     */
    bool getSize(const string fromText, uint &toWidth, uint &toHeight) {
        toWidth = 0;
        toHeight = 0;
        if (!this.prepared) {
            return false;
        }

        int count = ArraySize(this.entries);
        int left = 0;
        int right = count;
        while (left < right) {
            int middle = left + (right - left) / 2;
            if (StringCompare(this.entries[middle].text, fromText) < 0) {
                left = middle + 1;
            } else {
                right = middle;
            }
        }

        if (left < count && this.entries[left].text == fromText) {
            toWidth = this.entries[left].width;
            toHeight = this.entries[left].height;

            return true;
        }

        uint width = 0;
        uint height = 0;
        if (!TextGetSize(fromText, width, height) || width == 0 || height == 0) {
            return false;
        }

        if (count < 256 && ArrayResize(this.entries, count + 1, 32) == count + 1) {
            for (int i = count; i > left; i--) {
                this.entries[i] = this.entries[i - 1];
            }

            this.entries[left].text = fromText;
            this.entries[left].width = width;
            this.entries[left].height = height;
        }

        toWidth = width;
        toHeight = height;

        return true;
    }

    /**
     * 保持文字列・実測値を解放し、再選択が必要な状態にする。
     */
    void clear() {
        ArrayFree(this.entries);
        this.prepared = false;
    }

private:
    /** 文字列の昇順で保持する実測サイズ。 */
    DrawTextSizeEntry entries[];

    /** 選択中のフォント名。 */
    string fontName;

    /** TextSetFontへ渡すサイズ。 */
    int fontSize;

    /** 計測時の画面DPI。 */
    int dpi;

    /** 今回のフォント選択に成功した場合true。 */
    bool prepared;
};

#endif
