//+------------------------------------------------------------------+
//|                                    ElliotWaveLabelFrameCache.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DRAW_ELLIOT_WAVE_LABEL_FRAME_CACHE_MQH
#define MSTNG_DRAW_ELLIOT_WAVE_LABEL_FRAME_CACHE_MQH

#include <Mstng\Draw\Wave\DrawWaveObjectCache.mqh>
#include <Mstng\Draw\Wave\Label\ElliotWaveLabelTextCache.mqh>
#include <Mstng\Elliot\Elliot.mqh>

/**
 * 波動ラベルの配置・書式・親情報の比較に使用する時間足ごとの表示条件。
 */
struct ElliotWaveLabelLayout {
    /** 名前の接頭辞。 */
    string name;

    /** 銘柄名。 */
    string symbolName;

    /** 表示時間足。 */
    int timeFrame;

    /** 価格の小数桁数。 */
    int digits;

    /** ポイント単位。 */
    double point;

    /** 上位足の表示数。 */
    int higherCount;

    /** 右側の予約幅。 */
    int rightWidth;

    /** 右端の位置補正。 */
    bool adjustRightBoundary;

    /** 上下FIT。 */
    bool clampVertical;

    /** 親情報の表示。 */
    bool parentVisible;

    /** 親情報の表示範囲。 */
    int parentRange;

    /** 高値側の位置。 */
    double upLevel;

    /** 安値側の位置。 */
    double downLevel;

    /** 時間足別の文字サイズ。 */
    int fontSize;

    /** 基準文字の高さ。 */
    uint fontPixelHeight;

    /** 文字間隔。 */
    int pixelDistance;

    /** 上昇色。 */
    color upColor;

    /** 下降色。 */
    color downColor;

    /** 未確定の上昇色。 */
    color pendingUpColor;

    /** 未確定の下降色。 */
    color pendingDownColor;

    /** 基準文字サイズ。 */
    int baseFontSize;

    /** フォント名。 */
    string fontFace;

    /**
     * 前回と同じ配置と書式を使用できる場合true。
     */
    bool matches(const ElliotWaveLabelLayout &fromOther) const {
        return this.name == fromOther.name
            && this.symbolName == fromOther.symbolName
            && this.timeFrame == fromOther.timeFrame
            && this.digits == fromOther.digits
            && this.point == fromOther.point
            && this.higherCount == fromOther.higherCount
            && this.rightWidth == fromOther.rightWidth
            && this.adjustRightBoundary == fromOther.adjustRightBoundary
            && this.clampVertical == fromOther.clampVertical
            && this.parentVisible == fromOther.parentVisible
            && this.parentRange == fromOther.parentRange
            && this.upLevel == fromOther.upLevel
            && this.downLevel == fromOther.downLevel
            && this.fontSize == fromOther.fontSize
            && this.fontPixelHeight == fromOther.fontPixelHeight
            && this.pixelDistance == fromOther.pixelDistance
            && this.upColor == fromOther.upColor
            && this.downColor == fromOther.downColor
            && this.pendingUpColor == fromOther.pendingUpColor
            && this.pendingDownColor == fromOther.pendingDownColor
            && this.baseFontSize == fromOther.baseFontSize
            && this.fontFace == fromOther.fontFace;
    }
};

/**
 * 本文キャッシュに含まれないWaveの構成と、親区間の基準になるポイント0。
 */
struct ElliotLabelWaveState {
    /** 描画名と最新判定に使う番号。 */
    int index;

    /** 最終ラベルの確定状態。 */
    bool confirmed;

    /** ポイント0を含む件数。 */
    int count;

    /** 起点の時刻。 */
    datetime startTime;

    /** 起点の価格。 */
    double startRate;

    /** 起点の波番号。 */
    int startIndex;
};

/**
 * 一つの時間足が占める描画要求と本文の範囲。直前の描画だけを参照する。
 */
struct ElliotLabelFrameState {
    /** 直前に描画した場合の世代番号。 */
    ulong generation;

    /** 配置・書式・親情報の設定。 */
    ElliotWaveLabelLayout layout;

    /** 反映済みの要求の先頭。 */
    int start;

    /** 本文キャッシュの先頭。 */
    int textStart;

    /** 描画したラベル数。 */
    int count;

    /** 波動の並びと各起点。 */
    ElliotLabelWaveState waves[];
};

/**
 * 上位足から現在足までの最大4段を独立して照合する。
 * 全点の入力と表示条件が一致した段だけ、反映済みの要求を元の順番で使用する。
 */
class ElliotWaveLabelFrameCache {
public:
    /**
     * 初回はすべての時間足を通常描画する。
     */
    ElliotWaveLabelFrameCache() {
        this.clear();
    }

    /**
     * 履歴再取得・描画失敗・終了時に過去の要求との対応を破棄する。
     */
    void clear() {
        this.view = "";
        this.generation = 0;
        for (int i = 0; i < ArraySize(this.frames); i++) {
            this.frames[i].generation = 0;
            ArrayFree(this.frames[i].waves);
        }
    }

    /**
     * 価格系列や表示範囲が変わった場合は前回の配置を使用しない。
     */
    void begin(const string fromView) {
        if (fromView != this.view) {
            this.clear();
            this.view = fromView;
        }

        this.generation++;
    }

