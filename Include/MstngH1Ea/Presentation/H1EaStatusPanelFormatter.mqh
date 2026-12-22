//+------------------------------------------------------------------+
//|                                     H1EaStatusPanelFormatter.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNGH1EA_PRESENTATION_H1EASTATUSPANELFORMATTER_MQH
#define MSTNGH1EA_PRESENTATION_H1EASTATUSPANELFORMATTER_MQH

#include <MstngH1Ea\Runtime\H1EaMonitorState.mqh>

/**
 * H1の状態・取引・評価損益を表示用の文字列と色へ変換する。
 */
class H1EaStatusPanelFormatter {
public:
    /**
     * 銘柄の売買方向に応じた色を返す。
     */
    color tradeColor(const H1EaMonitorSymbolState &fromState) {
        color result = clrSilver;
        if (fromState.activeTrade && fromState.tradeSide == "BUY") {
            result = clrDeepSkyBlue;
        } else if (fromState.activeTrade && fromState.tradeSide == "SELL") {
            result = clrLightCoral;
        }

        return result;
    }

    /**
     * 銘柄の準備状態に応じた色を返す。
     */
    color statusColor(const H1EaMonitorSymbolState &fromState) {
        color result = clrLightSkyBlue;
        if (fromState.category == "STOPPED") {
            result = clrTomato;
        } else if (fromState.category == "PREPARING") {
            result = clrGold;
        }

        return result;
    }

    /**
     * 口座通貨の桁数に丸め、符号と3桁区切りを付ける。丸めたゼロに符号を付けない。
     */
    string formatFloatingProfit(const double fromProfit, const bool fromKnown, const int fromDigits) {
        if (!fromKnown || !MathIsValidNumber(fromProfit)) {
            return "取得待ち";
        }

        int digits = MathMax(0, MathMin(16, fromDigits));
        double rounded = StringToDouble(DoubleToString(fromProfit, digits));
        string text = DoubleToString(MathAbs(rounded), digits);
        int integerEnd = StringFind(text, ".");
        if (integerEnd < 0) {
            integerEnd = StringLen(text);
        }
        for (int i = integerEnd - 3; i > 0; i -= 3) {
            text = StringSubstr(text, 0, i) + "," + StringSubstr(text, i);
        }

        if (rounded > 0.0) {
            return "+" + text;
        }

        if (rounded < 0.0) {
            return "-" + text;
        }

        return text;
    }

    /**
     * 表示桁へ丸めた評価損益の正負で色分けする。未取得とゼロは灰色にする。
     */
    color floatingProfitColor(const double fromProfit, const bool fromKnown, const int fromDigits) {
        if (!fromKnown || !MathIsValidNumber(fromProfit)) {
            return clrSilver;
        }

        double rounded = StringToDouble(DoubleToString(fromProfit, MathMax(0, MathMin(16, fromDigits))));
        if (rounded > 0.0) {
            return clrDeepSkyBlue;
        }

        if (rounded < 0.0) {
            return clrLightCoral;
        }

        return clrSilver;
    }

    /**
     * 金額・保有数と同じ読取スナップショットの単位・確認時刻・集計定義を表示する。
     */
    string floatingProfitTooltip(const double fromProfit, const bool fromKnown, const int fromCount,
            const string fromCurrency, const int fromDigits, const datetime fromTime) {
        string countText = "取得待ち";
        if (fromKnown) {
            countText = IntegerToString(fromCount);
        }
        string timeText = "未確認";
        if (fromTime > 0) {
            timeText = TimeToString(fromTime, TIME_DATE | TIME_SECONDS);
        }

        return "EA評価損益: " + this.formatFloatingProfit(fromProfit, fromKnown, fromDigits)
            + " " + fromCurrency + "\n保有: " + countText
            + "\n確認時刻(Server): " + timeText
            + "\nこのEAの対象通貨・Magicに一致するポジションだけを集計。"
            + "\nSWAPを含み、手数料を除きます。通常60秒ごとの確認値です。";
    }

    /**
     * 状態コードを短い日本語へ変換する。
     */
    string statusText(const string fromStatus) {
        if (fromStatus == "WATCH") { return "稼働"; }

        if (fromStatus == "WARMUP") { return "開始前"; }

        if (fromStatus == "WAIT_HISTORY") { return "履歴待ち"; }

        if (fromStatus == "WAIT_ANALYSIS") { return "分析待ち"; }

        if (fromStatus == "WAIT_BAR_DB") { return "判定復元"; }

        if (fromStatus == "WAIT_DB") { return "DB待ち"; }

        if (fromStatus == "SAVE_PENDING") { return "保存待ち"; }

        if (fromStatus == "LEASE_LOST") { return "Lease失効"; }

        if (fromStatus == "LOCK_LOST") { return "Lock喪失"; }

        if (fromStatus == "AUDIT_STATE_LOST") { return "監査欠落"; }

        if (fromStatus == "TIMER_WAIT") { return "Timer待ち"; }

        if (fromStatus == "RESOURCE_ERROR") { return "準備異常"; }

        return "停止";
    }

    /**
     * Tradeの最終確認状態を表示する。保有数へ読み替えない。
     */
    string tradeText(H1EaMonitorSymbolState &fromState) {
        if (!fromState.tradeKnown) { return "未取得"; }

        if (!fromState.activeTrade) { return "なし"; }

        string text = "復旧待ち";
        if (fromState.tradeStatus == "OPEN") { text = "保有"; }
        if (fromState.tradeStatus == "OPEN_PENDING") { text = "発注中"; }
        if (fromState.tradeStatus == "OPEN_PARTIAL") { text = "一部約定"; }
        if (fromState.tradeStatus == "CLOSE_PENDING") { text = "決済中"; }
        if (fromState.tradeStatus == "CLOSE_PARTIAL") { text = "一部決済"; }

        return fromState.tradeSide + " " + text;
    }

    /**
     * 行の詳細をツールチップへまとめる。
     */
    string buildTooltip(H1EaMonitorSymbolState &fromState) {
        string historyText = "WAIT";
        if (fromState.historyReady) {
            historyText = "OK";
        }
        string text = fromState.symbolName + "  " + fromState.status + "\n" + fromState.reason
            + "\n履歴準備: " + historyText
            + "\nRun: " + IntegerToString(fromState.runId)
            + "\nLease: " + TimeToString(fromState.leaseExpiresAt, TIME_DATE | TIME_SECONDS)
            + "\nTrade: " + fromState.tradeStatus + " " + fromState.tradeSide
            + "\nSL: " + DoubleToString(fromState.stopLoss, fromState.digits)
            + "\n保留SL: " + fromState.pendingStopLossKind + " " + DoubleToString(fromState.pendingStopLoss, fromState.digits)
            + "\n分析ms: " + this.milliseconds(fromState.lastAnalysisMicros) + " / 最大 " + this.milliseconds(fromState.maxAnalysisMicros);
        if (fromState.finalizedBar > 0) {
            text += "\n判定H1(Server): " + TimeToString(fromState.finalizedBar, TIME_DATE | TIME_MINUTES);
        }
        if (fromState.tradeError != "") {
            text += "\n取引エラー: " + fromState.tradeError;
        }

        return text;
    }

    /**
     * 実測microsecondsをmsで表示する。
     */
    string milliseconds(const ulong fromMicros) { return DoubleToString((double)fromMicros / 1000.0, 1); }
};

#endif
