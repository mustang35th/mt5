//+------------------------------------------------------------------+
//|                                      DrawChartObjectRegistry.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DRAW_CHART_OBJECT_REGISTRY_MQH
#define MSTNG_DRAW_CHART_OBJECT_REGISTRY_MQH

#include <Mstng\Common\DrawSyncTiming.mqh>
#include <Mstng\Draw\Cache\DrawAuditBudget.mqh>
#include <Mstng\Draw\Cache\DrawChartObjectNameIndex.mqh>
#include <Mstng\Draw\Cache\DrawObjectAuditSchedule.mqh>

/**
 * 一要素へ送信できた表示設定だけを保持する。
 */
struct DrawChartObjectProperties {
    /** 存在確認または作成要求が成功した場合true。 */
    bool existenceReady;

    /** 優先巡回で短い確認周期を使う場合true。 */
    bool priorityCheck;

    /** 保存マーカーの並び順を示す時刻。状態表示などは0。 */
    long auditTime;

    /** 最後に存在を確認した単調増加ミリ秒。 */
    ulong lastExistenceCheckTick;

    /** 整数設定の登録数。 */
    int integerCount;

    /** 整数設定の種類。 */
    ENUM_OBJECT_PROPERTY_INTEGER integerProperties[16];

    /** 送信済みの整数値。 */
    long integerValues[16];

    /** 文字列設定の登録数。 */
    int stringCount;

    /** 文字列設定の種類。 */
    ENUM_OBJECT_PROPERTY_STRING stringProperties[3];

    /** 送信済みの文字列。 */
    string stringValues[3];
};

/**
 * 一枚の描画が所有する名前を保持し、既存要素の再利用と不要要素の回収を行う。
 * 別世代を非表示で組み立てる場合は、完成後に背景から文字の順で公開する。
 */
class DrawChartObjectRegistry {
public:
    /**
     * オブジェクトを所有しない状態で初期化する。
     */
    DrawChartObjectRegistry(const bool fromCacheProperties = false) {
        this.chartId = 0;
        this.hidden = false;
        this.cacheProperties = fromCacheProperties;
        this.stablePanel = false;
        this.currentIndex = -1;
        this.createdObjects = false;
        this.propertiesChanged = false;
        this.audit.reset();
        this.auditPrepared = false;
    }

    /**
     * 今回使用する名前の記録を開始する。
     */
    void begin(const long fromChartId, const bool fromHidden = false) {
        this.auditPrepared = false;
        this.stablePanel = false;
        if (this.chartId != fromChartId) {
            this.audit.reset();
            for (int i = 0; i < ArraySize(this.properties); i++) {
                this.resetProperties(i);
            }
        }

        this.chartId = fromChartId;
        this.hidden = fromHidden;
        this.currentIndex = -1;
        this.createdObjects = false;
        this.propertiesChanged = false;
        for (int i = 0; i < ArraySize(this.used); i++) {
            this.used[i] = false;
        }
    }

    /**
     * 期限を迎えた既存要素を描画前に確認する。分散時は描画のない回にも続きを確認する。
     * 分散時はObjectFindの完了ごとに経過時間を確認し、5msに達したら次の要素から次回に持ち越す。
     * 未作成・欠落・設定失敗の要素はensureで個別に確認する。
     *
     * @return 今回の確認で欠落を検出した場合true。
     */
    bool refreshExistingObjects(const bool fromDistributed = false) {
        return this.auditObjects(fromDistributed, false, 0);
    }

    /**
     * 最後に確保した要素の確認優先度を記録する。表示順が変わるたびに設定し直す。
     */
    void setAuditPriority(const bool fromPriority, const long fromTime = 0) {
        if (this.cacheProperties && this.currentIndex >= 0) {
            this.properties[this.currentIndex].priorityCheck = fromPriority;
            this.properties[this.currentIndex].auditTime = fromTime;
        }
    }

