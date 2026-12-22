//+------------------------------------------------------------------+
//|                                         H1EaResultDealWriter.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNGH1EA_ANALYSIS_H1EARESULTDEALWRITER_MQH
#define MSTNGH1EA_ANALYSIS_H1EARESULTDEALWRITER_MQH

#include <Mstng\Database\H1EaDatabaseContext.mqh>
#include <MstngH1Ea\Analysis\H1EaPositionIdentity.mqh>
#include <MstngH1Ea\Analysis\H1EaResultStatistics.mqh>
#include <MstngH1Ea\Runtime\H1EaTextUtil.mqh>

/**
 * 対象ポジションの全約定を件数照合し、完了フラグと同時に保存する。
 */
class H1EaResultDealWriter {
public:
    /**
     * 対象EAのPosition IDを先に特定して、部分約定・SL決済を含む全明細を保存する。
     * 一括保存とdeals_completeを同じtransactionで確定する。
     */
    static string saveDeals(const int fromHandle, const string fromSessionUid,
            const H1EaPositionIdentity &fromIdentity) {
        if (!HistorySelect(0, TimeCurrent())) {
            return "RESULT_HISTORY_SELECT_FAILED";
        }

        ulong positionIds[];
        ResetLastError();
        int total = HistoryDealsTotal();
        if (GetLastError() != 0 || total < 0) {
            return "RESULT_HISTORY_COUNT_FAILED";
        }

        for (int i = 0; i < total; i++) {
            ulong ticket = HistoryDealGetTicket(i);
            ResetLastError();
            string symbol = HistoryDealGetString(ticket, DEAL_SYMBOL);
            ulong magic = (ulong)HistoryDealGetInteger(ticket, DEAL_MAGIC);
            ulong identifier = (ulong)HistoryDealGetInteger(ticket, DEAL_POSITION_ID);
            if (ticket == 0 || GetLastError() != 0) {
                return "RESULT_HISTORY_SCOPE_FAILED";
            }

            if (fromIdentity.owns(symbol, magic) && !addPositionId(positionIds, identifier)) {
                return "RESULT_DEAL_ALLOCATION_FAILED";
            }
        }

        if (!H1EaSql::execute(fromHandle, "BEGIN IMMEDIATE")) {
            return "RESULT_DEALS_BEGIN_FAILED";
        }

        bool success = true;
        long savedDeals = 0;
        for (int i = 0; i < total; i++) {
            ulong ticket = HistoryDealGetTicket(i);
            ResetLastError();
            string symbol = HistoryDealGetString(ticket, DEAL_SYMBOL);
            ulong magic = (ulong)HistoryDealGetInteger(ticket, DEAL_MAGIC);
            ulong identifier = (ulong)HistoryDealGetInteger(ticket, DEAL_POSITION_ID);
            if (ticket == 0 || GetLastError() != 0) {
                success = false;
                break;
            }
            if (!fromIdentity.owns(symbol, magic) && !containsPositionId(positionIds, identifier)) {
                continue;
            }

            if (!saveDeal(fromHandle, fromSessionUid, ticket, identifier, symbol, magic)) {
                success = false;
                break;
            }
            savedDeals++;
        }

        long storedDeals = -1;
        ResetLastError();
        int finalTotal = HistoryDealsTotal();
        bool historyCountValid = GetLastError() == 0 && finalTotal == total;
        success = success && historyCountValid
            && H1EaSql::scalar(fromHandle, "SELECT COUNT(*) FROM h1_ea_deals WHERE session_uid="
                + H1EaSql::text(fromSessionUid), storedDeals) && storedDeals == savedDeals;
        if (success) {
            success = H1EaResultStatistics::updateSession(fromHandle, "UPDATE h1_ea_sessions SET deals_complete=1 WHERE session_uid="
                + H1EaSql::text(fromSessionUid));
        }

        if (success && H1EaSql::execute(fromHandle, "COMMIT")) {
            return "";
        }

        H1EaSql::execute(fromHandle, "ROLLBACK");

        return "RESULT_DEALS_SAVE_FAILED";
    }

private:
    /**
     * Position ID一覧への重複なし追加。符号なしIDを維持する。
     */
    static bool addPositionId(ulong &fromIds[], const ulong fromId) {
        if (fromId == 0 || containsPositionId(fromIds, fromId)) {
            return true;
        }

        int size = ArraySize(fromIds);
        if (ArrayResize(fromIds, size + 1) != size + 1) {
            return false;
        }

        fromIds[size] = fromId;

        return true;
    }

    /**
     * Magicが異なる決済でも、所有が確認済みのPosition IDなら同じ取引とする。
     */
    static bool containsPositionId(const ulong &fromIds[], const ulong fromId) {
        if (fromId == 0) {
            return false;
        }

        for (int i = 0; i < ArraySize(fromIds); i++) {
            if (fromIds[i] == fromId) {
                return true;
            }
        }

        return false;
    }

    /**
     * 約定の識別子をTEXT、金額・数量を実数として保存する。
     */
    static bool saveDeal(const int fromHandle, const string fromSessionUid,
            const ulong fromTicket, const ulong fromIdentifier,
            const string fromSymbol, const ulong fromMagic) {
        ResetLastError();
        long timeMsc = HistoryDealGetInteger(fromTicket, DEAL_TIME_MSC);
        long dealType = HistoryDealGetInteger(fromTicket, DEAL_TYPE);
        long entryType = HistoryDealGetInteger(fromTicket, DEAL_ENTRY);
        long reason = HistoryDealGetInteger(fromTicket, DEAL_REASON);
        double volume = HistoryDealGetDouble(fromTicket, DEAL_VOLUME);
        double price = HistoryDealGetDouble(fromTicket, DEAL_PRICE);
        double profit = HistoryDealGetDouble(fromTicket, DEAL_PROFIT);
        double commission = HistoryDealGetDouble(fromTicket, DEAL_COMMISSION);
        double swap = HistoryDealGetDouble(fromTicket, DEAL_SWAP);
        double fee = HistoryDealGetDouble(fromTicket, DEAL_FEE);
        if (GetLastError() != 0 || timeMsc <= 0 || !H1EaAccountSampler::isMeasurementValid(volume) || !H1EaAccountSampler::isMeasurementValid(price)
                || !H1EaAccountSampler::isMeasurementValid(profit) || !H1EaAccountSampler::isMeasurementValid(commission) || !H1EaAccountSampler::isMeasurementValid(swap)
                || !H1EaAccountSampler::isMeasurementValid(fee)) {
            return false;
        }

        string sql = "INSERT INTO h1_ea_deals(session_uid,ticket,time_msc,position_identifier,symbol,magic_number,"
            + "deal_type,entry_type,volume,price,profit,commission,swap,fee,reason) VALUES("
            + H1EaSql::text(fromSessionUid) + "," + H1EaSql::text(H1EaTextUtil::ticket(fromTicket)) + ","
            + IntegerToString(timeMsc) + "," + H1EaSql::text(H1EaTextUtil::ticket(fromIdentifier)) + ","
            + H1EaSql::text(fromSymbol) + "," + H1EaSql::text(H1EaTextUtil::ticket(fromMagic)) + ","
            + IntegerToString(dealType) + "," + IntegerToString(entryType) + ","
            + H1EaSql::real(volume) + "," + H1EaSql::real(price) + "," + H1EaSql::real(profit) + ","
            + H1EaSql::real(commission) + "," + H1EaSql::real(swap) + "," + H1EaSql::real(fee) + ","
            + IntegerToString(reason) + ")";

        return H1EaSql::execute(fromHandle, sql);
    }
};

#endif
