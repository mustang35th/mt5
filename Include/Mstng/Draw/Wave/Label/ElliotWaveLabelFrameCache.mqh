//+------------------------------------------------------------------+
//|                                    ElliotWaveLabelFrameCache.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DRAW_ELLIOT_WAVE_LABEL_FRAME_CACHE_MQH
#define MSTNG_DRAW_ELLIOT_WAVE_LABEL_FRAME_CACHE_MQH

#include <Mstng\Common\DrawSyncTiming.mqh>
#include <Mstng\Draw\Wave\DrawWaveObjectCache.mqh>
#include <Mstng\Draw\Wave\Label\ElliotLabelPositionCache.mqh>
#include <Mstng\Draw\Wave\Label\ElliotWaveLabelTextCache.mqh>
#include <Mstng\Elliot\Elliot.mqh>

/** 同時に表示する時間足のレーン数（現在足と上位足）。 */
const int elliotWaveLaneCount = 4;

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
 * 時間足内の一つの波動が占める描画要求と本文の範囲。直前の描画だけを参照する。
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

    /** 非表示点を含む波動の構成と起点。 */
    ElliotLabelWaveState wave;
};

/**
 * 上位足から現在足までの最大4段を独立して照合する。
 * 全点の入力と表示条件が一致した波動だけ、反映済みの要求を元の順番で使用する。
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
        ArrayFree(this.frames);
        this.lastMiss = waveReuseMissing;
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
     * 直前の照合結果をWaveReuseResultの添字で返す。
     */
    int missReason() const { return this.lastMiss; }

    /**
     * 4段の時間足を波動ごとに照合し、変化のない波動だけを描画順に登録する。
     * 同じ画面・同じ入力なら画面外の点も含めて本文の位置を進める。
     */
    bool reuse(const int fromSlot, const ElliotWaveLabelLayout &fromLayout, Elliot &fromElliot,
            DrawWaveObjectCache *fromObjects, ElliotWaveLabelTextCache *fromTexts) {
        this.lastMiss = waveReuseMissing;
        if (this.view == "" || fromSlot < 0 || fromSlot >= ArraySize(this.frames)
                || this.frames[fromSlot].generation == 0
                || this.frames[fromSlot].generation + 1 != this.generation) {
            return false;
        }

        this.lastMiss = waveReuseLayout;
        if (!this.frames[fromSlot].layout.matches(fromLayout)
                || this.frames[fromSlot].textStart != fromTexts.position()) {
            return false;
        }

        this.lastMiss = waveReuseInput;
        Wave *wave = fromElliot.waveList.At(fromSlot / elliotWaveLaneCount);
        if (!matchesWave(this.frames[fromSlot], fromElliot, wave, fromTexts)) {
            return false;
        }

        this.lastMiss = waveReuseRequest;
        int count = this.frames[fromSlot].count;
        int start = fromObjects.requestCount();
        if (count > 0 && !fromObjects.reuseTexts(this.frames[fromSlot].start, count, true)) {
            return false;
        }

        // 非表示点も含む文字列の並びを照合した後、次回の参照先だけを更新する。
        this.frames[fromSlot].start = start;
        fromTexts.skip(this.frames[fromSlot].wave.count - 1);
        this.frames[fromSlot].generation = this.generation;
        this.lastMiss = waveReuseHit;

        return true;
    }

    /**
     * 画面外の除外を含む全点を照合できる場合だけ記録する。
     * 表示要求と本文の件数は独立させ、実測失敗時は呼出元で登録を見送る。
     */
    void remember(const int fromSlot, const ElliotWaveLabelLayout &fromLayout, Elliot &fromElliot,
            const int fromStart, const int fromTextStart, const int fromCount) {
        if (this.view == "" || fromSlot < 0 || fromCount < 0 || fromTextStart >= elliotLabelTextCapacity) {
            return;
        }

        Wave *wave = fromElliot.waveList.At(fromSlot / elliotWaveLaneCount);
        if (wave == NULL || wave.zigZagPointList.Total() < 2 || !sameMarket(fromElliot, wave)) {
            return;
        }

        ZigZagPoint *first = wave.zigZagPointList.At(0);
        if (first == NULL) {
            return;
        }

        int previous = ArraySize(this.frames);
        if (fromSlot >= previous) {
            if (ArrayResize(this.frames, fromSlot + 1, 16) != fromSlot + 1) {
                return;
            }

            for (int i = previous; i < fromSlot; i++) {
                this.frames[i].generation = 0;
            }
        }

        this.frames[fromSlot].wave.index = wave.index;
        this.frames[fromSlot].wave.confirmed = wave.isConfirmed;
        this.frames[fromSlot].wave.count = wave.zigZagPointList.Total();
        this.frames[fromSlot].wave.startTime = first.barTime;
        this.frames[fromSlot].wave.startRate = first.rate;
        this.frames[fromSlot].wave.startIndex = first.elliotIndex;
        this.frames[fromSlot].start = fromStart;
        this.frames[fromSlot].textStart = fromTextStart;
        this.frames[fromSlot].count = fromCount;
        this.frames[fromSlot].layout = fromLayout;
        this.frames[fromSlot].generation = this.generation;
    }

