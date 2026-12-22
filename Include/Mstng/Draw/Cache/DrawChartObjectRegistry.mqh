//+------------------------------------------------------------------+
//|                                      DrawChartObjectRegistry.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DRAW_CHART_OBJECT_REGISTRY_MQH
#define MSTNG_DRAW_CHART_OBJECT_REGISTRY_MQH

#include <Mstng\Common\DrawSyncTiming.mqh>

/**
 * 一要素へ送信できた表示設定だけを保持する。
 */
struct DrawChartObjectProperties {
    /** 存在確認または作成要求が成功した場合true。 */
    bool existenceReady;

    /** 優先巡回で短い確認周期を使う場合true。 */
    bool priorityCheck;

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
        this.currentIndex = -1;
        this.createdObjects = false;
        this.propertiesChanged = false;
        this.auditIndex = 0;
        this.priorityIndex = 0;
        this.historyFirst = false;
        this.auditTick = 0;
        this.auditPrepared = false;
    }

    /**
     * 今回使用する名前の記録を開始する。
     */
    void begin(const long fromChartId, const bool fromHidden = false) {
        this.auditPrepared = false;
        if (this.chartId != fromChartId) {
            this.auditIndex = 0;
            this.priorityIndex = 0;
            this.historyFirst = false;
            this.auditTick = 0;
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
        int count = ArraySize(this.names);
        if (!this.cacheProperties || count == 0) {
            return false;
        }

        ulong currentTick = GetTickCount64();
        int limit = count;
        ulong startedMicros = 0;
        if (fromDistributed) {
            // 持ち越した既存要素を同じ描画のensureで再確認しない。
            this.auditPrepared = true;
            if (this.auditTick > 0 && currentTick >= this.auditTick && currentTick - this.auditTick < 1000) {
                return false;
            }

            if (count > 32) {
                this.auditTick = currentTick;
                limit = (count + 11) / 12;
            }

            startedMicros = GetMicrosecondCount();
        }

        bool missing = false;
        for (int i = 0; i < limit; i++) {
            if (this.auditIndex >= count) {
                this.auditIndex = 0;
            }

            int index = this.auditIndex++;
            if (!this.properties[index].existenceReady) {
                continue;
            }
            if (currentTick >= this.properties[index].lastExistenceCheckTick
                    && currentTick - this.properties[index].lastExistenceCheckTick < (ulong)(5000 + index % 16 * 125)) {
                continue;
            }

            if (DrawSyncTiming::findObject(this.chartId, this.names[index]) >= 0) {
                this.properties[index].lastExistenceCheckTick = currentTick;
            } else {
                this.resetProperties(index);
                missing = true;
            }

            if (fromDistributed && i + 1 < limit && GetMicrosecondCount() - startedMicros >= 5000) {
                this.auditTick = currentTick;
                break;
            }
        }

        return missing;
    }

    /**
     * 最後に確保した要素の確認優先度を記録する。表示順が変わるたびに設定し直す。
     */
    void setAuditPriority(const bool fromPriority) {
        if (this.cacheProperties && this.currentIndex >= 0) {
            this.properties[this.currentIndex].priorityCheck = fromPriority;
        }
    }

    /**
     * 保存観測用に直近と過去を分けて確認する。通常のアラートやパネルの巡回には適用しない。
     * 既存要素の確認だけを最大16件・5msで区切り、新規・欠落・設定失敗はensureで即時処理する。
     */
    bool refreshPrioritizedObjects(const long fromAuditChartId) {
        int count = ArraySize(this.names);
        if (!this.cacheProperties || count == 0) {
            return false;
        }

        this.auditPrepared = true;
        ulong now = GetTickCount64();
        if (this.auditTick > 0 && now >= this.auditTick && now - this.auditTick < 1000) {
            return false;
        }

        // 3秒中1秒をチャートごとの休止枠にする。遅延で同じ枠に戻っても永続的に保留しない。
        if (this.auditTick > 0 && now >= this.auditTick && now - this.auditTick < 2500
                && (now / 1000) % 3 == (ulong)fromAuditChartId % 3) {
            return false;
        }

        this.auditTick = now;
        ulong started = GetMicrosecondCount();
        int checks = 0;
        bool missing = false;
        for (int pass = 0; pass < 2; pass++) {
            bool priority = (pass == 0) != this.historyFirst;
            ulong interval = 20000;
            if (priority) {
                interval = 5000;
            }

            for (int i = 0; i < count; i++) {
                int index = this.nextAuditIndex(priority, count);
                if (this.properties[index].priorityCheck != priority || !this.properties[index].existenceReady) {
                    continue;
                }

                ulong last = this.properties[index].lastExistenceCheckTick;
                if (now >= last && now - last < interval) {
                    continue;
                }

                if (DrawSyncTiming::findObject(this.chartId, this.names[index]) >= 0) {
                    this.properties[index].lastExistenceCheckTick = now;
                } else {
                    this.resetProperties(index);
                    missing = true;
                }

                checks++;
                if (checks >= 16 || GetMicrosecondCount() - started >= 5000) {
                    this.historyFirst = priority;

                    return missing;
                }
            }
        }

        this.historyFirst = false;

        return missing;
    }

    /**
     * 名前を使用中として記録し、通常描画では存在しない要素だけを作成する。
     * 非表示で組み立てる次世代の新規名は、個別の同期照会を挟まずshowで公開前に確認する。
     * @param fromManagedCheck 背景の欠落を描画前に別途確認し、世代ごと復旧する場合true。
     */
    bool ensure(const string fromName, const ENUM_OBJECT fromType, const bool fromManagedCheck = false) {
        this.currentIndex = -1;
        int index = this.findName(fromName);
        int count = ArraySize(this.names);
        bool newHiddenObject = this.hidden && index < 0;

        if (index < 0) {
            // 前面化では多数の要素を一度に追加するため、管理配列の領域を64件単位で確保する。
            int reserve = 0;
            if (newHiddenObject) {
                reserve = 63;
            }

            if (ArrayResize(this.names, count + 1, reserve) != count + 1) {
                return false;
            }

            if (ArrayResize(this.used, count + 1, reserve) != count + 1) {
                ArrayResize(this.names, count);

                return false;
            }

            if (this.cacheProperties) {
                if (ArrayResize(this.properties, count + 1, reserve) != count + 1) {
                    ArrayResize(this.names, count);
                    ArrayResize(this.used, count);

                    return false;
                }

                this.resetProperties(count);
            }

            index = count;
            this.names[index] = fromName;
            this.insertNameIndex(index);
        }

        this.used[index] = true;
        ulong currentTick = GetTickCount64();
        if (this.cacheProperties && this.properties[index].existenceReady
                && (fromManagedCheck || this.auditPrepared || (currentTick >= this.properties[index].lastExistenceCheckTick
                    && currentTick - this.properties[index].lastExistenceCheckTick
                        < (ulong)(5000 + index % 16 * 125)))) {
            this.currentIndex = index;

            return true;
        }

        if (!newHiddenObject && DrawSyncTiming::findObject(this.chartId, fromName) >= 0) {
            if (this.cacheProperties) {
                this.properties[index].existenceReady = true;
                this.properties[index].lastExistenceCheckTick = currentTick;
            }

            this.currentIndex = index;

            return true;
        }

        if (this.cacheProperties) {
            this.resetProperties(index);
        }

        if (!ObjectCreate(this.chartId, fromName, fromType, 0, 0, 0)) {
            return false;
        }

        this.createdObjects = true;
        if (this.hidden) {
            if (!ObjectSetInteger(this.chartId, fromName, OBJPROP_TIMEFRAMES, OBJ_NO_PERIODS)) {
                return false;
            }
        }

        if (this.cacheProperties) {
            this.properties[index].existenceReady = true;
            this.properties[index].lastExistenceCheckTick = currentTick;
        }

        this.currentIndex = index;

        return true;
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
                ObjectSetInteger(this.chartId, fromName, fromProperty, fromValue));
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

        if (!ObjectSetInteger(this.chartId, fromName, fromProperty, fromValue)) {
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
                ObjectSetString(this.chartId, fromName, fromProperty, fromValue));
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

        if (!ObjectSetString(this.chartId, fromName, fromProperty, fromValue)) {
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
        int nextAuditIndex = this.auditIndex;
        for (int i = 0; i < ArraySize(this.names); i++) {
            bool keep = this.used[i];
            if (!keep && DrawSyncTiming::findObject(this.chartId, this.names[i]) >= 0) {
                if (ObjectDelete(this.chartId, this.names[i])) {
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
            } else if (i < this.auditIndex) {
                nextAuditIndex--;
            }
        }

        if (count != ArraySize(this.names)) {
            this.auditIndex = nextAuditIndex;
            ArrayFree(this.nameIndexes);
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
            bool shown = ObjectSetInteger(this.chartId, this.names[i], OBJPROP_TIMEFRAMES, OBJ_ALL_PERIODS);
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
            ObjectDelete(this.chartId, this.names[i]);
        }

        ArrayFree(this.names);
        ArrayFree(this.nameIndexes);
        ArrayFree(this.used);
        ArrayFree(this.properties);
        this.currentIndex = -1;
        this.createdObjects = false;
        this.propertiesChanged = false;
        this.auditIndex = 0;
        this.priorityIndex = 0;
        this.historyFirst = false;
        this.auditTick = 0;
        this.auditPrepared = false;
    }

    /**
     * 今回のbegin以降に新規作成・復元要求が成功した場合trueを返す。
     * finish後も保持し、プロパティ変更だけでは表示順の変更と判定しない。
     */
    bool hasCreatedObjects() { return this.createdObjects; }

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
    int nameIndexes[];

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

    /** 分散存在確認を再開する位置。 */
    int auditIndex;

    /** 優先要素を次に調べる位置。 */
    int priorityIndex;

    /** 時間切れの際にもう一方の巡回を先に進める。 */
    bool historyFirst;

    /** 前回の分散存在確認時刻（ミリ秒）。 */
    ulong auditTick;

    /** この描画では既存要素を分散確認に任せる場合true。 */
    bool auditPrepared;

    /** 所有名と同じ順序の送信済み設定。 */
    DrawChartObjectProperties properties[];

    /**
     * 直近と過去の巡回位置を独立して進める。配列縮小時は先頭から再開する。
     */
    int nextAuditIndex(const bool fromPriority, const int fromCount) {
        if (fromPriority) {
            if (this.priorityIndex >= fromCount) {
                this.priorityIndex = 0;
            }

            return this.priorityIndex++;
        }

        if (this.auditIndex >= fromCount) {
            this.auditIndex = 0;
        }

        return this.auditIndex++;
    }

    /**
     * 名前を二分探索する。索引の確保に失敗した場合は従来の順次検索へ戻す。
     */
    int findName(const string fromName) {
        int count = ArraySize(this.names);
        if (ArraySize(this.nameIndexes) != count) {
            ArrayFree(this.nameIndexes);
            for (int i = 0; i < count; i++) {
                if (!this.insertNameIndex(i)) {
                    break;
                }
            }
        }

        if (ArraySize(this.nameIndexes) == count) {
            int position = this.findNamePosition(fromName);
            if (position < count && this.names[this.nameIndexes[position]] == fromName) {
                return this.nameIndexes[position];
            }

            return -1;
        }

        for (int i = 0; i < count; i++) {
            if (this.names[i] == fromName) {
                return i;
            }
        }

        return -1;
    }

    /**
     * 名前順の索引内で一致位置、または挿入位置を返す。
     */
    int findNamePosition(const string fromName) {
        int leftIndex = 0;
        int rightIndex = ArraySize(this.nameIndexes);
        while (leftIndex < rightIndex) {
            int middleIndex = leftIndex + (rightIndex - leftIndex) / 2;
            if (StringCompare(this.names[this.nameIndexes[middleIndex]], fromName) < 0) {
                leftIndex = middleIndex + 1;
            } else {
                rightIndex = middleIndex;
            }
        }

        return leftIndex;
    }

    /**
     * 作成順を変更せず、末尾へ追加した名前を検索索引へ登録する。
     */
    bool insertNameIndex(const int fromIndex) {
        int count = ArraySize(this.nameIndexes);
        if (count != fromIndex) {
            ArrayFree(this.nameIndexes);

            return false;
        }

        int position = this.findNamePosition(this.names[fromIndex]);
        if (ArrayResize(this.nameIndexes, count + 1, 128) != count + 1) {
            ArrayFree(this.nameIndexes);

            return false;
        }

        for (int i = count; i > position; i--) {
            this.nameIndexes[i] = this.nameIndexes[i - 1];
        }

        this.nameIndexes[position] = fromIndex;

        return true;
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
        this.properties[fromIndex].lastExistenceCheckTick = 0;
        this.properties[fromIndex].integerCount = 0;
        this.properties[fromIndex].stringCount = 0;
        for (int i = 0; i < ArraySize(this.properties[fromIndex].stringValues); i++) {
            this.properties[fromIndex].stringValues[i] = "";
        }
    }
};

#endif // MSTNG_DRAW_CHART_OBJECT_REGISTRY_MQH
