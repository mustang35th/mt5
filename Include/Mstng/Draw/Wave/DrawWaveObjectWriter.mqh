//+------------------------------------------------------------------+
//|                                         DrawWaveObjectWriter.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DRAW_WAVE_OBJECT_WRITER_MQH
#define MSTNG_DRAW_WAVE_OBJECT_WRITER_MQH

#include <Mstng\Common\DrawSyncTiming.mqh>
#include <Mstng\Draw\Cache\DrawLayerOrder.mqh>

/**
 * 波動文字・水平線・FEの描画要求と反映値を保持する。
 */
struct DrawWaveObjectValue {
    /** 専用接頭辞を含む名前。 */
    string name;

    /** 描画要求元の識別名。固定名とは別に画面外ラベルの照合に使う。 */
    string sourceName;

    /** オブジェクト種類ごとの表示順。 */
    int slot;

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

    /** 時間足ごとの最新Waveを除く波動ラベルの場合true。 */
    bool history;

    /** 今回の要求が同じ位置の反映済みラベルをそのまま使う場合true。 */
    bool reusedInPlace;

    /** 全設定の送信に成功した場合true。 */
    bool valid;

    /** 削除通知を照合して消失を確認した場合のみ、同名の1件を再作成する。 */
    bool missing;
};

/**
 * 波動文字・水平線・FEの作成と差分設定をチャートへ送信する。
 * 反映値の保持と失敗時の再描画は呼び出し側で管理する。
 */
class DrawWaveObjectWriter {
public:
    /**
     * 種別ごとの固定設定を含めて新規作成する。
     */
    static bool create(const DrawWaveObjectValue &fromValue) {
        // 背景専用の水平線はパネルの前後関係を変えない。
        if (fromValue.type != OBJ_TREND) {
            DrawLayerOrder::invalidate(frontWave);
        }

        bool created = false;
        if (fromValue.type == OBJ_TEXT) {
            DrawWorkload::recordCheck(waveTextCreates);
            created = DrawSyncTiming::command(ObjectCreate(0, fromValue.name, OBJ_TEXT, 0, fromValue.timeFrom, fromValue.priceFrom));
        } else if (fromValue.type == OBJ_TREND) {
            DrawWorkload::recordCheck(waveTrendCreates);
            created = DrawSyncTiming::command(ObjectCreate(0, fromValue.name, OBJ_TREND, 0,
                fromValue.timeFrom, fromValue.priceFrom, fromValue.timeTo, fromValue.priceTo));
        } else if (fromValue.type == OBJ_EXPANSION) {
            DrawWorkload::recordCheck(waveFeCreates);
            created = DrawSyncTiming::command(ObjectCreate(0, fromValue.name, OBJ_EXPANSION, 0,
                fromValue.timeFrom, fromValue.priceFrom, fromValue.timeTo, fromValue.priceTo,
                fromValue.timeThird, fromValue.priceThird));
        }

        if (!created || !DrawSyncTiming::command(ObjectSetInteger(0, fromValue.name, OBJPROP_BACK, fromValue.type == OBJ_TREND))) {
            if (fromValue.type == OBJ_TREND) {
                DrawLayerOrder::invalidate(frontWave);
            }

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

        return DrawWaveObjectWriter::update(fromValue, fromValue, true);
    }

    /**
     * 座標・文字・色・線設定の変更箇所だけ送信する。
     */
    static bool update(const DrawWaveObjectValue &fromPrevious, const DrawWaveObjectValue &fromNext, const bool fromForce) {
        if (!fromForce && !updateCoordinates(fromPrevious, fromNext)) {
            return false;
        }

        bool colorChanged = fromForce || fromPrevious.drawColor != fromNext.drawColor;
        bool sizeChanged = fromForce || fromPrevious.size != fromNext.size;
        bool styleChanged = fromForce || fromPrevious.style != fromNext.style;
        if (colorChanged && !DrawSyncTiming::command(ObjectSetInteger(0, fromNext.name, OBJPROP_COLOR, fromNext.drawColor))) {
            return false;
        }

        if (fromNext.type == OBJ_TEXT) {
            return updateTextProperties(fromPrevious, fromNext, fromForce, sizeChanged);
        }

        if (!updateLineProperties(fromNext, sizeChanged, styleChanged)) {
            return false;
        }

        if (fromNext.type == OBJ_EXPANSION && (colorChanged || sizeChanged || styleChanged)) {
            return updateExpansionProperties(fromNext, colorChanged, sizeChanged, styleChanged);
        }

        return true;
    }

private:
    /**
     * 種類に応じて変更されたアンカーだけを順に移動する。
     */
    static bool updateCoordinates(const DrawWaveObjectValue &fromPrevious, const DrawWaveObjectValue &fromNext) {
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

        return true;
    }

    /**
     * 文字と説明文の差分を送信し、空の説明文への変更も反映する。
     */
    static bool updateTextProperties(const DrawWaveObjectValue &fromPrevious, const DrawWaveObjectValue &fromNext,
            const bool fromForce, const bool fromSizeChanged) {
        if (((fromForce && fromNext.tooltip != "")
                    || (!fromForce && fromPrevious.tooltip != fromNext.tooltip))
                && !DrawSyncTiming::command(ObjectSetString(0, fromNext.name, OBJPROP_TOOLTIP, fromNext.tooltip))) {
            return false;
        }

        if ((fromSizeChanged && !DrawSyncTiming::command(ObjectSetInteger(0, fromNext.name, OBJPROP_FONTSIZE, fromNext.size)))
                || ((fromForce || fromPrevious.text != fromNext.text)
                    && !DrawSyncTiming::command(ObjectSetString(0, fromNext.name, OBJPROP_TEXT, fromNext.text)))
                || ((fromForce || fromPrevious.font != fromNext.font)
                    && !DrawSyncTiming::command(ObjectSetString(0, fromNext.name, OBJPROP_FONT, fromNext.font)))) {
            return false;
        }

        return true;
    }

    /**
     * 通常線とFEに共通する線幅・スタイルを更新する。
     */
    static bool updateLineProperties(const DrawWaveObjectValue &fromNext,
            const bool fromSizeChanged, const bool fromStyleChanged) {
        if ((fromSizeChanged && !DrawSyncTiming::command(ObjectSetInteger(0, fromNext.name, OBJPROP_WIDTH, fromNext.size)))
                || (fromStyleChanged && !DrawSyncTiming::command(ObjectSetInteger(0, fromNext.name, OBJPROP_STYLE, fromNext.style)))) {
            return false;
        }

        return true;
    }

    /**
     * FEの5水準に変更された属性を反映する。
     */
    static bool updateExpansionProperties(const DrawWaveObjectValue &fromNext,
            const bool fromColorChanged, const bool fromSizeChanged, const bool fromStyleChanged) {
        for (int i = 0; i < 5; i++) {
            if ((fromColorChanged && !DrawSyncTiming::command(ObjectSetInteger(0, fromNext.name, OBJPROP_LEVELCOLOR, i, fromNext.drawColor)))
                    || (fromSizeChanged && !DrawSyncTiming::command(ObjectSetInteger(0, fromNext.name, OBJPROP_LEVELWIDTH, i, fromNext.size)))
                    || (fromStyleChanged && !DrawSyncTiming::command(ObjectSetInteger(0, fromNext.name, OBJPROP_LEVELSTYLE, i, fromNext.style)))) {
                return false;
            }
        }

        return true;
    }
};

#endif // MSTNG_DRAW_WAVE_OBJECT_WRITER_MQH