private:
    /** 波動の順番×4＋表示段で直前の描画と対応させる。 */
    ElliotLabelFrameState frames[];

    /** 最後に照合した波動の不一致区分。 */
    int lastMiss;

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
    static bool matchesWave(const ElliotLabelFrameState &fromFrame, Elliot &fromElliot,
            Wave *fromWave, ElliotWaveLabelTextCache *fromTexts) {
        if (fromWave == NULL || fromWave.index != fromFrame.wave.index
                || fromWave.isConfirmed != fromFrame.wave.confirmed
                || fromWave.zigZagPointList.Total() != fromFrame.wave.count || !sameMarket(fromElliot, fromWave)) {
            return false;
        }

        ZigZagPoint *first = fromWave.zigZagPointList.At(0);
        if (first == NULL || first.barTime != fromFrame.wave.startTime
                || first.rate != fromFrame.wave.startRate || first.elliotIndex != fromFrame.wave.startIndex) {
            return false;
        }

        bool upper = fromElliot.marketContext.timeFrame > Period();
        for (int i = 1; i < fromFrame.wave.count; i++) {
            ZigZagPoint *point = fromWave.zigZagPointList.At(i);
            if (!fromTexts.matchesPoint(fromFrame.textStart + i - 1, point, upper)) {
                return false;
            }
        }

        return true;
    }
};

/**
 * 時間足ごとにラベルの再利用・登録を管理する。照合失敗時だけ点の描画を開始する。
 */
class ElliotWaveFrameCapture {
public:
    /** 今回の配置と書式。 */
    ElliotWaveLabelLayout layout;

    /**
     * 対象の時間足の描画で使うキャッシュを参照する。
     */
    void begin(ElliotWaveLabelFrameCache *fromFrames, ElliotLabelPositionCache *fromPositions,
            DrawWaveObjectCache *fromObjects, ElliotWaveLabelTextCache *fromTexts) {
        this.frames = fromFrames;
        this.positions = fromPositions;
        this.objects = fromObjects;
        this.texts = fromTexts;
        this.retained = false;
        this.allReused = true;
    }

    /**
     * 同じ波動を再利用する。新規描画の場合は要求と文字列の開始位置を保存する。
     */
    bool reuseOrStart(Elliot &fromElliot, const int fromIndex, const int fromLane) {
        this.slot = fromIndex * elliotWaveLaneCount + fromLane;
        bool reused = this.frames.reuse(this.slot, this.layout, fromElliot, this.objects, this.texts);
        DrawSyncTiming::recordWaveReuse(this.frames.missReason());
        if (reused) {
            if (!this.retained) {
                this.positions.retainFrame(fromElliot.marketContext.timeFrame);
                this.retained = true;
            }

            return true;
        }

        this.allReused = false;
        this.positions.beginFrame();
        this.start = this.objects.requestCount();
        this.textStart = this.texts.position();

        return false;
    }

    /**
     * 座標変換に成功し、全点の表示または除外が確定した波動だけを登録する。
     */
    void remember(Elliot &fromElliot, const bool fromComplete, const int fromLastIndex) {
        if (!fromComplete || this.texts.position() - this.textStart != fromLastIndex
                || this.positions.hasConversionFailure()) {
            return;
        }

        this.frames.remember(this.slot, this.layout, fromElliot, this.start,
            this.textStart, this.objects.requestCount() - this.start);
    }

    /**
     * 時間足ごとの再利用率を記録する。
     */
    void finish() {
        DrawSyncTiming::recordFrame(this.allReused);
    }

private:
    /** 波動ごとの照合条件。 */
    ElliotWaveLabelFrameCache *frames;

    /** ラベル位置。 */
    ElliotLabelPositionCache *positions;

    /** 描画要求。 */
    DrawWaveObjectCache *objects;

    /** ラベル本文。 */
    ElliotWaveLabelTextCache *texts;

    /** 今回の波動の登録先。 */
    int slot;

    /** 描画要求の先頭。 */
    int start;

    /** 本文の先頭。 */
    int textStart;

    /** この時間足の位置を保持済みか。 */
    bool retained;

    /** 全波動を再利用できたか。 */
    bool allReused;
};

#endif // MSTNG_DRAW_ELLIOT_WAVE_LABEL_FRAME_CACHE_MQH
