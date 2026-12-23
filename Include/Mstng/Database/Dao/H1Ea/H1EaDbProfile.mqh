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
};

#endif
