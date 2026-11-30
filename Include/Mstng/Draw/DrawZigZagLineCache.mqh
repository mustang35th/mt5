#ifndef MSTNG_DRAW_ZIGZAG_LINE_CACHE_MQH
#define MSTNG_DRAW_ZIGZAG_LINE_CACHE_MQH

#include <Mstng\Constant\Constant.mqh>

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

    /** 全プロパティを反映済みの場合true。 */
    bool valid;
};

/**
 * ZigZag線の順序と反映値を保持し、変更されたプロパティだけを更新する。
 * 線の追加・削除・消失時は、最初に構成が変わった位置以降を作り直して重なり順を守る。
 */
class DrawZigZagLineCache {
public:
    /**
     * 未描画状態で初期化する。
     */
    DrawZigZagLineCache() {
        this.initialized = false;
        this.requestFailed = false;
        this.lastVerifyTick = 0;
    }

    /**
     * 一時描画の一括削除とは分離した所有接頭辞を返す。
     */
    static string getPrefix() {
        return Constant::PREFIX_FIXED + "ZigZagLine-";
    }

    /**
     * 次回描画の要求を準備する。
     */
    void begin() {
        ArrayResize(this.requested, 0);
        this.requestFailed = false;
        if (!this.initialized) {
            this.requestFailed = ObjectsDeleteAll(0, getPrefix(), 0, -1) < 0;
            this.initialized = !this.requestFailed;
        }
    }

    /**
     * 描画順に線の要求値を登録する。解析オブジェクトへの参照は保持しない。
     */
    void add(const string fromName, const datetime fromTime, const double fromPrice,
            const datetime fromEndTime, const double fromEndPrice, const color fromColor, const int fromWidth) {
        int count = ArraySize(this.requested);
        if (ArrayResize(this.requested, count + 1, 128) != count + 1) {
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
        this.requested[count].valid = true;
    }

    /**
     * 構成が同じ先頭の線を再利用し、構成変更以降だけ描画順に再作成する。
     * 反映失敗時は未反映状態を保持し、次回の描画で復旧する。
     */
    bool apply() {
        if (this.requestFailed) {
            return false;
        }

        int oldCount = ArraySize(this.applied);
        int count = ArraySize(this.requested);
        ulong nowTick = GetTickCount64();
        bool verifyObjects = this.lastVerifyTick == 0 || nowTick < this.lastVerifyTick
            || nowTick - this.lastVerifyTick >= 60000;
        if (verifyObjects) {
            this.lastVerifyTick = nowTick;
        }

        int retainedCount = 0;
        while (retainedCount < oldCount && retainedCount < count) {
            if (!this.applied[retainedCount].valid
                    || this.applied[retainedCount].name != this.requested[retainedCount].name
                    || (verifyObjects && ObjectFind(0, this.applied[retainedCount].name) < 0)) {
                break;
            }

            retainedCount++;
        }

        for (int i = oldCount - 1; i >= retainedCount; i--) {
            if (!ObjectDelete(0, this.applied[i].name) && ObjectFind(0, this.applied[i].name) >= 0) {
                return false;
            }
        }

        if (ArrayResize(this.applied, count) != count) {
            return false;
        }

        bool succeeded = true;
        for (int i = 0; i < count; i++) {
            if (i >= retainedCount) {
                this.applied[i] = this.requested[i];
                this.applied[i].valid = false;
                if (!this.create(this.requested[i])) {
                    succeeded = false;
                    continue;
                }
            } else if (!this.update(this.applied[i], this.requested[i])) {
                this.applied[i].valid = false;
                succeeded = false;
                continue;
            }

            this.applied[i] = this.requested[i];
        }

        return succeeded;
    }

    /**
     * 所有する線と値キャッシュを解放する。
     */
    void clear() {
        if (this.initialized) {
            ObjectsDeleteAll(0, getPrefix(), 0, -1);
        }

        ArrayResize(this.applied, 0);
        ArrayResize(this.requested, 0);
        this.initialized = false;
        this.lastVerifyTick = 0;
    }

private:
    /** 初回の残存描画整理が完了した場合true。 */
    bool initialized;

    /** 利用者による線削除を検出する、60秒周期の最終照合時刻。 */
    ulong lastVerifyTick;

    /** 今回の描画順と要求値。 */
    DrawZigZagLineValue requested[];

    /** 前回の描画順と反映済み値。 */
    DrawZigZagLineValue applied[];

    /** 今回の要求配列の準備に失敗した場合true。 */
    bool requestFailed;

    /**
     * 既存と同じ背景・延長設定の線を作成する。
     */
    bool create(const DrawZigZagLineValue &fromLine) {
        if (!ObjectCreate(0, fromLine.name, OBJ_TREND, 0,
                fromLine.timeFrom, fromLine.priceFrom, fromLine.timeTo, fromLine.priceTo)) {
            return false;
        }

        return ObjectSetInteger(0, fromLine.name, OBJPROP_COLOR, fromLine.lineColor)
            && ObjectSetInteger(0, fromLine.name, OBJPROP_STYLE, STYLE_SOLID)
            && ObjectSetInteger(0, fromLine.name, OBJPROP_WIDTH, fromLine.width)
            && ObjectSetInteger(0, fromLine.name, OBJPROP_BACK, true)
            && ObjectSetInteger(0, fromLine.name, OBJPROP_RAY_RIGHT, false);
    }

    /**
     * 座標・色・幅に変更があったプロパティだけ反映する。
     */
    bool update(const DrawZigZagLineValue &fromPrevious, const DrawZigZagLineValue &fromNext) {
        if ((fromPrevious.timeFrom != fromNext.timeFrom || fromPrevious.priceFrom != fromNext.priceFrom)
                && !ObjectMove(0, fromNext.name, 0, fromNext.timeFrom, fromNext.priceFrom)) {
            return false;
        }

        if ((fromPrevious.timeTo != fromNext.timeTo || fromPrevious.priceTo != fromNext.priceTo)
                && !ObjectMove(0, fromNext.name, 1, fromNext.timeTo, fromNext.priceTo)) {
            return false;
        }

        if (fromPrevious.lineColor != fromNext.lineColor
                && !ObjectSetInteger(0, fromNext.name, OBJPROP_COLOR, fromNext.lineColor)) {
            return false;
        }

        if (fromPrevious.width != fromNext.width
                && !ObjectSetInteger(0, fromNext.name, OBJPROP_WIDTH, fromNext.width)) {
            return false;
        }

        return true;
    }
};

#endif // MSTNG_DRAW_ZIGZAG_LINE_CACHE_MQH