    /**
     * 保存観測用に直近と過去を分けて確認する。通常のアラートやパネルの巡回には適用しない。
     * 既存要素の確認だけを最大8件・5msで区切り、新規・欠落・設定失敗はensureで即時処理する。
     */
    bool refreshPrioritizedObjects(const long fromAuditChartId, const long fromFirst = 0, const long fromLast = 0) {
        return this.auditObjects(true, true, fromAuditChartId, fromFirst, fromLast);
    }

    /**
     * 同じ表示世代・寸法の波動パネルだけ、文字とボタンの再照合を間引く。
     */
    void setStablePanel(const bool fromStable) {
        this.stablePanel = fromStable;
    }

    /**
     * 名前を使用中として記録し、通常描画では存在しない要素だけを作成する。
     * 非表示で組み立てる次世代の新規名は、個別の同期照会を挟まずshowで公開前に確認する。
     * @param fromManagedCheck 背景の欠落を描画前に別途確認し、世代ごと復旧する場合true。
     * @param fromExtraAuditMs 安定した波動パネルで通常の確認間隔に加えるミリ秒。
     */
    bool ensure(const string fromName, const ENUM_OBJECT fromType, const bool fromManagedCheck = false,
            const int fromExtraAuditMs = 0) {
        this.currentIndex = -1;
        int count = ArraySize(this.names);
        int index = this.findOrRegister(fromName);
        if (index < 0) {
            return false;
        }

        this.used[index] = true;
        ulong currentTick = GetTickCount64();
        if (this.canReuseObject(index, currentTick, fromManagedCheck, fromExtraAuditMs)) {
            this.currentIndex = index;

            return true;
        }

        bool newHiddenObject = this.hidden && index == count;
        bool periodic = this.stablePanel && this.cacheProperties && this.properties[index].existenceReady;
        if (periodic && !this.auditBudget.allow(currentTick)) {
            this.currentIndex = index;

            return true;
        }

        if (!this.checkExistingObject(index, newHiddenObject, periodic)
                && !this.createObject(index, fromType)) {
            return false;
        }

        this.markObjectReady(index, currentTick);

        return true;
    }

    /**
     * 安定したパネルでは新規作成・復旧直後の要素だけ押下状態を初期化する。
     * ensure直後、最初の整数属性を設定する前に確認する。
     */
    bool needsButtonReset() const {
        return !this.stablePanel || !this.cacheProperties || this.currentIndex < 0
            || this.properties[this.currentIndex].integerCount == 0;
    }

    /**
     * 直前に確保した要素の整数設定を、値が変わった場合だけ送信する。
     * 操作で変わるボタン状態と世代の公開状態は毎回送信する。
     */
    bool setInteger(const string fromName, const ENUM_OBJECT_PROPERTY_INTEGER fromProperty,
            const long fromValue) {
        int index = this.currentIndex;
        if (!this.cacheProperties || index < 0 || this.names[index] != fromName
                || fromProperty == OBJPROP_STATE || fromProperty == OBJPROP_TIMEFRAMES) {
            return this.recordWriteResult(fromName,
                DrawSyncTiming::command(ObjectSetInteger(this.chartId, fromName, fromProperty, fromValue)));
        }

        int slot = 0;
        for (; slot < this.properties[index].integerCount; slot++) {
            if (this.properties[index].integerProperties[slot] == fromProperty) {
                if (this.properties[index].integerValues[slot] == fromValue) {
                    return true;
                }

                break;
            }
        }

        if (!DrawSyncTiming::command(ObjectSetInteger(this.chartId, fromName, fromProperty, fromValue))) {
            this.properties[index].existenceReady = false;

            return false;
        }

        this.propertiesChanged = true;
        if (slot < ArraySize(this.properties[index].integerProperties)) {
            this.properties[index].integerProperties[slot] = fromProperty;
            this.properties[index].integerValues[slot] = fromValue;
            this.properties[index].integerCount = MathMax(this.properties[index].integerCount, slot + 1);
        }

        return true;
    }

