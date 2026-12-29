//+------------------------------------------------------------------+
//|                                      ElliotWaveLabelViewport.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DRAW_ELLIOT_WAVE_LABEL_VIEWPORT_MQH
#define MSTNG_DRAW_ELLIOT_WAVE_LABEL_VIEWPORT_MQH

#include <Mstng\Common\DrawWorkload.mqh>
#include <Mstng\Draw\Cache\DrawChartTextBounds.mqh>
#include <Mstng\Draw\Wave\DrawWaveObjectCache.mqh>
#include <Mstng\Draw\Wave\Label\ElliotWaveLabelBuilder.mqh>
#include <Mstng\Draw\Wave\WaveDrawTiming.mqh>

/**
 * 波動ラベルの基準点。左画面外の上限を実測座標と区別する。
 */
struct ElliotWaveLabelAnchor {
    /** 基準点のX座標、または左側で再利用を判定する上限。 */
    int pointX;

    /** 基準点の座標変換に成功した場合だけtrue。 */
    bool positioned;
};

/**
 * 左画面外で実測した時刻とX座標を一組で保持する。
 */
struct ElliotWaveLeftBound {
    /** 実測した波動点の時刻。 */
    datetime time;

    /** 当該時刻のX座標。 */
    int positionX;

    /**
     * 判定に使用する時刻と座標を同時に更新する。
     */
    void set(const datetime fromTime, const int fromX) {
        this.time = fromTime;
        this.positionX = fromX;
    }

    /**
     * 実測点より古いラベルの判定に使用可能かを返す。
     */
    bool covers(const datetime fromTime) const {
        return fromTime > 0 && fromTime <= this.time;
    }
};

/**
 * 1回の描画で実測した画面外の波動点を、同じチャートの全時間足で共有する。
 * 時刻順にX座標が増えることだけを利用し、休場や欠測をまたぐ時間差から距離を推定しない。
 */
class ElliotWaveLabelViewport {
public:
    /**
     * スクロール・拡大縮小前の座標を次の描画に持ち越さない。
     */
    void reset() {
        this.nearBound.set(0, 0);
        this.middleBound.set(0, 0);
        this.farBound.set(0, 0);
        this.rightTime = 0;
    }

    /**
     * 右画面外と確定できる場合だけfalseを返す。変換失敗時は従来の配置処理に任せる。
     * 左端の上限を使った場合は、文字を再利用できないときだけ後段で正確な座標を求める。
     */
    bool locate(const datetime fromTime, const double fromPrice, const int fromReservedRightWidth,
            const bool fromUseViewport, DrawChartTextContext &fromContext, ElliotWaveLabelAnchor &fromAnchor) {
        fromAnchor.pointX = 0;
        fromAnchor.positioned = false;
        if (fromUseViewport) {
            if (this.isOutsideRight(fromTime)) {
                DrawWorkload::recordWaveTimeSkip();
                return false;
            }

            fromAnchor.pointX = this.getLeftLimitX(fromTime);
        }

        int pointY = 0;
        fromAnchor.positioned = fromAnchor.pointX == 0
            && fromContext.loadPoint(fromTime, fromPrice, fromAnchor.pointX, pointY);
        bool outside = fromReservedRightWidth > 0 && fromAnchor.positioned
            && fromContext.loadChartWidth() && fromAnchor.pointX >= fromContext.chartWidth;
        if (fromUseViewport && outside) {
            this.rememberRight(fromTime);
        } else if (fromUseViewport && fromAnchor.positioned && fromAnchor.pointX < 0) {
            // 左端に一部見える場合も、より古いラベルの幅判定に実測したXの上限を使う。
            this.rememberLeft(fromTime, fromAnchor.pointX);
        }

        return !outside;
    }

    /**
     * 左端の外に文字全体が隠れる場合だけ、後続の縦位置計算と時刻調整を省略する。
     * 同じ文字の登録を優先し、再利用できないときだけ実測する。
     */
    bool skipHiddenLeft(const datetime fromTime, const double fromPrice, ElliotWaveLabelAnchor &fromAnchor,
            DrawWaveObjectCache *fromCache, const string fromName, const ElliotWaveLabel &fromLabel,
            const string fromFont, const int fromSize, DrawChartTextContext &fromContext, WaveDrawTiming *fromTiming) {
        if (fromAnchor.pointX >= 0 || fromCache == NULL) {
            return false;
        }

        bool hidden = fromCache.reuseLeftText(fromName, fromFont, fromLabel.fontColor, fromSize,
            fromLabel.text, fromTime, fromLabel.tooltip, fromAnchor.pointX);
        if (!hidden) {
            hidden = this.isHiddenLeft(fromTime, fromAnchor, fromLabel.text, fromFont, fromSize, fromContext);
            WaveDrawTiming::markLabel(fromTiming, waveLabelMeasure);
        }

        if (!hidden && !fromAnchor.positioned) {
            // 直近の左端では長い文字がはみ出す場合、実座標で古い点の限界も求める。
            int pointY = 0;
            fromAnchor.positioned = fromContext.loadPoint(fromTime, fromPrice, fromAnchor.pointX, pointY);
            hidden = fromAnchor.positioned && this.isHiddenLeft(fromTime, fromAnchor,
                fromLabel.text, fromFont, fromSize, fromContext);
            WaveDrawTiming::markLabel(fromTiming, waveLabelPoint);
        }

        if (!hidden) {
            return false;
        }

        if (fromAnchor.positioned) {
            this.rememberLeft(fromTime, fromAnchor.pointX);
        } else {
            DrawWorkload::recordWaveTimeSkip();
        }

        WaveDrawTiming::markLabel(fromTiming, waveLabelRegister);

        return true;
    }

