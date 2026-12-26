//+------------------------------------------------------------------+
//|                                      DrawChartObjectRegistry.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DRAW_CHART_OBJECT_REGISTRY_MQH
#define MSTNG_DRAW_CHART_OBJECT_REGISTRY_MQH

#include <Mstng\Common\DrawSyncTiming.mqh>
#include <Mstng\Common\DrawWorkload.mqh>
#include <Mstng\Draw\Cache\DrawAuditBudget.mqh>
#include <Mstng\Draw\Cache\DrawChartObjectNameIndex.mqh>
#include <Mstng\Draw\Cache\DrawChartObjectProperties.mqh>
#include <Mstng\Draw\Cache\DrawObjectAuditSchedule.mqh>
#include <Mstng\Draw\Cache\DrawPanelAuditState.mqh>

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
        this.ownedMarkers = false;
        this.cacheProperties = fromCacheProperties;
        this.panelAudit.reset();
        this.stablePanel = false;
        this.resetDrawState();
        this.audit.reset();
        this.auditPrepared = false;
    }

    /**
     * 今回使用する名前の記録を開始する。
     */
    void begin(const long fromChartId, const bool fromHidden = false, const bool fromOwnedMarkers = false) {
        this.ownedMarkers = fromOwnedMarkers && this.cacheProperties && !fromHidden;
        this.auditPrepared = false;
        this.stablePanel = false;
        if (this.chartId != fromChartId) {
            this.audit.reset();
            this.panelAudit.reset();
            for (int i = 0; i < ArraySize(this.properties); i++) {
                this.properties[i].reset();
            }
        }

        this.chartId = fromChartId;
        this.hidden = fromHidden;
        this.resetDrawState();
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
    void setAuditPriority(const bool fromPriority, const long fromTime = 0, const bool fromKeepInterval = false) {
        if (this.cacheProperties && this.currentIndex >= 0) {
            if (this.properties[this.currentIndex].priorityCheck != fromPriority
                    || this.properties[this.currentIndex].keepPriorityInterval != fromKeepInterval) {
                this.properties[this.currentIndex].historyChecks = 0;
                this.audit.invalidateDeadline();
            }

            this.properties[this.currentIndex].priorityCheck = fromPriority;
            this.properties[this.currentIndex].keepPriorityInterval = fromKeepInterval;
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
     * @param fromQuiet 前回の描画で新規作成・復旧がなく、表示条件も変わっていない場合true。
     */
    void setStablePanel(const bool fromStable, const bool fromQuiet = false) {
        this.stablePanel = fromStable;
        this.quietPanel = fromStable && fromQuiet;
        if (!fromStable) {
            this.panelAudit.reset();
        }
    }

    /**
     * 同じパネルの固定要素を使用中として残す。未登録・復旧待ち・欠落時は通常のensureへ戻す。
     * 背景は別途巡回し、期限が来た文字だけを通常描画と同じ確認予算で照合する。
     */
    bool retainPanelObject(const string fromName, const bool fromManagedCheck, const int fromExtraAuditMs) {
        if (!this.stablePanel || !this.cacheProperties) {
            return false;
        }

        int insertPosition = -1;
        int index = this.findDrawIndex(fromName, insertPosition);
        if (index < 0 || !this.properties[index].existenceReady) {
            return false;
        }

        ulong currentTick = GetTickCount64();
        if (!this.verifyExisting(index, currentTick, fromManagedCheck, fromExtraAuditMs, false)) {
            this.properties[index].reset();

            return false;
        }

        this.used[index] = true;

        return true;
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
        this.nextIntegerSlot = 0;
        int count = ArraySize(this.names);
        int index = this.findOrRegister(fromName);
        if (index < 0) {
            return false;
        }

        this.used[index] = true;
        ulong currentTick = GetTickCount64();
        if (this.verifyExisting(index, currentTick, fromManagedCheck, fromExtraAuditMs, index == count)) {
            this.currentIndex = index;

            return true;
        }

        bool restoring = this.cacheProperties && this.properties[index].deletionPending;
        if (!this.createObject(index, fromType)) {
            if (restoring) {
                this.properties[index].deletionPending = true;
            }

            return false;
        }

        if (restoring) {
            DrawWorkload::recordCheck(markerRestored);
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
     * ensure直後、専用の保存マーカーで前回の設定が揃い、可変項目が一致する場合だけtrue。
     * DrawCachedLabelの整数11件・文字列3件が揃わない新規作成・復旧・設定途中は通常設定に戻す。
     */
    bool matchesMarkerLabel(const string fromText, const int fromX, const int fromY, const int fromSize,
            const long fromColor, const string fromFont, const string fromTooltip, const long fromZOrder, const long fromAnchor) {
        int index = this.currentIndex;

        return this.ownedMarkers && index >= 0 && this.properties[index].auditTime > 0
            && this.properties[index].integerCount == 11 && this.properties[index].stringCount == 3
            && this.properties[index].integerSlot(OBJPROP_XDISTANCE, fromX, 2) < 0
            && this.properties[index].integerSlot(OBJPROP_YDISTANCE, fromY, 3) < 0
            && this.properties[index].integerSlot(OBJPROP_COLOR, fromColor, 4) < 0
            && this.properties[index].stringSlot(OBJPROP_TEXT, fromText) < 0
            && this.properties[index].integerSlot(OBJPROP_ANCHOR, fromAnchor, 1) < 0
            && this.properties[index].integerSlot(OBJPROP_FONTSIZE, fromSize, 5) < 0
            && this.properties[index].integerSlot(OBJPROP_ZORDER, fromZOrder, 10) < 0
            && this.properties[index].stringSlot(OBJPROP_FONT, fromFont) < 0
            && this.properties[index].stringSlot(OBJPROP_TOOLTIP, fromTooltip) < 0;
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

        int slot = this.properties[index].integerSlot(fromProperty, fromValue, this.nextIntegerSlot);
        this.nextIntegerSlot++;
        if (slot < 0) {
            return true;
        }

        if (!DrawSyncTiming::command(ObjectSetInteger(this.chartId, fromName, fromProperty, fromValue))) {
            this.properties[index].existenceReady = false;

            return false;
        }

        this.propertiesChanged = true;
        this.properties[index].rememberInteger(slot, fromProperty, fromValue);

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

        int slot = this.properties[index].stringSlot(fromProperty, fromValue);
        if (slot < 0) {
            return true;
        }

        if (!DrawSyncTiming::command(ObjectSetString(this.chartId, fromName, fromProperty, fromValue))) {
            this.properties[index].existenceReady = false;

            return false;
        }

        this.propertiesChanged = true;
        this.properties[index].rememberString(slot, fromProperty, fromValue);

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
        int originalCount = ArraySize(this.names);
        int newIndexes[];
        bool mapping = false;
        for (int i = 0; i < originalCount; i++) {
            bool keep = this.used[i];
            if (!keep && !this.deleteIfPresent(i)) {
                success = false;
                keep = true;
            }

            if (keep) {
                if (count != i) {
                    this.moveObjectSlot(i, count);
                    if (mapping) {
                        newIndexes[i] = count;
                    }
                }

                count++;
            } else {
                // 最初に削除できた時だけ変換表を確保し、それ以前の添字はそのまま残す。
                if (count == i) {
                    mapping = ArrayResize(newIndexes, originalCount) == originalCount;
                    if (mapping) {
                        for (int j = 0; j < i; j++) {
                            newIndexes[j] = j;
                        }
                    }
                }

                if (mapping) {
                    newIndexes[i] = -1;
                }

                if (i < this.audit.position()) {
                    nextAuditIndex--;
                }
            }
        }

        this.panelAudit.finish(count != originalCount);
        this.finishCompaction(count, nextAuditIndex, newIndexes);
        this.currentIndex = -1;
        this.nextDrawIndex = 0;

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
                this.properties[count - 1].reset();
            }

            return false;
        }

        bool success = true;
        for (int i = 0; i < count; i++) {
            bool shown = DrawSyncTiming::command(ObjectSetInteger(this.chartId, this.names[i], OBJPROP_TIMEFRAMES, OBJ_ALL_PERIODS));
            if (!shown && this.cacheProperties) {
                this.properties[i].reset();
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
        this.panelAudit.reset();
        ArrayFree(this.used);
        ArrayFree(this.properties);
        this.resetDrawState();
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
     * 登録中の保存マーカーだけを再照合の対象にする。自分で回収した名前と重複通知は無視する。
     * @return 次回の描画を予約する必要がある場合true。
     */
    bool noticeMarkerDeletion(const string fromName) {
        if (!this.cacheProperties) {
            return false;
        }

        int index = this.findName(fromName);
        if (index < 0 || !this.properties[index].existenceReady) {
            return false;
        }

        this.properties[index].reset();
        this.properties[index].deletionPending = true;
        this.audit.invalidateDeadline();

        return true;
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
            this.properties[index].reset();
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

    /** 専用接頭辞を使う保存観測で未登録名と回収名の事前照会を省略する。 */
    bool ownedMarkers;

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

    /** ensure後に整数設定を登録順で照合する次の候補。 */
    int nextIntegerSlot;

    /** 作成順に描画が続いたときの次の候補。属性の書込先とは独立して保持する。 */
    int nextDrawIndex;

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

    /** 表示条件に変化のないパネルで追加の間引きを許可する場合true。 */
    bool quietPanel;

    /** 波動パネルの定期確認の再開状態。 */
    DrawPanelAuditState panelAudit;

    /** 所有名と同じ順序の送信済み設定。 */
    DrawChartObjectProperties properties[];

    /**
     * 描画位置と変更記録を初期化する。finish後は変更記録を参照するため位置だけを戻す。
     */
    void resetDrawState() {
        this.currentIndex = -1;
        this.nextIntegerSlot = 0;
        this.nextDrawIndex = 0;
        this.quietPanel = false;
        this.panelAudit.begin();
        this.createdObjects = false;
        this.propertiesChanged = false;
    }

    /**
     * 保存マーカーは削除要求を先に送り、失敗時だけ既に消失したか確認する。
     * 削除できず残っている要素は、次回の再試行のため登録を残す。
     */
    bool deleteIfPresent(const int fromIndex) {
        if (!this.ownedMarkers && DrawSyncTiming::findObject(this.chartId, this.names[fromIndex]) < 0) {
            return true;
        }

        if (!DrawSyncTiming::command(ObjectDelete(this.chartId, this.names[fromIndex]))) {
            return this.ownedMarkers && DrawSyncTiming::findObject(this.chartId, this.names[fromIndex]) < 0;
        }

        this.propertiesChanged = true;

        return true;
    }

    /**
     * 残す要素の作成順を保ち、名前・使用状態・属性を同じ位置へ詰め直す。
     */
    void moveObjectSlot(const int fromSource, const int fromTarget) {
        this.names[fromTarget] = this.names[fromSource];
        this.used[fromTarget] = this.used[fromSource];
        if (this.cacheProperties) {
            this.properties[fromTarget] = this.properties[fromSource];
        }
    }

    /**
     * 詰め直した件数に合わせて巡回位置と管理配列を更新し、名前順を保って添字を置換する。
     */
    void finishCompaction(const int fromCount, const int fromNextAuditIndex, const int &fromNewIndexes[]) {
        if (fromCount == ArraySize(this.names)) {
            return;
        }

        this.audit.resumeAt(fromNextAuditIndex);
        this.nameIndex.compact(fromNewIndexes, fromCount);
        ArrayResize(this.names, fromCount);
        ArrayResize(this.used, fromCount);
        if (this.cacheProperties) {
            ArrayResize(this.properties, fromCount);
        }
    }

    /**
     * 作成順に再描画する場合は名前の完全一致で位置を確定する。
     * 表示順の変更や一部省略時は通常の名前検索に戻り、見つかった位置から予測を再開する。
     */
    int findDrawIndex(const string fromName, int &fromPosition) {
        int index = this.nextDrawIndex;
        if (index >= ArraySize(this.names) || this.names[index] != fromName) {
            index = this.nameIndex.findWithPosition(this.names, fromName, fromPosition);
        }

        if (index >= 0) {
            this.nextDrawIndex = index + 1;
        }

        return index;
    }

    /**
     * 既存名の添字を返し、新規なら管理配列をそろえてから検索対象に加える。
     * 確保できない場合は元の件数へ戻して負の値を返す。
     */
    int findOrRegister(const string fromName) {
        int insertPosition = -1;
        int index = this.findDrawIndex(fromName, insertPosition);
        if (index >= 0) {
            return index;
        }

        int count = ArraySize(this.names);
        if (!this.appendObjectSlot(count)) {
            return -1;
        }

        this.names[count] = fromName;
        this.nameIndex.insert(this.names, count, insertPosition);

        return count;
    }

    /**
     * 管理配列を1件分拡張する。途中で確保に失敗した場合は拡張済みの配列だけを戻す。
     */
    bool appendObjectSlot(const int fromCount) {
        int nextCount = fromCount + 1;

        // 前面化と保存マーカーの範囲切替では、管理配列の領域を64件単位で確保する。
        int reserve = 0;
        if (this.hidden || this.ownedMarkers) {
            reserve = 63;
        }

        if (ArrayResize(this.names, nextCount, reserve) != nextCount) {
            return false;
        }

        if (ArrayResize(this.used, nextCount, reserve) != nextCount) {
            ArrayResize(this.names, fromCount);

            return false;
        }

        if (this.cacheProperties) {
            if (ArrayResize(this.properties, nextCount, reserve) != nextCount) {
                ArrayResize(this.names, fromCount);
                ArrayResize(this.used, fromCount);

                return false;
            }

            this.properties[fromCount].reset();
        }

        return true;
    }

    /**
     * 固定セルの維持と通常描画で同じ確認期限と時間制限を使う。
     * 期限内・延期時は確認時刻を延長しない。未確認または欠落時の作成はensureに任せる。
     */
    bool verifyExisting(const int fromIndex, const ulong fromTick, const bool fromManagedCheck,
            const int fromExtraAuditMs, const bool fromNewName) {
        bool skipPanelAudit = this.stablePanel && this.panelAudit.shouldSkip(fromIndex);
        if (this.canReuseObject(fromIndex, fromTick, fromManagedCheck, fromExtraAuditMs)) {
            return true;
        }

        bool periodic = this.stablePanel && this.cacheProperties && this.properties[fromIndex].existenceReady;
        if (periodic && skipPanelAudit) {
            // 期限切れの既存要素だけを集計し、残りの予算判定と同期照会を省略する。
            DrawWorkload::recordCheck(auditPanelSkipped);

            return true;
        }

        if (periodic && !this.auditBudget.allow(fromTick)) {
            this.panelAudit.defer(fromIndex);

            return true;
        }

        if (!this.checkExistingObject(fromIndex, fromNewName, periodic)) {
            return false;
        }

        this.markObjectReady(fromIndex, fromTick);

        return true;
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
            delay = this.audit.panelDelayMs(fromExtraAuditMs, this.quietPanel);
        }

        return fromManagedCheck || this.auditPrepared
            || this.audit.isFresh(fromIndex, fromTick, this.properties[fromIndex].lastExistenceCheckTick, delay);
    }

    /**
     * 専用マーカーと非表示の次世代で未登録の名前だけ同期検索を省略する。
     */
    bool canSkipLookup(const bool fromNewName) {
        if (!fromNewName) {
            return false;
        }

        if (this.ownedMarkers) {
            DrawWorkload::recordMarkerFindSkip();

            return true;
        }

        return this.hidden;
    }

    /**
     * 非表示の新規名と専用接頭辞のマーカーの新規名は存在確認を省く。
     */
    bool checkExistingObject(const int fromIndex, const bool fromNewName, const bool fromPeriodic) {
        if (this.canSkipLookup(fromNewName)) {
            return false;
        }

        // 削除通知・定期確認の欠落・書込失敗からの復旧は、同名の再作成も考慮して照合する。
        if (!fromNewName && this.cacheProperties && !this.properties[fromIndex].existenceReady) {
            return DrawSyncTiming::findObject(this.chartId, this.names[fromIndex], workloadRepairFind) >= 0;
        }

        return DrawAuditBudget::find(this.chartId, this.names[fromIndex], fromPeriodic) >= 0;
    }

    /**
     * 未作成・消失時には以前の属性を破棄し、必要な場合は公開を保留する。
     */
    bool createObject(const int fromIndex, const ENUM_OBJECT fromType) {
        string name = this.names[fromIndex];
        if (this.cacheProperties) {
            this.properties[fromIndex].reset();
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
            if (!this.properties[fromIndex].existenceReady) {
                this.properties[fromIndex].historyChecks = 0;
                this.audit.invalidateDeadline();
            }

            this.properties[fromIndex].deletionPending = false;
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
        if (!this.audit.begin(count, now, fromDistributed, fromPrioritized, fromChartId, fromFirst == 0)) {
            return false;
        }

        ENUM_DRAW_CHECK_DETAIL part = auditOtherDeferred;
        if (fromPrioritized) {
            part = auditMarkerDeferred;
        }

        bool missing = false;
        for (int index = this.audit.nextIndex(); index >= 0; index = this.audit.nextIndex()) {
            // 新しい表示範囲に残らない目印は、finishの削除処理に任せる。
            if (fromPrioritized && fromFirst > 0 && this.properties[index].auditTime > 0
                    && (this.properties[index].auditTime < fromFirst || this.properties[index].auditTime > fromLast)) {
                continue;
            }

            if (!this.properties[index].existenceReady || !this.audit.isDue(index, now,
                    this.properties[index].lastExistenceCheckTick, this.properties[index].priorityCheck,
                    this.properties[index].historyChecks, this.properties[index].keepPriorityInterval)) {
                continue;
            }

            if (fromDistributed && !this.auditBudget.allow(now, part)) {
                this.audit.retryCurrent();
                break;
            }

            if (fromPrioritized) {
                if (this.properties[index].priorityCheck) {
                    DrawWorkload::recordCheck(markerRecentChecks);
                } else {
                    DrawWorkload::recordCheck(markerHistoryChecks);
                }
            }

            if (DrawAuditBudget::find(this.chartId, this.names[index], fromDistributed) >= 0) {
                this.properties[index].lastExistenceCheckTick = now;
                if (fromPrioritized) {
                    this.properties[index].historyChecks = this.audit.nextHistoryChecks(this.properties[index].historyChecks);
                }
            } else {
                if (fromPrioritized) {
                    DrawWorkload::recordCheck(markerMissing);
                }

                this.properties[index].reset();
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
};

#endif // MSTNG_DRAW_CHART_OBJECT_REGISTRY_MQH
