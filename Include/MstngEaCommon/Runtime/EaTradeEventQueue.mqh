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
        this.overflow = false;
    }

    /**
     * 保存待ちの有無を返す。
     */
    bool hasPending() const { return ArraySize(this.items) > 0; }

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
        int size = ArraySize(this.items);
        fromDuplicate = false;
        for (int i = 0; i < size; i++) {
            if (this.items[i].event.eventUid == fromEvent.eventUid) {
                fromDuplicate = true;
                return true;
            }
        }

        if (size >= 256 || ArrayResize(this.items, size + 1) != size + 1) {
            this.markOverflow();
            return false;
        }

        this.items[size].trade = fromTrade;
        this.items[size].event = fromEvent;

        return true;
    }

    /**
     * 先頭から保存し、確定したIDを対応する後続イベントへ引き継ぐ。
     */
    bool flush(IEaTradeStore *fromStore, const long fromRunId, EaTradeState &fromTrade) {
        while (ArraySize(this.items) > 0) {
            if (!fromStore.saveTradeEvent(fromRunId, this.items[0].trade,
                    this.items[0].event, false, true)) {
                return false;
            }

            if (fromTrade.id == 0 && fromTrade.contextKey == this.items[0].trade.contextKey) {
                fromTrade.id = this.items[0].trade.id;
            }
            int queueSize = ArraySize(this.items);
            for (int i = 1; i < queueSize; i++) {
                if (this.items[i].trade.id == 0
                        && this.items[i].trade.contextKey == this.items[0].trade.contextKey
                        && this.items[i].trade.positionIdentifier != ""
                        && this.items[i].trade.positionIdentifier == this.items[0].trade.positionIdentifier) {
                    this.items[i].trade.id = this.items[0].trade.id;
                    this.items[i].event.tradeId = this.items[0].trade.id;
                }
            }

            for (int i = 1; i < queueSize; i++) {
                this.items[i - 1] = this.items[i];
            }

            ArrayResize(this.items, queueSize - 1);
        }

        return true;
    }

    /**
     * 同じ操作の最初の変更要求を半tickの許容幅で照合する。
     */
    bool matchesStopLoss(const string fromActionUid, const double fromStopLoss, const double fromTickSize) const {
        for (int i = 0; i < ArraySize(this.items); i++) {
            if (this.items[i].event.actionUid == fromActionUid
                    && this.items[i].event.eventType == "SL_MODIFY_REQUEST") {
                return MathAbs(this.items[i].event.stopLoss - fromStopLoss) <= fromTickSize * 0.5;
            }
        }

        return false;
    }

    /**
     * 該当する最新の決済要求を探す。
     */
    bool findExit(const long fromTradeId, const string fromActionUid, EaTradeEvent &fromEvent) const {
        for (int i = ArraySize(this.items) - 1; i >= 0; i--) {
            if (this.items[i].trade.id == fromTradeId && this.items[i].event.eventType == "EXIT_REQUEST"
                    && (fromActionUid == "" || this.items[i].event.actionUid == fromActionUid)) {
                fromEvent = this.items[i].event;
                return true;
            }
        }

        return false;
    }

private:
    /** 保存待ちの状態とイベント。 */
    EaTradeSaveItem items[];

    /** 上限超過または確保失敗で欠落した記録。 */
    bool overflow;
};

#endif
