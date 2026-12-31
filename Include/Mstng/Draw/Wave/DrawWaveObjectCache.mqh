//+------------------------------------------------------------------+
//|                                          DrawWaveObjectCache.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DRAW_WAVE_OBJECT_CACHE_MQH
#define MSTNG_DRAW_WAVE_OBJECT_CACHE_MQH

#include <Mstng\Common\DrawSyncTiming.mqh>
#include <Mstng\Common\DrawWorkload.mqh>
#include <Mstng\Constant\Constant.mqh>
#include <Mstng\Draw\Cache\DrawObjectCheckSchedule.mqh>
#include <Mstng\Draw\Wave\DrawWaveObjectWriter.mqh>

/**
 * 波動オブジェクトの消失確認を実施する条件。
 */
enum WaveObjectCheckMode {
    waveCheckNormal,
    waveCheckDeferred,
    waveCheckDone
};

/**
 * 波動の描画順を維持できる範囲と、中間削除の候補。
 */
struct DrawWaveObjectDiff {
    /** 削除後に照合する先頭要素数。 */
    int retainedCount;

    /** 中間削除の開始位置。 */
    int removeStart;

    /** 中間削除の件数。0の場合は末尾だけを処理する。 */
    int removeCount;

    /** 中間削除による圧縮前に、件数・名前・種類・有効性の差があった場合true。 */
    bool structureChanged;

    /** 固定名が同じでも、元の波動が入れ替わった場合true。 */
    bool sourceChanged;

    /** 履歴区分が変化した先頭位置。変化なしは-1。 */
    int firstHistoryChange;
};

/**
 * 文字・水平線・FEの登録順を管理し、波動番号に依存しない描画名を割り当てる。
 */
class DrawWaveObjectSlots {
public:
    /**
     * 一括削除と消失通知で共用する固定名の接頭辞を返す。
     */
    static string prefix() {
        return Constant::PREFIX_FIXED + "WaveObject-";
    }

    /**
     * 新しい描画要求の登録を開始する。
     */
    void reset() {
        this.textCount = 0;
        this.lineCount = 0;
        this.expansionCount = 0;
    }

    /**
     * 再利用する文字列の相対位置が今回の登録順と一致するか判定する。
     */
    bool matchesText(const int fromSlot, const int fromOffset) const {
        return fromSlot == this.textCount + fromOffset;
    }

    /**
     * 再利用が確定した文字数だけ次の登録位置を進める。
     */
    void reserveTexts(const int fromCount) {
        this.textCount += fromCount;
    }

    /**
     * 種類別の描画順を物理名にする。波動番号が変わっても同じ要素を差分更新する。
     */
    void assign(DrawWaveObjectValue &toRequested[], const DrawWaveObjectValue &fromApplied[], const int fromIndex) {
        int slot = 0;
        string kind = "";
        if (toRequested[fromIndex].type == OBJ_TEXT) {
            slot = this.textCount++;
            kind = "Text-";
        } else if (toRequested[fromIndex].type == OBJ_TREND) {
            slot = this.lineCount++;
            kind = "Line-";
        } else {
            slot = this.expansionCount++;
            kind = "FE-";
        }

        if (fromIndex < ArraySize(fromApplied) && fromApplied[fromIndex].type == toRequested[fromIndex].type
                && fromApplied[fromIndex].slot == slot) {
            toRequested[fromIndex].name = fromApplied[fromIndex].name;
        } else {
            toRequested[fromIndex].name = prefix() + kind + IntegerToString(slot);
        }

        toRequested[fromIndex].slot = slot;
    }

private:
    /** 今回のラベルの登録数。 */
    int textCount;

    /** 今回の水平線の登録数。 */
    int lineCount;

    /** 今回のFEの登録数。 */
    int expansionCount;
};

/**
 * 描画順を保ち、波動文字・水平線・FEの変化した設定だけを送信する。
 * 種類別の固定名を使い、種類や描画順が保てない場合のみ後続を作り直す。
 */
class DrawWaveObjectCache {
public:
    /**
     * 未描画の状態で初期化する。
     */
    DrawWaveObjectCache() {
        this.initialized = false;
        this.requestFailed = false;
        this.historyLabels = false;
    }

    /**
     * 一時描画の削除から独立した接頭辞を返す。
     */
    static string getPrefix() {
        return DrawWaveObjectSlots::prefix();
    }

