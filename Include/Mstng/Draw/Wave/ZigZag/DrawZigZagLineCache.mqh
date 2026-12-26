//+------------------------------------------------------------------+
//|                                          DrawZigZagLineCache.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DRAW_ZIGZAG_LINE_CACHE_MQH
#define MSTNG_DRAW_ZIGZAG_LINE_CACHE_MQH

#include <Mstng\Common\DrawSyncTiming.mqh>
#include <Mstng\Common\DrawWorkload.mqh>
#include <Mstng\Constant\Constant.mqh>
#include <Mstng\Draw\Cache\DrawLayerOrder.mqh>
#include <Mstng\Draw\Cache\DrawObjectCheckSchedule.mqh>

/**
 * ZigZag線の要求値または反映済みの値を保持する。
 */
struct DrawZigZagLineValue {
    /** 共通接頭辞を含むオブジェクト名。 */
    string name;

    /** 始点時刻。 */
    datetime timeFrom;

    /** 始点価格。 */
    double priceFrom;

    /** 終点時刻。 */
    datetime timeTo;

    /** 終点価格。 */
    double priceTo;

    /** 線の色。 */
    color lineColor;

    /** 線幅。 */
    int width;

    /** 再利用できる要求の種類と時間足を含む名前の接頭辞。空なら再計算する。 */
    string sourcePrefix;

    /** 元の波動の位置。 */
    int waveIndex;

    /** 当足・主線・上位足それぞれの最新Waveを除く場合true。 */
    bool history;

    /** 波動内の線の位置。 */
    int lineIndex;

    /** 現在足の高値・安値へ位置合わせする前の始点時刻。 */
    datetime sourceTimeFrom;

    /** 現在足の高値・安値へ位置合わせする前の終点時刻。 */
    datetime sourceTimeTo;

    /** 全プロパティを反映済みの場合true。 */
    bool valid;
};

/**
 * ZigZag線の順序と反映値を保持し、変更されたプロパティだけを更新する。
 * 中間の連続削除では後続の順序を維持し、追加・並べ替え・消失時は変更位置以降を作り直す。
 */
class DrawZigZagLineCache {
public:
    /**
     * 未描画状態で初期化する。
     */
    DrawZigZagLineCache() {
        this.requestedCount = 0;
        this.initialized = false;
        this.requestFailed = false;
    }

    /**
     * 一時描画の一括削除とは分離した所有接頭辞を返す。
     */
    static string getPrefix() {
        return Constant::PREFIX_FIXED + "ZigZagLine-";
    }

    /**
     * 要求配列の領域を保持し、今回の登録件数だけを初期化する。
     */
    void begin() {
        this.previousCount = this.requestedCount;
        this.requestedCount = 0;
        this.requestFailed = false;
        if (!this.initialized) {
            this.requestFailed = ObjectsDeleteAll(0, getPrefix(), 0, -1) < 0;
            this.initialized = !this.requestFailed;
        }
    }

    /**
     * 同じ描画位置の元の線と一致すれば名前と変換後の両端をそのまま登録する。
     * 反映失敗の再試行とオブジェクトの消失確認は引き続きapplyで行う。
     */
    bool reuse(const string fromPrefix, const int fromWaveIndex, const int fromLineIndex,
            const datetime fromTime, const double fromPrice, const datetime fromEndTime,
            const double fromEndPrice, const color fromColor, const int fromWidth) {
        int index = this.requestedCount;
        if (index >= this.previousCount || fromPrefix == "" || this.requested[index].sourcePrefix != fromPrefix
                || this.requested[index].waveIndex != fromWaveIndex || this.requested[index].lineIndex != fromLineIndex
                || this.requested[index].sourceTimeFrom != fromTime || this.requested[index].priceFrom != fromPrice
                || this.requested[index].sourceTimeTo != fromEndTime || this.requested[index].priceTo != fromEndPrice
                || this.requested[index].lineColor != fromColor || this.requested[index].width != fromWidth) {
            return false;
        }

        this.requestedCount++;

        return true;
    }

