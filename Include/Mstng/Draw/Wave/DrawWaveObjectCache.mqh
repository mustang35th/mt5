//+------------------------------------------------------------------+
//|                                          DrawWaveObjectCache.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DRAW_WAVE_OBJECT_CACHE_MQH
#define MSTNG_DRAW_WAVE_OBJECT_CACHE_MQH

#include <Mstng\Common\DrawSyncTiming.mqh>
#include <Mstng\Constant\Constant.mqh>
#include <Mstng\Draw\Cache\DrawObjectCheckSchedule.mqh>

/**
 * 波動文字・水平線・FEの描画要求と反映値を保持する。
 */
struct DrawWaveObjectValue {
    /** 専用接頭辞を含む名前。 */
    string name;

    /** チャートオブジェクト種別。 */
    ENUM_OBJECT type;

    /** 一点目の時刻。 */
    datetime timeFrom;

    /** 一点目の価格。 */
    double priceFrom;

    /** 二点目の時刻。 */
    datetime timeTo;

    /** 二点目の価格。 */
    double priceTo;

    /** FEの三点目の時刻。 */
    datetime timeThird;

    /** FEの三点目の価格。 */
    double priceThird;

    /** 文字または線の色。 */
    color drawColor;

    /** 線種。 */
    int style;

    /** 線幅または文字サイズ。 */
    int size;

    /** 表示文字列。 */
    string text;

    /** 明示指定するツールチップ。空文字列は既定表示。 */
    string tooltip;

    /** 文字のフォント。 */
    string font;

    /** アンカーから右端までの実測幅。未計測は0。 */
    int rightWidth;

    /** 文字幅の計測時の画面DPI。 */
    int textDpi;

    /** 全設定の送信に成功した場合true。 */
    bool valid;
};

/**
 * 描画順を保ち、波動文字・水平線・FEの変化した設定だけを送信する。
 * 構成変更位置以降は作り直し、消失確認の同期取得は描画ごとに分散する。
 */
class DrawWaveObjectCache {
public:
    /**
     * 未描画の状態で初期化する。
     */
    DrawWaveObjectCache() {
        this.initialized = false;
        this.requestFailed = false;
    }

    /**
     * 一時描画の削除から独立した接頭辞を返す。
     */
    static string getPrefix() {
        return Constant::PREFIX_FIXED + "WaveObject-";
    }

    /**
     * 次回の描画要求を準備する。
     */
    void begin() {
        this.currentDpi = (int)TerminalInfoInteger(TERMINAL_SCREEN_DPI);
        this.requestFailed = ArrayResize(this.requested, 0) != 0;
        if (!this.initialized) {
            this.initialized = ObjectsDeleteAll(0, getPrefix(), 0, -1) >= 0;
            this.requestFailed = this.requestFailed || !this.initialized;
        }
    }

    /**
     * 時間足の描画要求の先頭位置を返す。
     */
    int requestCount() const { return ArraySize(this.requested); }

    /**
     * 同じ順序で反映済みの波動文字だけを一括登録する。失敗時は通常の要求生成へ戻す。
     */
    bool reuseTexts(const int fromStart, const int fromCount) {
        int end = fromStart + fromCount;
        if (this.requestFailed || fromStart != ArraySize(this.requested) || fromCount <= 0
                || end > ArraySize(this.applied) || this.currentDpi <= 0) {
            return false;
        }

        for (int i = fromStart; i < end; i++) {
            if (!this.applied[i].valid || this.applied[i].type != OBJ_TEXT
                    || this.applied[i].textDpi != this.currentDpi) {
                return false;
            }
        }

        if (ArrayResize(this.requested, end, 128) != end) {
            return false;
        }

        for (int i = fromStart; i < end; i++) {
            this.requested[i] = this.applied[i];
        }

        return true;
    }

    /**
     * 波動または水平線の価格文字を描画順に登録する。
     */
    void addText(const string fromName, const string fromFont, const color fromColor,
            const int fromSize, const string fromText, const datetime fromTime, const double fromPrice,
            const string fromTooltip = "", const int fromRightWidth = 0) {
        DrawWaveObjectValue value;
        ZeroMemory(value);
        value.name = getPrefix() + fromName;
        value.type = OBJ_TEXT;
        value.font = fromFont;
        value.drawColor = fromColor;
        value.size = fromSize;
        value.text = fromText;
        value.tooltip = fromTooltip;
        value.rightWidth = fromRightWidth;
        value.textDpi = this.currentDpi;
        value.timeFrom = fromTime;
        value.priceFrom = fromPrice;
        this.add(value);
    }