    /**
     * 上位足の欠落や並びの変化も確認し、要求の一括登録に成功した場合だけ本文位置を進める。
     */
    bool reuse(const int fromLane, const ElliotWaveLabelLayout &fromLayout, Elliot &fromElliot,
            DrawWaveObjectCache *fromObjects, ElliotWaveLabelTextCache *fromTexts) {
        if (this.view == "" || fromLane < 0 || fromLane >= ArraySize(this.frames)
                || this.frames[fromLane].generation == 0
                || this.frames[fromLane].generation + 1 != this.generation
                || !this.frames[fromLane].layout.matches(fromLayout)
                || this.frames[fromLane].start != fromObjects.requestCount()
                || this.frames[fromLane].textStart != fromTexts.position()
                || !matchesWaves(this.frames[fromLane], fromElliot, fromTexts)
                || !fromObjects.reuseTexts(this.frames[fromLane].start, this.frames[fromLane].count)) {
            return false;
        }

        fromTexts.skip(this.frames[fromLane].count);
        this.frames[fromLane].generation = this.generation;

        return true;
    }

    /**
     * 全ポイントの描画要求を作成できた足だけを保存する。画面外の除外や計測失敗時は再試行する。
     */
    void remember(const int fromLane, const ElliotWaveLabelLayout &fromLayout, Elliot &fromElliot,
            const int fromStart, const int fromTextStart, const int fromCount) {
        int total = fromElliot.waveList.Total();
        if (this.view == "" || fromLane < 0 || fromLane >= ArraySize(this.frames)
                || fromCount <= 0 || total <= 0 || total > fromCount
                || ArrayResize(this.frames[fromLane].waves, total) != total) {
            return;
        }

        int count = 0;
        for (int i = 0; i < total; i++) {
            Wave *wave = fromElliot.waveList.At(i);
            if (wave == NULL || wave.zigZagPointList.Total() < 2 || !sameMarket(fromElliot, wave)) {
                return;
            }

            ZigZagPoint *first = wave.zigZagPointList.At(0);
            if (first == NULL) {
                return;
            }

            this.frames[fromLane].waves[i].index = wave.index;
            this.frames[fromLane].waves[i].confirmed = wave.isConfirmed;
            this.frames[fromLane].waves[i].count = wave.zigZagPointList.Total();
            this.frames[fromLane].waves[i].startTime = first.barTime;
            this.frames[fromLane].waves[i].startRate = first.rate;
            this.frames[fromLane].waves[i].startIndex = first.elliotIndex;
            count += wave.zigZagPointList.Total() - 1;
        }

        if (count != fromCount) {
            return;
        }

        this.frames[fromLane].start = fromStart;
        this.frames[fromLane].textStart = fromTextStart;
        this.frames[fromLane].count = count;
        this.frames[fromLane].layout = fromLayout;
        this.frames[fromLane].generation = this.generation;
    }

private:
    /** 現在足と上位3足の照合情報。 */
    ElliotLabelFrameState frames[4];

    /** 価格系列と表示範囲の識別値。 */
    string view;

    /** 今回の描画番号。 */
    ulong generation;

    /**
     * 親値幅と時間足名の計算が同一の市場情報に基づくことを確認する。
     */
    static bool sameMarket(Elliot &fromElliot, Wave *fromWave) {
        return fromWave.marketContext.symbolName == fromElliot.marketContext.symbolName
            && fromWave.marketContext.timeFrame == fromElliot.marketContext.timeFrame
            && fromWave.marketContext.digits == fromElliot.marketContext.digits;
    }

    /**
     * 起点・確定状態・各点の時刻・価格・波番号と本文の入力を比較する。
     */
    static bool matchesWaves(const ElliotLabelFrameState &fromFrame, Elliot &fromElliot,
            ElliotWaveLabelTextCache *fromTexts) {
        int total = fromElliot.waveList.Total();
        if (total != ArraySize(fromFrame.waves)) {
            return false;
        }

        int index = fromFrame.textStart;
        bool upper = fromElliot.marketContext.timeFrame > Period();
        for (int i = 0; i < total; i++) {
            Wave *wave = fromElliot.waveList.At(i);
            if (wave == NULL || wave.index != fromFrame.waves[i].index
                    || wave.isConfirmed != fromFrame.waves[i].confirmed
                    || wave.zigZagPointList.Total() != fromFrame.waves[i].count || !sameMarket(fromElliot, wave)) {
                return false;
            }

            ZigZagPoint *first = wave.zigZagPointList.At(0);
            if (first == NULL || first.barTime != fromFrame.waves[i].startTime
                    || first.rate != fromFrame.waves[i].startRate || first.elliotIndex != fromFrame.waves[i].startIndex) {
                return false;
            }

            for (int j = 1; j < fromFrame.waves[i].count; j++) {
                ZigZagPoint *point = wave.zigZagPointList.At(j);
                if (!fromTexts.matchesPoint(index++, point, upper)) {
                    return false;
                }
            }
        }

        return true;
    }
};

#endif // MSTNG_DRAW_ELLIOT_WAVE_LABEL_FRAME_CACHE_MQH