    /**
     * 直前に確保した要素の文字列設定を、値が変わった場合だけ送信する。
     */
    bool setString(const string fromName, const ENUM_OBJECT_PROPERTY_STRING fromProperty,
            const string fromValue) {
        int index = this.currentIndex;
        if (!this.cacheProperties || index < 0 || this.names[index] != fromName) {
            return this.recordWriteResult(fromName,
                DrawSyncTiming::command(ObjectSetString(this.chartId, fromName, fromProperty, fromValue)));
        }

        int slot = 0;
        for (; slot < this.properties[index].stringCount; slot++) {
            if (this.properties[index].stringProperties[slot] == fromProperty) {
                if (this.properties[index].stringValues[slot] == fromValue) {
                    return true;
                }

                break;
            }
        }

        if (!DrawSyncTiming::command(ObjectSetString(this.chartId, fromName, fromProperty, fromValue))) {
            this.properties[index].existenceReady = false;

            return false;
        }

        this.propertiesChanged = true;
        if (slot < ArraySize(this.properties[index].stringProperties)) {
            this.properties[index].stringProperties[slot] = fromProperty;
            this.properties[index].stringValues[slot] = fromValue;
            this.properties[index].stringCount = MathMax(this.properties[index].stringCount, slot + 1);
        }

        return true;
    }

    /**
     * 描画されなかった要素だけを削除し、使用中の名前を残す。
     */
    bool finish() {
        this.auditPrepared = false;
        bool success = true;
        int count = 0;
        int nextAuditIndex = this.audit.position();
        for (int i = 0; i < ArraySize(this.names); i++) {
            bool keep = this.used[i];
            if (!keep && DrawSyncTiming::findObject(this.chartId, this.names[i]) >= 0) {
                if (DrawSyncTiming::command(ObjectDelete(this.chartId, this.names[i]))) {
                    this.propertiesChanged = true;
                } else {
                    success = false;
                    keep = true;
                }
            }

            if (keep) {
                this.names[count] = this.names[i];
                this.used[count] = this.used[i];
                if (this.cacheProperties && count != i) {
                    this.properties[count] = this.properties[i];
                }

                count++;
            } else if (i < this.audit.position()) {
                nextAuditIndex--;
            }
        }

        if (count != ArraySize(this.names)) {
            this.audit.resumeAt(nextAuditIndex);
            this.nameIndex.clear();
        }

        ArrayResize(this.names, count);
        ArrayResize(this.used, count);
        if (this.cacheProperties) {
            ArrayResize(this.properties, count);
        }

        this.currentIndex = -1;

        return success;
    }

    /**
     * 非表示の新世代を作成順で公開し、表示順が変わっても背景を文字より奥に保つ。
     * 公開中は同期取得を挟まず、背景から文字までの要求をまとめて送る。
     */
    bool show() {
        int count = ArraySize(this.names);
        if (count > 0 && DrawSyncTiming::findObject(this.chartId, this.names[count - 1]) < 0) {
            if (this.cacheProperties) {
                this.resetProperties(count - 1);
            }

            return false;
        }

        bool success = true;
        for (int i = 0; i < count; i++) {
            bool shown = DrawSyncTiming::command(ObjectSetInteger(this.chartId, this.names[i], OBJPROP_TIMEFRAMES, OBJ_ALL_PERIODS));
            if (!shown && this.cacheProperties) {
                this.resetProperties(i);
            }

            success = shown && success;
        }

        this.hidden = false;

        return success;
    }

    /**
     * 追跡している要素だけを解放する。
     */
    void clear() {
        for (int i = 0; i < ArraySize(this.names); i++) {
            DrawSyncTiming::command(ObjectDelete(this.chartId, this.names[i]));
        }

        ArrayFree(this.names);
        this.nameIndex.clear();
        ArrayFree(this.used);
        ArrayFree(this.properties);
        this.currentIndex = -1;
        this.createdObjects = false;
        this.propertiesChanged = false;
        this.audit.reset();
        this.auditPrepared = false;
    }

    /**
     * 今回のbegin以降に新規作成・復元要求が成功した場合trueを返す。
     * finish後も保持し、プロパティ変更だけでは表示順の変更と判定しない。
     */
    bool hasCreatedObjects() { return this.createdObjects; }

    /**
     * 描画中の世代に属する名前かをチャート照会なしで確認する。
     */
    bool containsName(const string fromName) {
        return this.findName(fromName) >= 0;
    }