    /**
     * 以前の文字を再利用できない場合も、中央揃えの文字全体が左端に届かないか実測する。
     * 位置の上限は同じ描画中の実測点からのみ使用し、端に触れる場合は通常配置に戻す。
     */
    bool isHiddenLeft(const datetime fromTime, const ElliotWaveLabelAnchor &fromAnchor,
            const string fromText, const string fromFont, const int fromSize, DrawChartTextContext &fromContext) const {
        if (fromAnchor.pointX >= 0 || fromText == ""
                || (!fromAnchor.positioned && this.getLeftLimitX(fromTime) != fromAnchor.pointX)) {
            return false;
        }

        uint textWidth = 0;
        uint textHeight = 0;
        if (!fromContext.prepareFont(fromFont, fromSize)
                || !TextGetSize(fromText, textWidth, textHeight) || textWidth == 0) {
            return false;
        }

        // DrawChartTextBoundsの中央アンカーと同じ丸めと余白を使う。
        int rightWidth = ((int)textWidth + 1) / 2 + 2;

        return fromAnchor.pointX < -rightWidth;
    }

    /**
     * 親情報を追加できるのは、画面内に実測した副次波の基準点だけ。
     */
    bool canShowParent(const bool fromEnabled, const string fromSubLabel,
            const ElliotWaveLabelAnchor &fromAnchor, DrawChartTextContext &fromContext) const {
        return fromEnabled && StringLen(fromSubLabel) > 0 && fromAnchor.positioned
            && fromAnchor.pointX >= 0 && fromContext.loadChartWidth() && fromAnchor.pointX < fromContext.chartWidth;
    }

    /**
     * 右画面外と確認した最も早い時刻を記録する。
     */
    void rememberRight(const datetime fromTime) {
        if (fromTime > 0 && (this.rightTime == 0 || fromTime < this.rightTime)) {
            this.rightTime = fromTime;
        }
    }

    /**
     * 右画面外の基準点と同時刻以降なら文字列生成も省略できる。
     */
    bool isOutsideRight(const datetime fromTime) const {
        return this.rightTime > 0 && fromTime >= this.rightTime;
    }

    /**
     * 左側で文字全体が隠れた実測点のうち、最も新しい時刻を保持する。
     */
    void rememberLeft(const datetime fromTime, const int fromX) {
        if (fromTime <= 0 || fromX >= 0) {
            return;
        }

        // 画面端に近い点で上書きされても、より古い長いラベルの判定に使える実測点を残す。
        if (fromTime > this.nearBound.time) {
            if (this.nearBound.time > this.farBound.time) {
                this.middleBound = this.nearBound;
            }

            this.nearBound.set(fromTime, fromX);
        } else if (fromTime > this.farBound.time && fromTime < this.nearBound.time) {
            this.middleBound.set(fromTime, fromX);
        } else if (fromTime < this.farBound.time && this.farBound.time < this.nearBound.time) {
            this.middleBound = this.farBound;
        }

        if (fromX < this.farBound.positionX) {
            this.farBound.set(fromTime, fromX);
        }
    }

    /**
     * 実測点以前のX座標の上限を返す。0なら個別の座標変換が必要。
     * 上限は文字幅の照合専用とし、描画位置には使用しない。
     */
    int getLeftLimitX(const datetime fromTime) const {
        if (this.farBound.covers(fromTime)) {
            return this.farBound.positionX;
        }

        if (this.middleBound.covers(fromTime)) {
            return this.middleBound.positionX;
        }

        if (this.nearBound.covers(fromTime)) {
            return this.nearBound.positionX;
        }

        return 0;
    }

private:
    /** 画面端に最も近い実測点。 */
    ElliotWaveLeftBound nearBound;

    /** 左端と最遠点の間の実測点。 */
    ElliotWaveLeftBound middleBound;

    /** 最も左にある実測点。 */
    ElliotWaveLeftBound farBound;

    /** 右画面外の実測時刻。 */
    datetime rightTime;
};

#endif
