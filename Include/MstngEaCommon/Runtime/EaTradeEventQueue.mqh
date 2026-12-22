//+------------------------------------------------------------------+
//|                                            EaTradeEventQueue.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNGEACOMMON_RUNTIME_EATRADEEVENTQUEUE_MQH
#define MSTNGEACOMMON_RUNTIME_EATRADEEVENTQUEUE_MQH

#include <MstngEaCommon\Runtime\IEaTradeStore.mqh>

/**
 * 取引状態と監査Eventを同じ順序で再保存するメモリ項目。
 */
struct EaTradeSaveItem {
    /** Event時点の状態。 */
    EaTradeState trade;

    /** 一意ID確定済みEvent。 */
    EaTradeEvent event;
};

/**
 * 保存に失敗したイベントを発生順に保持する。ブローカーへの要求は再送しない。
 */
class EaTradeEventQueue {
public:
    /**
     * 欠落のない状態で開始する。
     */
    EaTradeEventQueue() {
        this.head = 0;
        this.count = 0;
        this.overflow = false;
    }

    /**
     * 保存待ちの有無を返す。
     */
    bool hasPending() const { return this.count > 0; }

    /**
     * イベントまたは約定の欠落があれば新規発注を抑止する。
     */
    bool hasOverflow() const { return this.overflow; }

    /**
     * 保存待ちが解消しても欠落の記録は残す。
     */
    void markOverflow() { this.overflow = true; }

    /**
     * 保存の再試行を禁止する所有権喪失理由を判定する。
     */
    static bool isOwnershipLost(const string fromFailure) {
        return fromFailure == "SNAPSHOT_OWNER_SUPERSEDED" || fromFailure == "RUN_SCOPE_OR_LEASE_LOST"
            || fromFailure == "LEASE_NOT_OWNED";
    }

    /**
     * 同じUIDの状態は上書きせず、最初の記録を残す。
     */
    bool enqueue(const EaTradeState &fromTrade, const EaTradeEvent &fromEvent, bool &fromDuplicate) {
        fromDuplicate = false;
        for (int i = 0; i < this.count; i++) {
            int index = this.slot(i);
            if (this.items[index].event.eventUid == fromEvent.eventUid) {
                fromDuplicate = true;
                return true;
            }
        }

        int tail = this.slot(this.count);
        if (this.count >= this.capacity()
                || (tail >= ArraySize(this.items) && ArrayResize(this.items, tail + 1, 16) != tail + 1)) {
            this.markOverflow();
            return false;
        }

        this.items[tail].trade = fromTrade;
        this.items[tail].event = fromEvent;
        this.count++;

        return true;
    }

    /**
     * 先頭から保存し、確定したIDを対応する後続イベントへ引き継ぐ。
     */
    bool flush(IEaTradeStore *fromStore, const long fromRunId, EaTradeState &fromTrade) {
        while (this.count > 0) {
            if (!fromStore.saveTradeEvent(fromRunId, this.items[this.head].trade,
                    this.items[this.head].event, false, true)) {
                return false;
            }

            if (fromTrade.id == 0 && fromTrade.contextKey == this.items[this.head].trade.contextKey) {
                fromTrade.id = this.items[this.head].trade.id;
            }

            for (int i = 1; i < this.count; i++) {
                int index = this.slot(i);
                if (this.items[index].trade.id == 0
                        && this.items[index].trade.contextKey == this.items[this.head].trade.contextKey
                        && this.items[index].trade.positionIdentifier != ""
                        && this.items[index].trade.positionIdentifier == this.items[this.head].trade.positionIdentifier) {
                    this.items[index].trade.id = this.items[this.head].trade.id;
                    this.items[index].event.tradeId = this.items[this.head].trade.id;
                }
            }

            this.head = this.slot(1);
            this.count--;
        }

        if (ArraySize(this.items) > 0) {
            this.head = 0;
            ArrayFree(this.items);
        }

        return true;
    }

    /**
     * 同じ操作の最初の変更要求を半tickの許容幅で照合する。
     */
    bool matchesStopLoss(const string fromActionUid, const double fromStopLoss, const double fromTickSize) const {
        for (int i = 0; i < this.count; i++) {
            int index = this.slot(i);
            if (this.items[index].event.actionUid == fromActionUid
                    && this.items[index].event.eventType == "SL_MODIFY_REQUEST") {
                return MathAbs(this.items[index].event.stopLoss - fromStopLoss) <= fromTickSize * 0.5;
            }
        }

        return false;
    }

    /**
     * 該当する最新の決済要求を探す。
     */
    bool findExit(const long fromTradeId, const string fromActionUid, EaTradeEvent &fromEvent) const {
        for (int i = this.count - 1; i >= 0; i--) {
            int index = this.slot(i);
            if (this.items[index].trade.id == fromTradeId && this.items[index].event.eventType == "EXIT_REQUEST"
                    && (fromActionUid == "" || this.items[index].event.actionUid == fromActionUid)) {
                fromEvent = this.items[index].event;
                return true;
            }
        }

        return false;
    }

private:
    /** 保存に成功した分だけ進める物理先頭位置。 */
    int head;

    /** 折り返し後も未保存の要素だけを数える。 */
    int count;

    /** 保存待ちの状態とイベント。必要な位置までだけ確保する。 */
    EaTradeSaveItem items[];

    /** 上限超過または確保失敗で欠落した記録。 */
    bool overflow;

    /**
     * 欠落検知に使用する従来の上限件数。
     */
    int capacity() const { return 256; }

    /**
     * 最古の未保存イベントからの相対位置を実配列の添字に変換する。
     */
    int slot(const int fromOffset) const {
        return (this.head + fromOffset) % this.capacity();
    }
};

#endif