    /**
     * 通常線との重複などで外部から削除した所有要素だけを次回作り直す。
     */
    void invalidateObject(const string fromName) {
        if (!this.cacheProperties) {
            return;
        }

        int index = this.findName(fromName);
        if (index >= 0) {
            this.resetProperties(index);
        }
    }

    /**
     * beginからfinishまでに作成・書込・削除を送信したか返す。
     */
    bool hasChanges() { return this.createdObjects || this.propertiesChanged; }

    /**
     * 所有する名前がない場合trueを返す。
     */
    bool isEmpty() { return ArraySize(this.names) == 0; }

private:
    /** 描画先チャート。 */
    long chartId;

    /** 今回の世代を非表示で組み立てる場合true。 */
    bool hidden;

    /** 作成順に保持する所有オブジェクト名。 */
    string names[];

    /** 名前の昇順で保持する作成順一覧への索引。 */
    DrawChartObjectNameIndex nameIndex;

    /** 今回の描画で使われた名前の場合true。 */
    bool used[];

    /** 共通パネルの表示設定を再利用する場合true。 */
    bool cacheProperties;

    /** 直前に確保した要素の位置。 */
    int currentIndex;

    /** 今回の描画で新規作成・復元要求が成功した場合true。 */
    bool createdObjects;

    /** 今回の描画でプロパティを書き込んだか、不要な要素を削除した場合true。 */
    bool propertiesChanged;

    /** タイマー内の共有上限による延期状態。 */
    DrawAuditBudget auditBudget;

    /** 通常・優先巡回の位置と処理制限。 */
    DrawObjectAuditSchedule audit;

    /** この描画では既存要素を分散確認に任せる場合true。 */
    bool auditPrepared;

    /** 通常版の安定した波動パネルで確認間隔を延長する場合true。 */
    bool stablePanel;

    /** 所有名と同じ順序の送信済み設定。 */
    DrawChartObjectProperties properties[];

    /**
     * 既存名の添字を返し、新規なら管理配列をそろえてから検索対象に加える。
     * 確保できない場合は元の件数へ戻して負の値を返す。
     */
    int findOrRegister(const string fromName) {
        int index = this.findName(fromName);
        if (index >= 0) {
            return index;
        }

        int count = ArraySize(this.names);

        // 前面化では多数の要素を一度に追加するため、管理配列の領域を64件単位で確保する。
        int reserve = 0;
        if (this.hidden) {
            reserve = 63;
        }

        if (ArrayResize(this.names, count + 1, reserve) != count + 1) {
            return -1;
        }

        if (ArrayResize(this.used, count + 1, reserve) != count + 1) {
            ArrayResize(this.names, count);

            return -1;
        }

        if (this.cacheProperties) {
            if (ArrayResize(this.properties, count + 1, reserve) != count + 1) {
                ArrayResize(this.names, count);
                ArrayResize(this.used, count);

                return -1;
            }

            this.resetProperties(count);
        }

        this.names[count] = fromName;
        this.nameIndex.insert(this.names, count);

        return count;
    }

    /**
     * 存在確認済みの要素だけ、別途の巡回結果または確認期限を利用する。
     */
    bool canReuseObject(const int fromIndex, const ulong fromTick, const bool fromManagedCheck, const int fromExtraAuditMs) {
        if (!this.cacheProperties || !this.properties[fromIndex].existenceReady) {
            return false;
        }

        int delay = 0;
        if (this.stablePanel) {
            delay = fromExtraAuditMs;
        }

        return fromManagedCheck || this.auditPrepared
            || this.audit.isFresh(fromIndex, fromTick, this.properties[fromIndex].lastExistenceCheckTick, delay);
    }

    /**
     * 非表示で組み立て中の新規名だけは公開時に確認する。
     */
    bool checkExistingObject(const int fromIndex, const bool fromNewHidden, const bool fromPeriodic) {
        return !fromNewHidden && DrawAuditBudget::find(this.chartId, this.names[fromIndex], fromPeriodic) >= 0;
    }

