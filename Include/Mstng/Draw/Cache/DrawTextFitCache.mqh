//+------------------------------------------------------------------+
//|                                             DrawTextFitCache.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DRAW_TEXT_FIT_CACHE_MQH
#define MSTNG_DRAW_TEXT_FIT_CACHE_MQH

/**
 * フォント条件ごとの実測幅または省略済み文字列。
 */
struct DrawTextFitEntry {
    /** 実測・省略の種別と入力条件を区別するキー。 */
    string key;

    /** 省略後の文字列。実測幅の項目では空文字。 */
    string text;

    /** 実測した幅。省略結果の項目では0。 */
    uint width;
};

/**
 * 共通表・パネルの実測幅と省略結果を合わせて最大512件保持する。
 * 複数のフォント条件を区別し、DPI変更・上限到達時には保持分を破棄する。
 */
class DrawTextFitCache {
public:
    /**
     * 画面条件を未取得の状態で初期化する。
     */
    DrawTextFitCache() {
        this.dpi = 0;
    }

    /**
     * 実測で収まる最長の省略文字列を返す。計測失敗を含む結果は保存しない。
     * @param fromSkipFontOnHit 省略結果だけを使う呼出元で、再利用時のフォント選択を省略する。
     */
    string fitText(const string fromText, const int fromWidth,
            const string fromFontFace, const int fromSize, const bool fromSkipFontOnHit = false) {
        if (fromWidth <= 0) {
            return "";
        }

        int currentDpi = (int)TerminalInfoInteger(TERMINAL_SCREEN_DPI);
        if (this.dpi != currentDpi) {
            this.clear();
            this.dpi = currentDpi;
        }

        // フォント名の長さを含め、区切り文字を含む名前でも別条件と衝突させない。
        string context = IntegerToString(StringLen(fromFontFace)) + ":" + fromFontFace
            + ":" + IntegerToString(fromSize) + ":";
        string key = "F:" + IntegerToString(fromWidth) + ":" + context + fromText;
        int index = this.find(key);
        bool cached = index < ArraySize(this.entries) && this.entries[index].key == key;
        if ((!cached || !fromSkipFontOnHit) && !TextSetFont(fromFontFace, -10 * fromSize)) {
            return this.fallback(fromText, fromWidth, fromSize);
        }

        if (cached) {
            return this.entries[index].text;
        }

        uint width = 0;
        if (!this.measure(context, fromText, width)) {
            return this.fallback(fromText, fromWidth, fromSize);
        }
        if ((int)width <= fromWidth) {
            this.store(key, fromText, 0);

            return fromText;
        }

        bool succeeded = true;
        for (int i = StringLen(fromText) - 1; i >= 0; i--) {
            string text = StringSubstr(fromText, 0, i) + "…";
            if (!this.measure(context, text, width)) {
                succeeded = false;
                continue;
            }
            if ((int)width <= fromWidth) {
                if (succeeded) {
                    this.store(key, text, 0);
                }

                return text;
            }
        }

        if (succeeded) {
            this.store(key, "", 0);
        }

        return "";
    }

    /**
     * 保持する文字列と幅を解放する。
     */
    void clear() {
        ArrayFree(this.entries);
    }

protected:
    /** キー昇順の実測幅・省略結果。 */
    DrawTextFitEntry entries[];

    /** 計測時の画面DPI。 */
    int dpi;

    /**
     * キーが存在する位置または挿入位置を二分探索する。
     */
    int find(const string fromKey) {
        int left = 0;
        int right = ArraySize(this.entries);
        while (left < right) {
            int middle = left + (right - left) / 2;
            if (StringCompare(this.entries[middle].key, fromKey) < 0) {
                left = middle + 1;
            } else {
                right = middle;
            }
        }

        return left;
    }

    /**
     * 成功した実測幅だけを保存する。幅0も従来の計測結果として扱う。
     */
    bool measure(const string fromContext, const string fromText, uint &toWidth) {
        string key = "M:" + fromContext + fromText;
        int index = this.find(key);
        if (index < ArraySize(this.entries) && this.entries[index].key == key) {
            toWidth = this.entries[index].width;

            return true;
        }

        uint height = 0;
        toWidth = 0;
        if (!TextGetSize(fromText, toWidth, height)) {
            return false;
        }

        this.store(key, "", toWidth);

        return true;
    }

    /**
     * 上限到達時は古い保持分を破棄して最新値の保存を続ける。
     * 領域確保やDPI取得の失敗は表示結果へ影響させない。
     */
    void store(const string fromKey, const string fromText, const uint fromWidth) {
        if (this.dpi <= 0) {
            return;
        }

        int count = ArraySize(this.entries);
        if (count >= 512) {
            this.clear();
            count = 0;
        }

        int index = this.find(fromKey);
        if (ArrayResize(this.entries, count + 1, 64) != count + 1) {
            return;
        }

        for (int i = count; i > index; i--) {
            this.entries[i] = this.entries[i - 1];
        }

        this.entries[index].key = fromKey;
        this.entries[index].text = fromText;
        this.entries[index].width = fromWidth;
    }

    /**
     * フォント選択・元文字列の計測失敗時に従来の文字数制限へ戻す。
     */
    string fallback(const string fromText, const int fromWidth, const int fromSize) {
        int limit = MathMax(1, fromWidth / MathMax(1, fromSize));
        if (StringLen(fromText) <= limit) {
            return fromText;
        }

        return StringSubstr(fromText, 0, limit - 1) + "…";
    }
};

#endif // MSTNG_DRAW_TEXT_FIT_CACHE_MQH
