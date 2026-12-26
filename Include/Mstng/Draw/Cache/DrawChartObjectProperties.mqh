//+------------------------------------------------------------------+
//|                                    DrawChartObjectProperties.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DRAW_CHART_OBJECT_PROPERTIES_MQH
#define MSTNG_DRAW_CHART_OBJECT_PROPERTIES_MQH

/**
 * 一要素へ送信できた表示設定だけを保持する。
 */
struct DrawChartObjectProperties {
    /** 存在確認または作成要求が成功した場合true。 */
    bool existenceReady;

    /** 保存マーカーの削除通知後、同名要素の有無を確認するまでtrue。 */
    bool deletionPending;

    /** 優先巡回で短い確認周期を使う場合true。 */
    bool priorityCheck;

    /** 選択中のマーカー・状態表示の確認周期を維持する場合true。 */
    bool keepPriorityInterval;

    /** 削除通知が有効な間に同じ優先度のマーカーの定期確認に連続して成功した回数。 */
    int historyChecks;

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

    /**
     * 整数設定の更新位置を返す。同じ値を送信済みなら-1を返す。
     */
    int integerSlot(const ENUM_OBJECT_PROPERTY_INTEGER fromProperty, const long fromValue,
            const int fromExpectedSlot = -1) {
        // 同じ順で描画する場合は候補位置だけを確認し、順序が変わった場合は先頭から探す。
        int slot = fromExpectedSlot;
        if (slot < 0 || slot >= this.integerCount || this.integerProperties[slot] != fromProperty) {
            slot = 0;
            while (slot < this.integerCount && this.integerProperties[slot] != fromProperty) {
                slot++;
            }
        }

        if (slot < this.integerCount && this.integerValues[slot] == fromValue) {
            return -1;
        }

        return slot;
    }

    /**
     * 送信に成功した整数設定のみ保持する。上限を超えた属性は毎回送信する。
     */
    void rememberInteger(const int fromSlot, const ENUM_OBJECT_PROPERTY_INTEGER fromProperty,
            const long fromValue) {
        if (fromSlot < 0 || fromSlot >= ArraySize(this.integerProperties)) {
            return;
        }

        this.integerProperties[fromSlot] = fromProperty;
        this.integerValues[fromSlot] = fromValue;
        this.integerCount = MathMax(this.integerCount, fromSlot + 1);
    }

    /**
     * 文字列設定の更新位置を返す。同じ値を送信済みなら-1を返す。
     */
    int stringSlot(const ENUM_OBJECT_PROPERTY_STRING fromProperty, const string fromValue) {
        for (int i = 0; i < this.stringCount; i++) {
            if (this.stringProperties[i] == fromProperty) {
                if (this.stringValues[i] == fromValue) {
                    return -1;
                }

                return i;
            }
        }

        return this.stringCount;
    }

    /**
     * 送信に成功した文字列設定のみ保持する。上限を超えた属性は毎回送信する。
     */
    void rememberString(const int fromSlot, const ENUM_OBJECT_PROPERTY_STRING fromProperty,
            const string fromValue) {
        if (fromSlot < 0 || fromSlot >= ArraySize(this.stringProperties)) {
            return;
        }

        this.stringProperties[fromSlot] = fromProperty;
        this.stringValues[fromSlot] = fromValue;
        this.stringCount = MathMax(this.stringCount, fromSlot + 1);
    }

    /**
     * 再作成した要素へ全設定を送り直せるようにする。
     */
    void reset() {
        this.existenceReady = false;
        this.deletionPending = false;
        this.priorityCheck = false;
        this.keepPriorityInterval = false;
        this.historyChecks = 0;
        this.auditTime = 0;
        this.lastExistenceCheckTick = 0;
        this.integerCount = 0;
        this.stringCount = 0;
        for (int i = 0; i < ArraySize(this.stringValues); i++) {
            this.stringValues[i] = "";
        }
    }
};

#endif // MSTNG_DRAW_CHART_OBJECT_PROPERTIES_MQH
