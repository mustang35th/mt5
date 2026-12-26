//+------------------------------------------------------------------+
//|                                          MarkerPositionCache.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DRAW_MARKER_POSITION_CACHE_MQH
#define MSTNG_DRAW_MARKER_POSITION_CACHE_MQH

#include <Mstng\Draw\Observation\MarkerProjection.mqh>
#include <Mstng\Draw\Observation\MarkerScrollCache.mqh>
#include <Mstng\Draw\Observation\MarkerScrollVerifier.mqh>
#include <Mstng\Draw\Observation\MarkerViewKeyCache.mqh>

/**
 * 価格履歴と観測記録から決める座標の再利用候補。表示条件の照合は別途行う。
 */
enum ENUM_MARKER_POSITION_MODE {
    markerPositionRebuild,
    markerPositionDirect,
    markerPositionOverlap,
    markerPositionAdvanced,
    markerPositionRefreshed,
    markerPositionAlignedRefresh
};

/**
 * 同じ価格系列・表示条件で描画する保存マーカーの座標を観測添字ごとに保持する。
 * 観測の差し替えと未確定足の安値更新は各点の参照時に判定する。
 */
class MarkerPositionCache {
public:
    /**
     * キャッシュを解放し、次の準備まで直接変換に戻す。
     */
    void clear() {
        this.direct = false;
        this.refreshed = false;
        this.view.invalidateView();
        this.viewKey = "";
        this.pendingLabelKey = "";
        this.pendingMarkerKey = "";
        this.scroll.clear();
        ArrayFree(this.points);
    }

    /**
     * 同じ系列・表示条件なら追加した領域だけ初期化し、既存点は取得時に時刻と安値を照合する。
     * 表示条件の取得や領域の確保に失敗しても、呼出元は通常の変換を続けられる。
     */
    void prepare(const long fromChartId, const int fromWidth, const int fromHeight,
            const int fromCount, const bool fromSeriesReused) {
        this.pendingMarkerKey = "";
        string key = this.view.getViewKey(fromChartId, fromWidth, fromHeight);
        // 波動ラベルの取得失敗中は点を読み書きせず、同じ系列の直前1回分だけ照合用に残す。
        if (key == "" && this.viewKey != "" && fromSeriesReused && fromCount == ArraySize(this.points)) {
            this.pendingLabelKey = this.viewKey;
            this.viewKey = "";

            return;
        }

        if (this.pendingLabelKey != "") {
            if (key == this.pendingLabelKey && fromSeriesReused && fromCount == ArraySize(this.points)) {
                this.viewKey = key;
                DrawWorkload::recordCheck(viewLabelResumed);
            }

            this.pendingLabelKey = "";
        }

        this.preparePoints(key, fromCount, fromSeriesReused);
    }

    /**
     * 観測添字が同じなら座標配列を維持する。表示条件が不明な間は復元候補を更新しない。
     * @param fromFirst 復元時に照合する先頭の観測添字。
     * @param fromMiddle 復元時に照合する中央の観測添字。
     * @param fromLast 復元時に照合する末尾の観測添字。
     * @param fromKeepPending 直前に検証した配置を再照合する場合だけ復元候補を引き継ぐ。
     */
    void prepareMarkers(const long fromChartId, const int fromWidth, const int fromHeight,
            const int fromCount, const ENUM_MARKER_POSITION_MODE fromMode,
            const int fromFirst = -1, const int fromMiddle = -1, const int fromLast = -1,
            const bool fromKeepPending = false) {
        this.pendingLabelKey = "";
        string oldKey = this.viewKey;
        string key = this.view.getViewKey(fromChartId, fromWidth, fromHeight);

        this.refreshed = fromMode == markerPositionRefreshed || fromMode == markerPositionAlignedRefresh;
        bool sameRecords = fromMode == markerPositionDirect && fromCount == ArraySize(this.points);
        if (key == "") {
            if (oldKey == "" && fromKeepPending) {
                oldKey = this.pendingMarkerKey;
            }

            // 表示条件が戻るまで通常の座標参照と保存を無効にする。
            if (sameRecords && oldKey != "" && fromCount >= 3) {
                this.pendingMarkerKey = oldKey;
                this.viewKey = "";
                this.direct = false;
            } else {
                this.clear();
            }
            this.lookupResult = markerMissView;

            return;
        }

        if (this.pendingMarkerKey != "") {
            bool resume = sameRecords && key == this.pendingMarkerKey
                && this.matchesUnshiftedPoints(fromChartId, fromFirst, fromMiddle, fromLast);
            this.pendingMarkerKey = "";
            if (resume) {
                // 安値が変わった点はgetMarkerで個別に再変換する。
                this.viewKey = key;
                this.direct = true;
                this.lookupResult = markerHitDirect;
                DrawWorkload::recordCheck(markerViewResumed);

                return;
            }
        }

        this.direct = (fromMode == markerPositionDirect || fromMode == markerPositionAlignedRefresh)
            && key == oldKey && ArraySize(this.points) == fromCount;
        if (this.direct) {
            this.prepareDirectMarkers(fromChartId, key, fromCount);

            return;
        }

        string shape = this.view.getShape();
        this.scroll.capture(this.points, fromMode != markerPositionRebuild && oldKey != "", shape);
        this.preparePoints(key, fromCount, false);
        this.scroll.validate(fromChartId, shape, this.viewKey != "",
            this.refreshed || this.viewKey != oldKey, fromMode == markerPositionAdvanced);
        this.lookupResult = markerHitOverlap;
        if (this.viewKey == "") {
            this.lookupResult = markerMissStorage;
        } else if (this.refreshed) {
            this.lookupResult = markerHitRefresh;
        } else if (fromMode == markerPositionAdvanced) {
            this.lookupResult = markerHitAdvance;
        } else if (this.viewKey != oldKey) {
            this.lookupResult = markerHitScroll;
        }
    }