    /**
     * 描画順に線の要求値を登録する。解析オブジェクトへの参照は保持しない。
     */
    void add(const string fromName, const datetime fromTime, const double fromPrice,
            const datetime fromEndTime, const double fromEndPrice, const color fromColor, const int fromWidth,
            const string fromPrefix = "", const int fromWaveIndex = 0, const int fromLineIndex = 0,
            const datetime fromSourceTime = 0, const datetime fromSourceEndTime = 0) {
        int count = this.requestedCount;
        if (count >= ArraySize(this.requested) && ArrayResize(this.requested, count + 128) != count + 128) {
            this.requestFailed = true;
            return;
        }

        this.requested[count].name = getPrefix() + fromName;
        this.requested[count].timeFrom = fromTime;
        this.requested[count].priceFrom = fromPrice;
        this.requested[count].timeTo = fromEndTime;
        this.requested[count].priceTo = fromEndPrice;
        this.requested[count].lineColor = fromColor;
        this.requested[count].width = fromWidth;
        this.requested[count].sourcePrefix = fromPrefix;
        this.requested[count].waveIndex = fromWaveIndex;
        this.requested[count].history = fromWaveIndex > 0;
        this.requested[count].lineIndex = fromLineIndex;
        this.requested[count].sourceTimeFrom = fromSourceTime;
        this.requested[count].sourceTimeTo = fromSourceEndTime;
        this.requested[count].valid = true;
        this.requestedCount++;
    }

    /**
     * 構成が同じ先頭の線と、中間削除後も順序を保てる後続の線を再利用する。
     * 反映失敗時は未反映状態を保持し、次回の描画で復旧する。
     */
    bool apply(const bool fromDeferCheck = false) {
        if (this.requestFailed) {
            this.checks.invalidateQuiet();

            return false;
        }

        int oldCount = ArraySize(this.applied);
        int count = this.requestedCount;

        int retainedCount = 0;
        while (retainedCount < oldCount && retainedCount < count) {
            if (!this.applied[retainedCount].valid
                    || this.applied[retainedCount].name != this.requested[retainedCount].name) {
                break;
            }

            retainedCount++;
        }

        if (oldCount != count || retainedCount != count) {
            this.checks.invalidateQuiet();
        }

        // 途中の連続した線だけが減った場合は、後続の主波・上位足の線も差分更新する。
        int removed = oldCount - count;
        if (removed > 0 && retainedCount > 0 && retainedCount < count
                && this.matchesSuffix(retainedCount, count, removed)) {
            if (!this.deleteRange(retainedCount, retainedCount + removed)
                    || !ArrayRemove(this.applied, retainedCount, removed)) {
                return false;
            }

            oldCount = count;
            retainedCount = count;
        }

        // 定期照合だけを待機時に回す。構成変更と設定失敗の復旧は保留しない。
        if (!fromDeferCheck) {
            retainedCount = this.checks.audit(this.applied, retainedCount);
        }

        if (retainedCount < oldCount && !this.deleteRange(retainedCount, oldCount)) {
            return false;
        }

        if (oldCount != count && ArrayResize(this.applied, count) != count) {
            return false;
        }

        bool succeeded = true;
        for (int i = 0; i < retainedCount; i++) {
            if (this.sameLine(this.applied[i], this.requested[i])) {
                continue;
            }

            if (!this.update(this.applied[i], this.requested[i])) {
                this.applied[i].valid = false;
                succeeded = false;
                continue;
            }

            this.applied[i] = this.requested[i];
        }

        for (int i = retainedCount; i < count; i++) {
            this.applied[i] = this.requested[i];
            if (!this.create(this.requested[i])) {
                this.applied[i].valid = false;
                succeeded = false;
                continue;
            }

            // 初回や末尾追加と、既存の描画範囲を作り直した本数を分ける。
            DrawWorkload::recordCheck(zigZagCreates);
            if (i < oldCount) {
                DrawWorkload::recordCheck(zigZagRebuilds);
            }
        }

        if (!succeeded) {
            this.checks.invalidateQuiet();
        }

        return succeeded;
    }

    /**
     * 待機時に保留分を照合し、消失した線があれば全体の再描画を要求する。
     */
    bool needsRepair() {
        return this.checks.needsRepair(this.applied);
    }

    /**
     * 所有する線と値キャッシュを解放する。
     */
    void clear() {
        if (this.initialized) {
            ObjectsDeleteAll(0, getPrefix(), 0, -1);
        }

        ArrayFree(this.applied);
        ArrayFree(this.requested);
        this.requestedCount = 0;
        this.initialized = false;
        this.checks.reset();
    }

private:
    /** 初回の残存描画整理が完了した場合true。 */
    bool initialized;

    /** 描画間で引き継ぐ消失確認の予定と再開位置。 */
    DrawObjectCheckSchedule checks;

    /** 今回の描画順と要求値。 */
    DrawZigZagLineValue requested[];

