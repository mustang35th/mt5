//+------------------------------------------------------------------+
//|                                           H1EaAccountSampler.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNGH1EA_ANALYSIS_H1EAACCOUNTSAMPLER_MQH
#define MSTNGH1EA_ANALYSIS_H1EAACCOUNTSAMPLER_MQH

#include <MstngH1Ea\Analysis\H1EaPositionIdentity.mqh>
#include <MstngH1Ea\Runtime\H1EaTextUtil.mqh>

/**
 * テスター口座の一回分の計測値と注文・保有の変化を取得する。
 */
class H1EaAccountSampler {
public:
    /** 保有数。 */
    int positions;

    /** 注文数。 */
    int pendingOrders;

    /** 対象外の保有数。 */
    int foreignPositions;

    /** 対象外の注文数。 */
    int foreignOrders;

    /** 含み損益。 */
    double openProfit;

    /** 残高。 */
    double balance;

    /** 有効証拠金。 */
    double equity;

    /** 必要証拠金。 */
    double margin;

    /** 余剰証拠金。 */
    double freeMargin;

    /** 証拠金維持率。 */
    double marginLevel;

    /** 比較用のID・数量一覧。 */
    string state;

    /**
     * 未取得値のEMPTY_VALUEを、有効な0や有限の測定値と区別する。
     */
    static bool isMeasurementValid(const double fromValue) {
        return MathIsValidNumber(fromValue) && fromValue != EMPTY_VALUE;
    }

    /**
     * 全項目が有効なら空文字を、取得できない場合は障害理由を返す。
     */
    string collect(const H1EaPositionIdentity &fromIdentity) {
        string identities[];
        this.positions = 0;
        this.pendingOrders = 0;
        this.foreignPositions = 0;
        this.foreignOrders = 0;
        this.openProfit = 0.0;
        ResetLastError();
        int positionTotal = PositionsTotal();
        for (int i = 0; i < positionTotal; i++) {
            ulong ticket = PositionGetTicket(i);
            if (ticket == 0) {
                return "RESULT_POSITION_READ_FAILED";
            }

            string symbol = PositionGetString(POSITION_SYMBOL);
            ulong magic = (ulong)PositionGetInteger(POSITION_MAGIC);
            ulong identifier = (ulong)PositionGetInteger(POSITION_IDENTIFIER);
            double volume = PositionGetDouble(POSITION_VOLUME);
            double profit = PositionGetDouble(POSITION_PROFIT) + PositionGetDouble(POSITION_SWAP);
            if (!isMeasurementValid(volume) || !isMeasurementValid(profit) || volume <= 0.0) {
                return "RESULT_POSITION_VALUE_INVALID";
            }

            if (!this.addIdentity(identities, "P:" + H1EaTextUtil::ticket(identifier) + ":"
                    + H1EaTextUtil::ticket(ticket) + ":" + DoubleToString(volume, 8))) {
                return "RESULT_SAMPLE_ALLOCATION_FAILED";
            }

            if (fromIdentity.owns(symbol, magic)) {
                this.positions++;
                this.openProfit += profit;
            } else {
                this.foreignPositions++;
            }
        }

        int orderTotal = OrdersTotal();
        for (int i = 0; i < orderTotal; i++) {
            ulong ticket = OrderGetTicket(i);
            if (ticket == 0) {
                return "RESULT_ORDER_READ_FAILED";
            }

            string symbol = OrderGetString(ORDER_SYMBOL);
            ulong magic = (ulong)OrderGetInteger(ORDER_MAGIC);
            double volume = OrderGetDouble(ORDER_VOLUME_CURRENT);
            if (!isMeasurementValid(volume) || volume < 0.0) {
                return "RESULT_ORDER_VALUE_INVALID";
            }

            if (!this.addIdentity(identities, "O:" + H1EaTextUtil::ticket(ticket) + ":" + DoubleToString(volume, 8))) {
                return "RESULT_SAMPLE_ALLOCATION_FAILED";
            }

            if (fromIdentity.owns(symbol, magic)) {
                this.pendingOrders++;
            } else {
                this.foreignOrders++;
            }
        }

        this.balance = AccountInfoDouble(ACCOUNT_BALANCE);
        this.equity = AccountInfoDouble(ACCOUNT_EQUITY);
        this.margin = AccountInfoDouble(ACCOUNT_MARGIN);
        this.freeMargin = AccountInfoDouble(ACCOUNT_MARGIN_FREE);
        this.marginLevel = AccountInfoDouble(ACCOUNT_MARGIN_LEVEL);
        if (GetLastError() != 0 || !isMeasurementValid(this.balance) || !isMeasurementValid(this.equity)
                || !isMeasurementValid(this.margin) || !isMeasurementValid(this.freeMargin)
                || !isMeasurementValid(this.marginLevel) || !isMeasurementValid(this.openProfit)
                || positionTotal != PositionsTotal() || orderTotal != OrdersTotal()) {
            return "RESULT_ACCOUNT_SAMPLE_INVALID";
        }

        this.state = this.joinIdentities(identities);

        return "";
    }

private:
    /**
     * 列挙順の変化で誤検出しないよう、IDと数量を文字順へ挿入する。
     */
    bool addIdentity(string &fromValues[], const string fromValue) {
        int size = ArraySize(fromValues);
        if (ArrayResize(fromValues, size + 1) != size + 1) {
            return false;
        }

        int index = size;
        while (index > 0 && StringCompare(fromValues[index - 1], fromValue) > 0) {
            fromValues[index] = fromValues[index - 1];
            index--;
        }

        fromValues[index] = fromValue;

        return true;
    }

    /**
     * 比較用の状態文字列を作成する。
     */
    string joinIdentities(const string &fromValues[]) {
        string result = "";
        for (int i = 0; i < ArraySize(fromValues); i++) {
            result += fromValues[i] + "|";
        }

        return result;
    }
};

#endif