    /**
     * 次回の描画要求を準備する。
     */
    void begin() {
        this.historyLabels = false;
        this.slots.reset();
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
     * 文字幅を計算した画面の解像度が変わっていない場合true。
     */
    bool matchesDpi() const {
        return this.currentDpi > 0 && this.currentDpi == (int)TerminalInfoInteger(TERMINAL_SCREEN_DPI);
    }

    /**
     * この後に登録または再利用する波動文字が過去Waveのものか設定する。
     */
    void setHistoryLabels(const bool fromHistory) {
        this.historyLabels = fromHistory;
    }

    /**
     * 照合済みの波動文字を一括登録する。先行波の表示数だけが変わった場合は物理名を割り当て直す。
     */
    bool reuseTexts(const int fromStart, const int fromCount, const bool fromAllowShift = false) {
        int offset = ArraySize(this.requested);
        bool shifted = fromStart != offset;
        if (this.requestFailed || (shifted && !fromAllowShift) || fromStart < 0 || fromCount <= 0
                || fromCount > ArraySize(this.applied) - fromStart || this.currentDpi <= 0) {
            return false;
        }

        int end = fromStart + fromCount;
        for (int i = fromStart; i < end; i++) {
            if (!this.applied[i].valid || this.applied[i].type != OBJ_TEXT
                    || (!shifted && !this.slots.matchesText(this.applied[i].slot, i - fromStart))
                    || this.applied[i].textDpi != this.currentDpi) {
                return false;
            }
        }

        int size = offset + fromCount;
        if (ArrayResize(this.requested, size, 128) != size) {
            return false;
        }

        for (int i = 0; i < fromCount; i++) {
            int index = offset + i;
            this.setRequest(index, this.applied[fromStart + i], !shifted);
            this.requested[index].history = this.historyLabels;
            if (shifted) {
                this.slots.assign(this.requested, this.applied, index);
            }
        }

        if (!shifted) {
            this.slots.reserveTexts(fromCount);
        }

        return true;
    }

    /**
     * ラベル再試行時に前回の波動文字より後ろの水平線・価格文字・FEを元の順序で追加する。
     * 途中まで登録しないように、全要素の有効性と必要な領域を先に確認する。
     */
    bool reuseLines(const int fromStart) {
        int end = ArraySize(this.applied);
        if (this.requestFailed || fromStart < 0 || fromStart > end) {
            return false;
        }

        for (int i = fromStart; i < end; i++) {
            if (!this.applied[i].valid) {
                return false;
            }
        }

        int offset = ArraySize(this.requested);
        int size = offset + end - fromStart;
        if (ArrayResize(this.requested, size, 128) != size) {
            return false;
        }

        for (int i = fromStart; i < end; i++) {
            // 途中の種類が変わっても固定名の重複を避ける。
            this.setRequest(offset, this.applied[i], false);
            this.slots.assign(this.requested, this.applied, offset);
            offset++;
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
        value.sourceName = fromName;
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
                || this.applied[index].sourceName != fromName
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
        value.sourceName = fromName;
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
        value.sourceName = fromName;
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
     * 同じ構成の先頭を再利用し、途中の削除だけなら後続の描画順も維持する。
     * 要求準備の失敗時は旧表示を維持し、送信失敗した要素は次回再作成する。
     * @param fromCheck 通常確認・遅延復帰による延期・照合済みのいずれか
     */
    bool apply(const WaveObjectCheckMode fromCheck = waveCheckNormal) {
        if (this.requestFailed) {
            this.checks.invalidateQuiet();

            return false;
        }

        int oldCount = ArraySize(this.applied);
        int count = ArraySize(this.requested);

        DrawWaveObjectDiff diff;
        this.planDiff(oldCount, count, diff);
        this.prepareAudit(diff);

        if (diff.removeCount > 0) {
            if (!this.deleteRange(diff.removeStart, diff.removeStart + diff.removeCount)
                    || !ArrayRemove(this.applied, diff.removeStart, diff.removeCount)) {
                return false;
            }

            oldCount -= diff.removeCount;
        }

        int retainedCount = diff.retainedCount;
        // 延期中でも構成が変われば確認する。描画前に照合した場合は再確認しない。
        bool checkObjects = fromCheck == waveCheckNormal
            || (fromCheck == waveCheckDeferred && diff.structureChanged);
        if (checkObjects) {
            retainedCount = this.checks.audit(this.applied, retainedCount);
            if (retainedCount < diff.retainedCount) {
                DrawWorkload::recordCheck(waveAuditRepair);
            }
        }

        if (!this.deleteRange(retainedCount, oldCount)) {
            return false;
        }

        if (oldCount != count && ArrayResize(this.applied, count) != count) {
            return false;
        }

        bool succeeded = this.writeObjects(count, retainedCount, !diff.structureChanged);
        if (!succeeded) {
            this.checks.invalidateQuiet();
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
                this.checks.invalidateQuiet();

                return;
            }
        }
    }

    /**
     * 所有する要素と要求値を終了・再初期化時に解放する。
     */
    void clear(const bool fromRebuild = false) {
        // 即時再描画では次のbeginでの二重削除を避け、失敗時だけやり直す。
        bool deleted = false;
        if (this.initialized) {
            deleted = ObjectsDeleteAll(0, getPrefix(), 0, -1) >= 0;
        }

        ArrayFree(this.applied);
        ArrayFree(this.requested);
        this.initialized = fromRebuild && deleted;
        this.checks.reset();
    }

private:
    /** 今回の描画で文字幅の照合に使う画面DPI。 */
    int currentDpi;

    /** 今回の描画順に対応する種類別の固定名。 */
    DrawWaveObjectSlots slots;

    /** 初回の残存要素の削除が完了した場合true。 */
    bool initialized;

    /** 要求配列の準備に失敗した場合true。 */
    bool requestFailed;

    /** 過去Waveの文字を登録している間だけtrue。 */
    bool historyLabels;

    /** 描画間で引き継ぐ消失確認の予定と再開位置。 */
    DrawObjectCheckSchedule checks;

    /** 今回の要求値。 */
    DrawWaveObjectValue requested[];

    /** 前回の反映値。 */
    DrawWaveObjectValue applied[];

    /**
     * 背面の水平線と前面の文字・FEの間でのみ、記録順を要求に合わせる。
     * 同じ層の順序を変える場合や無効な要素を含む場合は従来の再生成に戻す。
     */
    bool alignLayer(const int fromIndex, const int fromOldCount) {
        bool background = this.requested[fromIndex].type == OBJ_TREND;
        int limit = MathMin(fromOldCount, fromIndex + 9);
        for (int i = fromIndex; i < limit; i++) {
            if (!this.applied[i].valid) {
                return false;
            }

            if ((this.applied[i].type == OBJ_TREND) != background) {
                continue;
            }

            if (i == fromIndex || this.applied[i].type != this.requested[fromIndex].type
                    || this.applied[i].name != this.requested[fromIndex].name) {
                return false;
            }

            DrawWaveObjectValue matched = this.applied[i];
            for (int j = i; j > fromIndex; j--) {
                this.applied[j] = this.applied[j - 1];
            }

            this.applied[fromIndex] = matched;

            return true;
        }

        return false;
    }

    /**
     * チャートを操作せず、名前・種類・順序から再利用可能な範囲を求める。
     */
    void planDiff(const int fromOldCount, const int fromCount, DrawWaveObjectDiff &fromDiff) {
        fromDiff.sourceChanged = false;
        fromDiff.firstHistoryChange = -1;
        bool aligned = false;
        int retainedCount = 0;
        while (retainedCount < fromOldCount && retainedCount < fromCount) {
            if (!this.applied[retainedCount].valid) {
                break;
            }

            if (this.applied[retainedCount].name != this.requested[retainedCount].name
                    || this.applied[retainedCount].type != this.requested[retainedCount].type) {
                if (!this.alignLayer(retainedCount, fromOldCount)) {
                    break;
                }

                fromDiff.sourceChanged = true;
                aligned = true;
                DrawWorkload::recordCheck(waveSuffixReuse);
            }

            if (fromDiff.firstHistoryChange < 0
                    && this.applied[retainedCount].history != this.requested[retainedCount].history) {
                fromDiff.firstHistoryChange = retainedCount;
            }

            if (!fromDiff.sourceChanged
                    && this.applied[retainedCount].sourceName != this.requested[retainedCount].sourceName) {
                fromDiff.sourceChanged = true;
            }

            retainedCount++;
        }

        if (retainedCount < fromOldCount && retainedCount < fromCount) {
            if (!this.applied[retainedCount].valid) {
                DrawWorkload::recordCheck(waveInvalidated);
            } else {
                DrawWorkload::recordCheck(waveStructure);
            }
        } else if (fromCount > fromOldCount) {
            DrawWorkload::recordCheck(waveAppend);
        }

        fromDiff.structureChanged = aligned || retainedCount != fromOldCount || retainedCount != fromCount;
        fromDiff.retainedCount = retainedCount;
        fromDiff.removeStart = retainedCount;
        fromDiff.removeCount = 0;
        if (retainedCount < fromCount && fromOldCount > fromCount
                && this.matchesSuffix(retainedCount, fromCount, fromOldCount - fromCount)) {
            fromDiff.removeCount = fromOldCount - fromCount;
            fromDiff.retainedCount = fromCount;
        }
    }

    /**
     * 差分確定後に存在確認の省略状態を解除し、削除前の共通部分だけ履歴区分を更新する。
     */
    void prepareAudit(const DrawWaveObjectDiff &fromDiff) {
        if (fromDiff.structureChanged || fromDiff.sourceChanged || fromDiff.firstHistoryChange >= 0) {
            this.checks.invalidateQuiet();
        }

        if (fromDiff.firstHistoryChange < 0) {
            return;
        }

        for (int i = fromDiff.firstHistoryChange; i < fromDiff.removeStart; i++) {
            this.applied[i].history = this.requested[i].history;
        }
    }

    /**
     * 照合済みの先頭を更新し、以降は順番に作成する。失敗した要素は次回作り直す。
     */
    bool writeObjects(const int fromCount, const int fromRetainedCount, const bool fromStableSlots) {
        bool succeeded = true;
        for (int i = 0; i < fromCount; i++) {
            bool restore = i < fromRetainedCount && this.applied[i].missing;
            if (i >= fromRetainedCount || restore) {
                this.applied[i] = this.requested[i];
                if (!DrawWaveObjectWriter::create(this.requested[i])) {
                    this.applied[i].valid = false;
                    succeeded = false;
                    if (restore) {
                        DrawWorkload::recordCheck(waveEventRestoreFailed);
                    }
                } else if (restore) {
                    DrawWorkload::recordCheck(waveEventRestored);
                }

                continue;
            }

            // 監査後も同じ位置に残ったラベルだけ、属性比較と文字列の再代入を省く。
            if (fromStableSlots && this.requested[i].reusedInPlace) {
                continue;
            }

            if (!DrawWaveObjectWriter::update(this.applied[i], this.requested[i], false)) {
                this.applied[i].valid = false;
                succeeded = false;
                continue;
            }

            this.applied[i] = this.requested[i];
        }

        return succeeded;
    }

    /**
     * 削除後の末尾がすべて有効で、名前・種類・順序が要求と一致する場合だけ残す。
     */
    bool matchesSuffix(const int fromStart, const int fromCount, const int fromRemoved) {
        for (int i = fromStart; i < fromCount; i++) {
            int previous = i + fromRemoved;
            if (!this.applied[previous].valid || this.applied[previous].name != this.requested[i].name
                    || this.applied[previous].type != this.requested[i].type) {
                return false;
            }
        }

        return true;
    }

    /**
     * 終端を含まない範囲を後ろから削除し、途中で失敗しても削除済みの要素は再利用しない。
     */
    bool deleteRange(const int fromStart, const int fromEnd) {
        for (int i = fromEnd - 1; i >= fromStart; i--) {
            if (!DrawSyncTiming::command(ObjectDelete(0, this.applied[i].name))
                    && DrawSyncTiming::findObject(0, this.applied[i].name) >= 0) {
                return false;
            }

            this.applied[i].valid = false;
        }

        return true;
    }

    /**
     * 描画要求のコピー時に、同じ位置での再利用可否を今回の判定で上書きする。
     */
    void setRequest(const int fromIndex, const DrawWaveObjectValue &fromValue, const bool fromReusedInPlace) {
        this.requested[fromIndex] = fromValue;
        this.requested[fromIndex].reusedInPlace = fromReusedInPlace;
        this.requested[fromIndex].missing = false;
    }

    /**
     * 分析オブジェクトへの参照を持たず、表示値だけを保存する。
     */
    void add(DrawWaveObjectValue &fromValue) {
        int count = ArraySize(this.requested);
        if (ArrayResize(this.requested, count + 1, 128) != count + 1) {
            this.requestFailed = true;
            return;
        }

        this.setRequest(count, fromValue, false);
        this.requested[count].valid = true;
        this.slots.assign(this.requested, this.applied, count);
        this.requested[count].history = this.historyLabels && fromValue.type == OBJ_TEXT;
    }
};

#endif // MSTNG_DRAW_WAVE_OBJECT_CACHE_MQH