    /**
     * 観測の添字が変わった場合も、足時刻と安値が一致する座標だけを今回の位置に引き継ぐ。
     */
    bool getMarker(const int fromIndex, const datetime fromTime, const double fromLow, int &fromX, int &fromY,
            MarkerPositionResult &fromResult) {
        fromResult = this.lookupResult;
        if (this.viewKey == "") {
            return false;
        }

        if (this.direct) {
            if (!this.get(fromIndex, fromTime, fromLow, fromX, fromY)) {
                if (this.getBarTime(fromIndex) == fromTime) {
                    fromResult = markerMissLow;
                } else if (this.lookupResult != markerMissVerify) {
                    fromResult = markerMissTime;
                }

                return false;
            }
        } else {
            if (!this.scroll.find(fromTime, fromLow, fromX, fromY, fromResult)) {
                return false;
            }

            this.store(fromIndex, fromTime, fromLow, fromX, fromY);
        }

        if (this.refreshed) {
            DrawWorkload::recordMarkerProjectionSkip();
        }

        return true;
    }

    /**
     * 待機中も上下限を再読込し、回復・表示変更・API失敗は即時描画へ戻す。
     */
    bool stillInvalid(const int fromWidth, const int fromHeight, const string fromKey) {
        return fromKey != "" && this.view.getViewKey(0, fromWidth, fromHeight) == ""
            && this.invalidPriceRange() == fromKey;
    }

    /**
     * 直近の表示範囲取得で上下限が不正だった場合の条件を返す。
     */
    string invalidPriceRange() const { return this.view.getInvalidRangeKey(); }

    /**
     * 基準点の照合に使った表示条件を返す。取得失敗時は空文字列。
     */
    string getProjectionKey() const { return this.viewKey; }

    /**
     * 領域確保の失敗と画面情報の取得失敗を区別する。
     */
    bool missingMarkerView() { return this.lookupResult == markerMissView; }

    /**
     * 表示条件が不明な間、時刻を照合済みの復元候補と今回の安値を比較する。
     */
    bool matchesPendingLow(const int fromIndex, const double fromLow) {
        return this.pendingMarkerKey != "" && fromIndex >= 0 && fromIndex < ArraySize(this.points)
            && fromLow > 0.0 && this.points[fromIndex].low == fromLow;
    }

    /**
     * 分割している間に表示条件が変わった場合や、取得不能から復旧した場合は先頭から配置する。
     */
    bool matchesPartialView(const long fromChartId, const int fromWidth, const int fromHeight) {
        // 分割した直接変換は途中結果の検証を優先し、失敗前の座標へ戻さない。
        this.pendingMarkerKey = "";
        string current = this.view.getViewKey(fromChartId, fromWidth, fromHeight);

        return this.viewKey == current && (current != "" || this.missingMarkerView());
    }

    /**
     * 前回の描画以降、拡大率・価格軸・表示位置・画面サイズが同じか確認する。
     */
    bool matchesView(const long fromChartId, const int fromWidth, const int fromHeight) {
        return this.viewKey != "" && this.viewKey == this.view.getViewKey(fromChartId, fromWidth, fromHeight);
    }

    /**
     * 再取得前の配置を維持できるよう、先頭・中央・末尾の座標が移動していないことを確認する。
     */
    bool matchesUnshiftedPoints(const long fromChartId, const int fromFirst, const int fromMiddle, const int fromLast) {
        if (fromFirst < 0 || fromFirst >= fromMiddle || fromMiddle >= fromLast || fromLast >= ArraySize(this.points)) {
            return false;
        }

        MarkerProjection samples[3];
        samples[0] = this.points[fromFirst];
        samples[1] = this.points[fromMiddle];
        samples[2] = this.points[fromLast];
        if (samples[0].barTime <= 0 || samples[0].barTime >= samples[1].barTime || samples[1].barTime >= samples[2].barTime) {
            return false;
        }

        MarkerScrollVerifier verifier;

        return verifier.verify(fromChartId, samples, 3) && verifier.getShiftX() == 0;
    }

