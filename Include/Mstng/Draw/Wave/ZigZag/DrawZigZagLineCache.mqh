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

    /** 要求元の線を識別する、種類・時間足・波動位置を含む名前。 */
    string sourceName;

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

    /** 削除通知を照合して消失を確認した場合のみ、同名の1件を再作成する。 */
    bool missing;
};

/**
 * ZigZag線を描画順の固定名で保持し、変更されたプロパティだけを更新する。
 * 構成変更では末尾の本数差だけ作成・削除し、通知で判明した消失は該当する線だけを復旧する。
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
     * 描画順の固定名で線の要求値を登録する。解析オブジェクトへの参照は保持しない。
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

        this.requested[count].name = getPrefix() + "Slot-" + IntegerToString(count);
        this.requested[count].sourceName = fromName;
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
        this.requested[count].missing = false;
        this.requestedCount++;
    }

    /**
     * 有効な先頭の固定名を再利用し、構成変更を座標・色・幅と末尾の本数差へ反映する。
     * 購読できない場合の消失・反映失敗時は後続も作り直す。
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

            if (this.applied[retainedCount].sourceName != this.requested[retainedCount].sourceName
                    || this.applied[retainedCount].history != this.requested[retainedCount].history) {
                this.checks.invalidateQuiet();
            }

            // 同じ固定名が最新波を担当する場合、過去波として定期確認を省略しない。
            this.applied[retainedCount].history = this.requested[retainedCount].history;
            retainedCount++;
        }

        if (oldCount != count || retainedCount != count) {
            this.checks.invalidateQuiet();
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
            if (this.applied[i].missing) {
                this.applied[i] = this.requested[i];
                if (this.create(this.requested[i])) {
                    DrawWorkload::recordCheck(zigZagCreates);
                    DrawWorkload::recordCheck(waveEventRestored);
                } else {
                    this.applied[i].valid = false;
                    succeeded = false;
                    DrawWorkload::recordCheck(waveEventRestoreFailed);
                }

                continue;
            }

            if (this.sameLine(this.applied[i], this.requested[i])) {
                // 表示が同じでも波動の割当や位置合わせ前の時刻が変われば再利用用の情報を更新する。
                if (!this.sameSource(this.applied[i], this.requested[i])) {
                    this.applied[i] = this.requested[i];
                }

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
    void clear(const bool fromRebuild = false) {
        // 即時再描画では次のbeginでの二重削除を避け、失敗時だけやり直す。
        bool deleted = false;
        if (this.initialized) {
            deleted = ObjectsDeleteAll(0, getPrefix(), 0, -1) >= 0;
        }

        ArrayFree(this.applied);
        ArrayFree(this.requested);
        this.requestedCount = 0;
        this.initialized = fromRebuild && deleted;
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
     * 描画属性が一致した線について、再利用する元の波動と区間が同じか判定する。
     */
    bool sameSource(const DrawZigZagLineValue &fromPrevious, const DrawZigZagLineValue &fromNext) {
        return fromPrevious.waveIndex == fromNext.waveIndex && fromPrevious.lineIndex == fromNext.lineIndex
            && fromPrevious.sourceTimeFrom == fromNext.sourceTimeFrom && fromPrevious.sourceTimeTo == fromNext.sourceTimeTo
            && fromPrevious.sourcePrefix == fromNext.sourcePrefix && fromPrevious.sourceName == fromNext.sourceName;
    }

    /**
     * 既存と同じ背景・延長設定の線を作成する。
     */
    bool create(const DrawZigZagLineValue &fromLine) {
        // 背景への配置に成功すれば、前面パネルを作り直す必要はない。
        if (!DrawSyncTiming::command(ObjectCreate(0, fromLine.name, OBJ_TREND, 0,
                fromLine.timeFrom, fromLine.priceFrom, fromLine.timeTo, fromLine.priceTo))) {
            return false;
        }

        if (!DrawSyncTiming::command(ObjectSetInteger(0, fromLine.name, OBJPROP_BACK, true))) {
            DrawLayerOrder::invalidate(frontZigZag);

            return false;
        }

        return DrawSyncTiming::command(ObjectSetInteger(0, fromLine.name, OBJPROP_COLOR, fromLine.lineColor))
            && DrawSyncTiming::command(ObjectSetInteger(0, fromLine.name, OBJPROP_STYLE, STYLE_SOLID))
            && DrawSyncTiming::command(ObjectSetInteger(0, fromLine.name, OBJPROP_WIDTH, fromLine.width))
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