    /**
     * 前回と同じ波動文字が左端まで届かない場合、前回の配置を描画順ごと維持する。
     * 画面に一部でも戻ったときは通常の上下位置と右端の計算に戻す。
     *
     * @return 前回の要求を再登録した場合true。
     */
    bool reuseLeftText(const string fromName, const string fromFont, const color fromColor,
            const int fromSize, const string fromText, const datetime fromTime, const string fromTooltip,
            const int fromPointX) {
        int index = ArraySize(this.requested);
        if (index >= ArraySize(this.applied) || !this.applied[index].valid
                || this.applied[index].type != OBJ_TEXT || this.applied[index].rightWidth <= 0
                || fromPointX >= -this.applied[index].rightWidth
                || this.currentDpi <= 0 || this.applied[index].textDpi != this.currentDpi
                || this.applied[index].timeFrom != fromTime || this.applied[index].size != fromSize
                || this.applied[index].drawColor != fromColor || this.applied[index].font != fromFont
                || this.applied[index].name != getPrefix() + fromName
                || this.applied[index].text != fromText || this.applied[index].tooltip != fromTooltip) {
            return false;
        }

        this.add(this.applied[index]);

        return true;
    }

    /**
     * 水平線の区間を描画順に登録する。
     */
    void addLine(const string fromName, const datetime fromTime, const double fromPrice,
            const datetime fromEndTime, const double fromEndPrice, const color fromColor,
            const int fromStyle, const int fromWidth) {
        DrawWaveObjectValue value;
        ZeroMemory(value);
        value.name = getPrefix() + fromName;
        value.type = OBJ_TREND;
        value.timeFrom = fromTime;
        value.priceFrom = fromPrice;
        value.timeTo = fromEndTime;
        value.priceTo = fromEndPrice;
        value.drawColor = fromColor;
        value.style = fromStyle;
        value.size = fromWidth;
        this.add(value);
    }

    /**
     * FEの三点と線設定を登録する。レベルと右延長は従来の表示を使用する。
     */
    void addExpansion(const string fromName, const datetime fromTime, const double fromPrice,
            const datetime fromEndTime, const double fromEndPrice,
            const datetime fromThirdTime, const double fromThirdPrice,
            const color fromColor, const int fromStyle, const int fromWidth) {
        DrawWaveObjectValue value;
        ZeroMemory(value);
        value.name = getPrefix() + fromName;
        value.type = OBJ_EXPANSION;
        value.timeFrom = fromTime;
        value.priceFrom = fromPrice;
        value.timeTo = fromEndTime;
        value.priceTo = fromEndPrice;
        value.timeThird = fromThirdTime;
        value.priceThird = fromThirdPrice;
        value.drawColor = fromColor;
        value.style = fromStyle;
        value.size = fromWidth;
        this.add(value);
    }

    /**
     * 同じ構成の先頭を再利用し、構成が変わった位置以降を描画順に再作成する。
     * 要求準備の失敗時は旧表示を維持し、送信失敗した要素は次回再作成する。
     */
    bool apply(const bool fromDeferChecks = false) {
        if (this.requestFailed) {
            return false;
        }

        int oldCount = ArraySize(this.applied);
        int count = ArraySize(this.requested);

        int retainedCount = 0;
        while (retainedCount < oldCount && retainedCount < count) {
            if (!this.applied[retainedCount].valid
                    || this.applied[retainedCount].name != this.requested[retainedCount].name
                    || this.applied[retainedCount].type != this.requested[retainedCount].type) {
                break;
            }

            retainedCount++;
        }

        // 時間制限は定期的な消失確認だけに適用し、構成変更と設定失敗の復旧は保留しない。
        if (!fromDeferChecks || retainedCount != oldCount || retainedCount != count) {
            retainedCount = this.checks.audit(this.applied, retainedCount);
        }

        for (int i = oldCount - 1; i >= retainedCount; i--) {
            if (!DrawSyncTiming::command(ObjectDelete(0, this.applied[i].name)) && DrawSyncTiming::findObject(0, this.applied[i].name) >= 0) {
                return false;
            }

            this.applied[i].valid = false;
        }

        if (oldCount != count && ArrayResize(this.applied, count) != count) {
            return false;
        }

        bool succeeded = true;
        for (int i = 0; i < count; i++) {
            if (i >= retainedCount) {
                this.applied[i] = this.requested[i];
                if (!this.create(this.requested[i])) {
                    this.applied[i].valid = false;
                    succeeded = false;
                }
                continue;
            }

            if (!this.update(this.applied[i], this.requested[i], false)) {
                this.applied[i].valid = false;
                succeeded = false;
                continue;
            }

            this.applied[i] = this.requested[i];
        }

        return succeeded;
    }

