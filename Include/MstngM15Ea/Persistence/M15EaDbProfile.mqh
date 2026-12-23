//+------------------------------------------------------------------+
//|                                               M15EaDbProfile.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNGM15EA_PERSISTENCE_DBPROFILE_MQH
#define MSTNGM15EA_PERSISTENCE_DBPROFILE_MQH

/**
 * M15専用DBの固定識別子とSQLで使う時間足の数値。入力値やチャートの周期に依存しない。
 */
class M15EaDbProfile {
public:
    /**
     * Runテーブルを返す。
     */
    static string runs() { return "m15_ea_runs"; }

    /**
     * 判定テーブルを返す。
     */
    static string decisions() { return "m15_ea_decisions"; }

    /**
     * 取引テーブルを返す。
     */
    static string trades() { return "m15_ea_trades"; }

    /**
     * 取引イベントテーブルを返す。
     */
    static string tradeEvents() { return "m15_ea_trade_events"; }

    /**
     * 取引とイベントの基準バー列の末尾を返す。
     */
    static string barTimeColumn() { return "bar_time"; }

    /**
     * 監査文字列とトレイル理由の時間足識別子を返す。
     */
    static string label() { return "M15"; }

    /**
     * Runに保存するENUM_TIMEFRAMESの値を返す。
     */
    static string timeFrameCode() { return "15"; }

    /**
     * 従来の分足用APIを維持する。
     */
    static string minutes() { return timeFrameCode(); }

    /**
     * 決済要求のバー時刻を復元する秒数を返す。
     */
    static string barSeconds() { return "900"; }
};

#endif