    /** 前回の要求が存在し、今回の入力と比較できる件数。 */
    int previousCount;

    /** 今回登録された線の件数。未使用の配列末尾は参照しない。 */
    int requestedCount;

    /** 前回の描画順と反映済み値。 */
    DrawZigZagLineValue applied[];

    /** 今回の要求配列の準備に失敗した場合true。 */
    bool requestFailed;

    /**
     * 中間の削除候補を除いた後続の線がすべて有効で、名前と描画順が要求に一致する場合true。
     */
    bool matchesSuffix(const int fromStart, const int fromCount, const int fromRemoved) {
        for (int i = fromStart; i < fromCount; i++) {
            int previous = i + fromRemoved;
            if (!this.applied[previous].valid || this.applied[previous].name != this.requested[i].name) {
                return false;
            }
        }

        return true;
    }

    /**
     * 終端を含まない範囲を後ろから削除し、途中で削除や配列更新に失敗しても削除済みの線を再利用しない。
     */
    bool deleteRange(const int fromStart, const int fromEnd) {
        for (int i = fromEnd - 1; i >= fromStart; i--) {
            if (DrawSyncTiming::command(ObjectDelete(0, this.applied[i].name))) {
                DrawWorkload::recordCheck(zigZagDeletes);
            } else if (DrawSyncTiming::findObject(0, this.applied[i].name) >= 0) {
                return false;
            }

            this.applied[i].valid = false;
        }

        return true;
    }

    /**
     * 名前と順序を確認済みの線で、端点・色・幅がすべて同じか判定する。
     */
    bool sameLine(const DrawZigZagLineValue &fromPrevious, const DrawZigZagLineValue &fromNext) {
        return fromPrevious.timeFrom == fromNext.timeFrom && fromPrevious.priceFrom == fromNext.priceFrom
            && fromPrevious.timeTo == fromNext.timeTo && fromPrevious.priceTo == fromNext.priceTo
            && fromPrevious.lineColor == fromNext.lineColor && fromPrevious.width == fromNext.width;
    }

    /**
     * 既存と同じ背景・延長設定の線を作成する。
     */
    bool create(const DrawZigZagLineValue &fromLine) {
        DrawLayerOrder::invalidate(frontZigZag);
        if (!DrawSyncTiming::command(ObjectCreate(0, fromLine.name, OBJ_TREND, 0,
                fromLine.timeFrom, fromLine.priceFrom, fromLine.timeTo, fromLine.priceTo))) {
            return false;
        }

        return DrawSyncTiming::command(ObjectSetInteger(0, fromLine.name, OBJPROP_COLOR, fromLine.lineColor))
            && DrawSyncTiming::command(ObjectSetInteger(0, fromLine.name, OBJPROP_STYLE, STYLE_SOLID))
            && DrawSyncTiming::command(ObjectSetInteger(0, fromLine.name, OBJPROP_WIDTH, fromLine.width))
            && DrawSyncTiming::command(ObjectSetInteger(0, fromLine.name, OBJPROP_BACK, true))
            && DrawSyncTiming::command(ObjectSetInteger(0, fromLine.name, OBJPROP_RAY_RIGHT, false));
    }

    /**
     * 座標・色・幅に変更があったプロパティだけ反映する。
     */
    bool update(const DrawZigZagLineValue &fromPrevious, const DrawZigZagLineValue &fromNext) {
        if ((fromPrevious.timeFrom != fromNext.timeFrom || fromPrevious.priceFrom != fromNext.priceFrom)
                && !DrawSyncTiming::command(ObjectMove(0, fromNext.name, 0, fromNext.timeFrom, fromNext.priceFrom))) {
            return false;
        }

        if ((fromPrevious.timeTo != fromNext.timeTo || fromPrevious.priceTo != fromNext.priceTo)
                && !DrawSyncTiming::command(ObjectMove(0, fromNext.name, 1, fromNext.timeTo, fromNext.priceTo))) {
            return false;
        }

        if (fromPrevious.lineColor != fromNext.lineColor
                && !DrawSyncTiming::command(ObjectSetInteger(0, fromNext.name, OBJPROP_COLOR, fromNext.lineColor))) {
            return false;
        }

        if (fromPrevious.width != fromNext.width
                && !DrawSyncTiming::command(ObjectSetInteger(0, fromNext.name, OBJPROP_WIDTH, fromNext.width))) {
            return false;
        }

        return true;
    }
};

#endif // MSTNG_DRAW_ZIGZAG_LINE_CACHE_MQH