    /**
     * 保留した消失確認で再描画が必要になった場合true。
     */
    bool needsRepair() {
        return this.checks.needsRepair(this.applied);
    }

    /**
     * 手動移動・設定変更した所有要素を次回描画で分析値へ戻す。
     */
    void invalidate(const string fromName) {
        for (int i = 0; i < ArraySize(this.applied); i++) {
            if (this.applied[i].name == fromName) {
                this.applied[i].valid = false;
                return;
            }
        }
    }

    /**
     * 所有する要素と要求値を終了・再初期化時に解放する。
     */
    void clear() {
        if (this.initialized) {
            ObjectsDeleteAll(0, getPrefix(), 0, -1);
        }

        ArrayFree(this.applied);
        ArrayFree(this.requested);
        this.initialized = false;
        this.checks.reset();
    }

private:
    /** 今回の描画で文字幅の照合に使う画面DPI。 */
    int currentDpi;

    /** 初回の残存要素の削除が完了した場合true。 */
    bool initialized;

    /** 要求配列の準備に失敗した場合true。 */
    bool requestFailed;

    /** 描画間で引き継ぐ消失確認の予定と再開位置。 */
    DrawObjectCheckSchedule checks;

    /** 今回の要求値。 */
    DrawWaveObjectValue requested[];

    /** 前回の反映値。 */
    DrawWaveObjectValue applied[];

    /**
     * 分析オブジェクトへの参照を持たず、表示値だけを保存する。
     */
    void add(DrawWaveObjectValue &fromValue) {
        int count = ArraySize(this.requested);
        if (ArrayResize(this.requested, count + 1, 128) != count + 1) {
            this.requestFailed = true;
            return;
        }

        fromValue.valid = true;
        this.requested[count] = fromValue;
    }

    /**
     * 種別ごとの固定設定を含めて新規作成する。
     */
    bool create(const DrawWaveObjectValue &fromValue) {
        bool created = false;
        if (fromValue.type == OBJ_TEXT) {
            created = DrawSyncTiming::command(ObjectCreate(0, fromValue.name, OBJ_TEXT, 0, fromValue.timeFrom, fromValue.priceFrom));
        } else if (fromValue.type == OBJ_TREND) {
            created = DrawSyncTiming::command(ObjectCreate(0, fromValue.name, OBJ_TREND, 0,
                fromValue.timeFrom, fromValue.priceFrom, fromValue.timeTo, fromValue.priceTo));
        } else if (fromValue.type == OBJ_EXPANSION) {
            created = DrawSyncTiming::command(ObjectCreate(0, fromValue.name, OBJ_EXPANSION, 0,
                fromValue.timeFrom, fromValue.priceFrom, fromValue.timeTo, fromValue.priceTo,
                fromValue.timeThird, fromValue.priceThird));
        }

        if (!created || !DrawSyncTiming::command(ObjectSetInteger(0, fromValue.name, OBJPROP_BACK, fromValue.type == OBJ_TREND))) {
            return false;
        }

        if (fromValue.type == OBJ_TEXT) {
            if (!DrawSyncTiming::command(ObjectSetInteger(0, fromValue.name, OBJPROP_ANCHOR, ANCHOR_CENTER))) {
                return false;
            }
        } else if (!DrawSyncTiming::command(ObjectSetInteger(0, fromValue.name, OBJPROP_RAY_RIGHT, fromValue.type == OBJ_EXPANSION))) {
            return false;
        }

        if (fromValue.type == OBJ_EXPANSION) {
            if (!DrawSyncTiming::command(ObjectSetInteger(0, fromValue.name, OBJPROP_SELECTABLE, true))
                    || !DrawSyncTiming::command(ObjectSetInteger(0, fromValue.name, OBJPROP_SELECTED, false))
                    || !DrawSyncTiming::command(ObjectSetInteger(0, fromValue.name, OBJPROP_RAY_LEFT, false))
                    || !DrawSyncTiming::command(ObjectSetInteger(0, fromValue.name, OBJPROP_LEVELS, 5))) {
                return false;
            }

            double levels[] = {0.618, 1.000, 1.272, 1.618, 2.000};
            string texts[] = {"FE 61.8", "FE 100.0", "FE 127.2", "FE 161.8", "FE 200.0"};
            for (int i = 0; i < 5; i++) {
                if (!DrawSyncTiming::command(ObjectSetDouble(0, fromValue.name, OBJPROP_LEVELVALUE, i, levels[i]))
                        || !DrawSyncTiming::command(ObjectSetString(0, fromValue.name, OBJPROP_LEVELTEXT, i, texts[i]))) {
                    return false;
                }
            }
        }

        return this.update(fromValue, fromValue, true);
    }