    /**
     * 未作成・消失時には以前の属性を破棄し、必要な場合は公開を保留する。
     */
    bool createObject(const int fromIndex, const ENUM_OBJECT fromType) {
        string name = this.names[fromIndex];
        if (this.cacheProperties) {
            this.resetProperties(fromIndex);
        }

        if (!DrawSyncTiming::command(ObjectCreate(this.chartId, name, fromType, 0, 0, 0))) {
            return false;
        }

        this.createdObjects = true;
        if (this.hidden) {
            if (!DrawSyncTiming::command(ObjectSetInteger(this.chartId, name, OBJPROP_TIMEFRAMES, OBJ_NO_PERIODS))) {
                return false;
            }
        }

        return true;
    }

    /**
     * 既存要素の確認成功と新規作成成功で、同じ確認時刻と書込先を設定する。
     */
    void markObjectReady(const int fromIndex, const ulong fromTick) {
        if (this.cacheProperties) {
            this.properties[fromIndex].existenceReady = true;
            this.properties[fromIndex].lastExistenceCheckTick = fromTick;
        }

        this.currentIndex = fromIndex;
    }

    /**
     * 通常と優先の両方で同じ欠落処理を行う。保留分は同じ描画のensureで再確認しない。
     */
    bool auditObjects(const bool fromDistributed, const bool fromPrioritized, const long fromChartId,
            const long fromFirst = 0, const long fromLast = 0) {
        int count = ArraySize(this.names);
        if (!this.cacheProperties || count == 0) {
            return false;
        }

        if (fromDistributed) {
            this.auditPrepared = true;
        }

        ulong now = GetTickCount64();
        if (!this.audit.begin(count, now, fromDistributed, fromPrioritized, fromChartId)) {
            return false;
        }

        bool missing = false;
        for (int index = this.audit.nextIndex(); index >= 0; index = this.audit.nextIndex()) {
            // 新しい表示範囲に残らない目印は、finishの削除処理に任せる。
            if (fromPrioritized && fromFirst > 0 && this.properties[index].auditTime > 0
                    && (this.properties[index].auditTime < fromFirst || this.properties[index].auditTime > fromLast)) {
                continue;
            }

            if (!this.properties[index].existenceReady || !this.audit.isDue(index, now,
                    this.properties[index].lastExistenceCheckTick, this.properties[index].priorityCheck)) {
                continue;
            }

            if (fromDistributed && !this.auditBudget.allow(now)) {
                this.audit.retryCurrent();
                break;
            }

            if (DrawAuditBudget::find(this.chartId, this.names[index], fromDistributed) >= 0) {
                this.properties[index].lastExistenceCheckTick = now;
            } else {
                this.resetProperties(index);
                missing = true;
            }

            if (this.audit.shouldStop(now)) {
                break;
            }
        }

        return missing;
    }

    /**
     * 名前から作成順の位置を取得する。
     */
    int findName(const string fromName) {
        return this.nameIndex.find(this.names, fromName);
    }

    /**
     * 通常の差分経路以外でも、設定失敗した要素を次回に確認し直す。
     */
    bool recordWriteResult(const string fromName, const bool fromSucceeded) {
        if (fromSucceeded) {
            this.propertiesChanged = true;
        } else if (this.cacheProperties) {
            int index = this.findName(fromName);
            if (index >= 0) {
                this.properties[index].existenceReady = false;
            }
        }

        return fromSucceeded;
    }

    /**
     * 再作成した要素へ全設定を送り直せるようにする。
     */
    void resetProperties(const int fromIndex) {
        this.properties[fromIndex].existenceReady = false;
        this.properties[fromIndex].priorityCheck = false;
        this.properties[fromIndex].auditTime = 0;
        this.properties[fromIndex].lastExistenceCheckTick = 0;
        this.properties[fromIndex].integerCount = 0;
        this.properties[fromIndex].stringCount = 0;
        for (int i = 0; i < ArraySize(this.properties[fromIndex].stringValues); i++) {
            this.properties[fromIndex].stringValues[i] = "";
        }
    }
};

#endif // MSTNG_DRAW_CHART_OBJECT_REGISTRY_MQH
