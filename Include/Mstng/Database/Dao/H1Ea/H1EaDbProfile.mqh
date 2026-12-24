//+------------------------------------------------------------------+
//|                                                H1EaDbProfile.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DATABASE_DAO_H1EA_H1EADBPROFILE_MQH
#define MSTNG_DATABASE_DAO_H1EA_H1EADBPROFILE_MQH

/**
 * H1専用DBの固定識別子を返す。旧Runとの互換性を維持する。
 */
class H1EaDbProfile {
public:
    /**
     * Runテーブルを返す。
     */
    static string runs() { return "h1_ea_runs"; }

    /**
     * PERIOD_H1の保存値を返す。分数の60とは異なる。
     */
    static string timeFrameCode() { return "16385"; }

    /**
     * 取引の参照元となる判定テーブルを返す。
     */
    static string decisions() { return "h1_ea_decisions"; }

    /**
     * 取引テーブルを返す。
     */
    static string trades() { return "h1_ea_trades"; }

    /**
     * 取引イベントテーブルを返す。
     */
    static string tradeEvents() { return "h1_ea_trade_events"; }

    /**
     * 取引とイベントの基準バー列の末尾を返す。
     */
    static string barTimeColumn() { return "h1_bar_time"; }

    /**
     * トレイル理由の時間足識別子を返す。
     */
    static string label() { return "H1"; }

    /**
     * 決済要求のバー時刻を復元する秒数を返す。
     */
    static string barSeconds() { return "3600"; }
};

#endif