    /**
     * 座標・文字・色・線設定の変更箇所だけ送信する。
     */
    bool update(const DrawWaveObjectValue &fromPrevious, const DrawWaveObjectValue &fromNext, const bool fromForce) {
        if (!fromForce) {
            if ((fromPrevious.timeFrom != fromNext.timeFrom || fromPrevious.priceFrom != fromNext.priceFrom)
                    && !DrawSyncTiming::command(ObjectMove(0, fromNext.name, 0, fromNext.timeFrom, fromNext.priceFrom))) {
                return false;
            }
            if (fromNext.type != OBJ_TEXT
                    && (fromPrevious.timeTo != fromNext.timeTo || fromPrevious.priceTo != fromNext.priceTo)
                    && !DrawSyncTiming::command(ObjectMove(0, fromNext.name, 1, fromNext.timeTo, fromNext.priceTo))) {
                return false;
            }
            if (fromNext.type == OBJ_EXPANSION
                    && (fromPrevious.timeThird != fromNext.timeThird || fromPrevious.priceThird != fromNext.priceThird)
                    && !DrawSyncTiming::command(ObjectMove(0, fromNext.name, 2, fromNext.timeThird, fromNext.priceThird))) {
                return false;
            }
        }

        bool colorChanged = fromForce || fromPrevious.drawColor != fromNext.drawColor;
        bool sizeChanged = fromForce || fromPrevious.size != fromNext.size;
        bool styleChanged = fromForce || fromPrevious.style != fromNext.style;
        if (colorChanged && !DrawSyncTiming::command(ObjectSetInteger(0, fromNext.name, OBJPROP_COLOR, fromNext.drawColor))) {
            return false;
        }

        if (fromNext.type == OBJ_TEXT) {
            if (((fromForce && fromNext.tooltip != "")
                        || (!fromForce && fromPrevious.tooltip != fromNext.tooltip))
                    && !DrawSyncTiming::command(ObjectSetString(0, fromNext.name, OBJPROP_TOOLTIP, fromNext.tooltip))) {
                return false;
            }

            if ((sizeChanged && !DrawSyncTiming::command(ObjectSetInteger(0, fromNext.name, OBJPROP_FONTSIZE, fromNext.size)))
                    || ((fromForce || fromPrevious.text != fromNext.text)
                        && !DrawSyncTiming::command(ObjectSetString(0, fromNext.name, OBJPROP_TEXT, fromNext.text)))
                    || ((fromForce || fromPrevious.font != fromNext.font)
                        && !DrawSyncTiming::command(ObjectSetString(0, fromNext.name, OBJPROP_FONT, fromNext.font)))) {
                return false;
            }
        } else {
            if ((sizeChanged && !DrawSyncTiming::command(ObjectSetInteger(0, fromNext.name, OBJPROP_WIDTH, fromNext.size)))
                    || (styleChanged && !DrawSyncTiming::command(ObjectSetInteger(0, fromNext.name, OBJPROP_STYLE, fromNext.style)))) {
                return false;
            }
        }

        if (fromNext.type == OBJ_EXPANSION && (colorChanged || sizeChanged || styleChanged)) {
            for (int i = 0; i < 5; i++) {
                if ((colorChanged && !DrawSyncTiming::command(ObjectSetInteger(0, fromNext.name, OBJPROP_LEVELCOLOR, i, fromNext.drawColor)))
                        || (sizeChanged && !DrawSyncTiming::command(ObjectSetInteger(0, fromNext.name, OBJPROP_LEVELWIDTH, i, fromNext.size)))
                        || (styleChanged && !DrawSyncTiming::command(ObjectSetInteger(0, fromNext.name, OBJPROP_LEVELSTYLE, i, fromNext.style)))) {
                    return false;
                }
            }
        }

        return true;
    }
};

#endif // MSTNG_DRAW_WAVE_OBJECT_CACHE_MQH
