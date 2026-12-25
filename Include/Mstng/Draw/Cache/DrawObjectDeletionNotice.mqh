//+------------------------------------------------------------------+
//|                                     DrawObjectDeletionNotice.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DRAW_OBJECT_DELETION_NOTICE_MQH
#define MSTNG_DRAW_OBJECT_DELETION_NOTICE_MQH

/**
 * 波動とZigZag線の削除通知を各8件まで保持する。上限を超えた分も通常巡回で照合する。
 */
class DrawObjectDeletionNotice {
public:
    /**
     * 同名の通知はまとめ、満杯の場合は最も古い通知を通常巡回に委ねる。
     */
    void remember(const string fromName, const bool fromWave) {
        if (fromName == "") {
            return;
        }

        int start = this.first(fromWave);
        int end = start + ArraySize(this.names) / 2;
        for (int i = start; i < end; i++) {
            if (this.names[i] == fromName) {
                return;
            }

            if (this.names[i] == "") {
                this.names[i] = fromName;
                return;
            }
        }

        this.take(fromWave);
        this.names[end - 1] = fromName;
    }

    /**
     * 指定した種類の未確認通知が残っているかを返す。
     */
    bool pending(const bool fromWave) {
        return this.names[this.first(fromWave)] != "";
    }

    /**
     * 最も古い通知を取り出し、残りを次の確認に引き継ぐ。
     */
    string take(const bool fromWave) {
        int start = this.first(fromWave);
        int end = start + ArraySize(this.names) / 2;
        string name = this.names[start];
        for (int i = start; i < end - 1; i++) {
            this.names[i] = this.names[i + 1];
        }

        this.names[end - 1] = "";

        return name;
    }

private:
    /** 前半はZigZag線、後半は波動の通知。 */
    string names[16];

    /**
     * 種類別の開始位置を返す。
     */
    int first(const bool fromWave) {
        if (fromWave) {
            return ArraySize(this.names) / 2;
        }

        return 0;
    }
};

#endif // MSTNG_DRAW_OBJECT_DELETION_NOTICE_MQH