    /**
     * 直近の表示条件キーに含まれる先頭足番号を返す。無効時は-1。
     */
    long getFirstVisibleBar() const {
        if (this.viewKey == "") {
            return -1;
        }

        return this.view.firstBar();
    }

    /**
     * 今回の表示条件の照合に使用したメインチャートの価格範囲を返す。
     */
    bool getPriceRange(double &fromMinimum, double &fromMaximum) {
        if (this.viewKey == "") {
            return false;
        }

        fromMinimum = this.view.minimumPrice();
        fromMaximum = this.view.maximumPrice();

        return true;
    }

    /**
     * 観測添字の照合用に、復元候補を含む基準点の時刻を返す。未取得・無効化済みは0。
     */
    datetime getBarTime(const int fromIndex) const {
        if ((this.viewKey == "" && this.pendingMarkerKey == "") || fromIndex < 0 || fromIndex >= ArraySize(this.points)) {
            return 0;
        }

        return this.points[fromIndex].barTime;
    }

    /**
     * 同じ添字・時刻・安値の座標だけを返す。
     */
    bool get(const int fromIndex, const datetime fromTime, const double fromLow,
            int &fromX, int &fromY) {
        if (this.viewKey == "" || fromIndex < 0 || fromIndex >= ArraySize(this.points) || fromTime <= 0
                || this.points[fromIndex].barTime != fromTime || this.points[fromIndex].low != fromLow) {
            return false;
        }

        fromX = this.points[fromIndex].positionX;
        fromY = this.points[fromIndex].positionY;

        return true;
    }

    /**
     * 画面外も含め、成功した座標変換だけを保存する。
     */
    void store(const int fromIndex, const datetime fromTime, const double fromLow,
            const int fromX, const int fromY) {
        if (this.viewKey == "" || fromIndex < 0 || fromIndex >= ArraySize(this.points)) {
            return;
        }

        this.points[fromIndex].barTime = fromTime;
        this.points[fromIndex].low = fromLow;
        this.points[fromIndex].positionX = fromX;
        this.points[fromIndex].positionY = fromY;
    }

private:
    /** 表示条件が一時的に取得できなかった波動ラベルの直前のキー。保存マーカーでは使用しない。 */
    string pendingLabelKey;

    /** 表示条件の取得に失敗する直前の保存マーカーの復元候補キー。 */
    string pendingMarkerKey;

    /** 今回の座標照合経路。時刻・安値の不一致などは各点で上書きする。 */
    MarkerPositionResult lookupResult;

    /** 表示範囲の取得結果。 */
    MarkerViewKeyCache view;

    /** スクロールや定期再取得で使う前回座標と横移動の照合状態。 */
    MarkerScrollCache scroll;

    /** 前回の表示条件。 */
    string viewKey;

    /** 同じ観測添字の座標を退避せず照合する場合true。 */
    bool direct;

    /** 期限切れ後の再検証対象 */
    bool refreshed;

    /** 観測添字に対応する変換結果。 */
    MarkerProjection points[];

    /**
     * 添字が変わらない場合は退避配列を使わず、定期再取得の照合に失敗した場合だけ全点を無効にする。
     */
    void prepareDirectMarkers(const long fromChartId, const string fromKey, const int fromCount) {
        bool keep = !this.refreshed || this.scroll.align(fromChartId, this.points);
        this.preparePoints(fromKey, fromCount, keep);
        this.lookupResult = markerHitDirect;
        if (this.viewKey == "") {
            this.lookupResult = markerMissStorage;
        } else if (!keep) {
            this.lookupResult = markerMissVerify;
        } else if (this.refreshed) {
            this.lookupResult = markerHitRefresh;
        }

        if (this.direct && keep) {
            DrawWorkload::recordMarkerCopySkip();
        }
    }

    /**
     * 取得済みの表示条件で座標領域を準備する。
     */
    void preparePoints(const string fromKey, const int fromCount, const bool fromSeriesReused) {
        int previousSize = ArraySize(this.points);
        if (fromKey == "" || fromCount <= 0 || ArrayResize(this.points, fromCount) != fromCount) {
            this.clear();

            return;
        }

        int first = 0;
        if (fromSeriesReused && this.viewKey == fromKey) {
            first = previousSize;
        }

        for (int i = first; i < fromCount; i++) {
            this.points[i].barTime = 0;
        }

        this.viewKey = fromKey;
    }
};

#endif // MSTNG_DRAW_MARKER_POSITION_CACHE_MQH
