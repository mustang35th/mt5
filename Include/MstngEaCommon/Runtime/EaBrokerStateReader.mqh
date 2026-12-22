//+------------------------------------------------------------------+
//|                                          EaBrokerStateReader.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNGEACOMMON_RUNTIME_EABROKERSTATEREADER_MQH
#define MSTNGEACOMMON_RUNTIME_EABROKERSTATEREADER_MQH

#include <MstngEa\Domain\PositionSnapshot.mqh>
#include <MstngEaCommon\Runtime\EaTextUtil.mqh>
#include <MstngEaCommon\Runtime\EaTradeState.mqh>

/**
 * 気配・ポジション・注文を照合する。読取不能時は注文なしと誤認しない。
 */
class EaBrokerStateReader {
public:
    /**
     * 同じ取引範囲で参照する銘柄・マジックと決済コメントの接頭辞を設定する。
     */
    void initialize(const string fromSymbol, const ulong fromMagic, const string fromClosePrefix) {
        this.symbolName = fromSymbol;
        this.magicNumber = fromMagic;
        this.closePrefix = fromClosePrefix;
    }

    /**
     * Bid/Ask未取得をゼロ価格と混同しない。
     */
    bool readTick(const bool fromRequireQuote, const ENUM_TIMEFRAMES fromPeriod, MqlTick &fromTick) {
        if (!SymbolInfoTick(this.symbolName, fromTick) || fromTick.bid <= 0.0
                || fromTick.ask < fromTick.bid || !MathIsValidNumber(fromTick.bid) || !MathIsValidNumber(fromTick.ask)) {
            return false;
        }

        if (fromRequireQuote) {
            datetime barTime = iTime(this.symbolName, fromPeriod, 0);
            if (fromTick.time_msc <= 0 || fromTick.time_msc > (long)TimeCurrent() * 1000 + 999
                    || (barTime > 0 && fromTick.time_msc < (long)barTime * 1000)) {
                return false;
            }
        }

        return true;
    }

    /**
     * hedging口座の自EAポジションを一意に選ぶ。
     */
    bool readPosition(const bool fromActive, const string fromIdentifier,
            PositionSnapshot &fromPosition, int &fromCount) {
        fromPosition.hasPosition = false;
        fromCount = 0;

        for (int i = 0; i < PositionsTotal(); i++) {
            ulong ticket = PositionGetTicket(i);
            if (ticket == 0) {
                return false;
            }

            if (PositionGetString(POSITION_SYMBOL) != this.symbolName) {
                continue;
            }
            ulong identifier = (ulong)PositionGetInteger(POSITION_IDENTIFIER);
            if ((ulong)PositionGetInteger(POSITION_MAGIC) != this.magicNumber
                    && (!fromActive || EaTextUtil::ticket(identifier) != fromIdentifier)) {
                continue;
            }

            fromCount++;
            double actualStopLoss = 0.0;
            if (!PositionGetDouble(POSITION_SL, actualStopLoss) || !MathIsValidNumber(actualStopLoss)) {
                return false;
            }

            fromPosition.hasPosition = true;
            fromPosition.ticket = ticket;
            fromPosition.identifier = identifier;
            fromPosition.isBuy = PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY;
            fromPosition.volume = PositionGetDouble(POSITION_VOLUME);
            fromPosition.openPrice = PositionGetDouble(POSITION_PRICE_OPEN);
            fromPosition.openTimeMilliseconds = PositionGetInteger(POSITION_TIME_MSC);
            fromPosition.stopLoss = actualStopLoss;
            if (identifier == 0 || fromPosition.volume <= 0.0 || fromPosition.openPrice <= 0.0) {
                return false;
            }
        }

        return true;
    }

    /**
     * 自EAの未完了注文があれば新規を禁止する。
     */
    bool hasOwnOrders() {
        for (int i = 0; i < OrdersTotal(); i++) {
            if (OrderGetTicket(i) == 0) {
                return true;
            }

            if (OrderGetString(ORDER_SYMBOL) == this.symbolName
                    && (ulong)OrderGetInteger(ORDER_MAGIC) == this.magicNumber) {
                return true;
            }
        }

        return false;
    }

    /**
     * broker対応fillingを選び、market executionでRETURNを使わない。
     */
    ENUM_ORDER_TYPE_FILLING fillingType() {
        long filling = SymbolInfoInteger(this.symbolName, SYMBOL_FILLING_MODE);
        if ((filling & SYMBOL_FILLING_FOK) == SYMBOL_FILLING_FOK) {
            return ORDER_FILLING_FOK;
        }

        if ((filling & SYMBOL_FILLING_IOC) == SYMBOL_FILLING_IOC) {
            return ORDER_FILLING_IOC;
        }

        return ORDER_FILLING_RETURN;
    }

    /**
     * 元のEntry注文が有効か確認し残数量を取得する。
     */
    bool entryOrderIsActive(EaTradeState &fromTrade, const string fromComment, bool &fromReadFailed) {
        fromReadFailed = false;

        for (int i = 0; i < OrdersTotal(); i++) {
            ulong ticket = OrderGetTicket(i);
            if (ticket == 0) {
                fromReadFailed = true;
                return true;
            }

            if (OrderGetString(ORDER_SYMBOL) != this.symbolName
                    || (ulong)OrderGetInteger(ORDER_MAGIC) != this.magicNumber) {
                continue;
            }
            if (EaTextUtil::ticket(ticket) == fromTrade.entryOrderTicket
                    || OrderGetString(ORDER_COMMENT) == fromComment) {
                fromTrade.entryOrderTicket = EaTextUtil::ticket(ticket);
                fromTrade.remainingEntryVolume = OrderGetDouble(ORDER_VOLUME_CURRENT);
                return true;
            }
        }

        fromTrade.remainingEntryVolume = 0.0;

        return false;
    }

    /**
     * 同じPositionへの有効決済注文を確認する。
     */
    bool hasActiveCloseOrder(EaTradeState &fromTrade, const string fromExitUid) {
        for (int i = 0; i < OrdersTotal(); i++) {
            ulong ticket = OrderGetTicket(i);
            if (ticket == 0) {
                return true;
            }

            if (OrderGetString(ORDER_SYMBOL) != this.symbolName) {
                continue;
            }
            if (EaTextUtil::ticket((ulong)OrderGetInteger(ORDER_POSITION_ID)) == fromTrade.positionIdentifier
                    && EaTextUtil::ticket(ticket) != fromTrade.entryOrderTicket) {
                // 他の決済注文は待機対象だが、現在actionの終端証拠へ流用しない。
                if (fromExitUid != "" && (ulong)OrderGetInteger(ORDER_MAGIC) == this.magicNumber
                        && OrderGetString(ORDER_COMMENT) == this.closeComment(fromExitUid)) {
                    fromTrade.exitOrderTicket = EaTextUtil::ticket(ticket);
                }
                return true;
            }
        }

        return false;
    }

    /**
     * Runをまたいでも曖昧にならない短い決済コメント。
     */
    string closeComment(const string fromActionUid) {
        return this.closePrefix + StringSubstr(EaTextUtil::hash(fromActionUid), 0, 20);
    }

private:
    /** 対象銘柄。 */
    string symbolName;

    /** 対象マジック。 */
    ulong magicNumber;

    /** 決済コメントの接頭辞。 */
    string closePrefix;
};

#endif
