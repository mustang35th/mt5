//+------------------------------------------------------------------+
//|                                        ZigZagElliotQueryRows.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ANALYSIS_ZIGZAG_ELLIOT_QUERY_ROWS_MQH
#define MSTNG_ANALYSIS_ZIGZAG_ELLIOT_QUERY_ROWS_MQH

#include <Mstng\Database\Core\SqliteQueryRows.mqh>

/**
 * 分析用検索の既存インターフェース。行の取得・配列管理・解放はDB共通処理を使う。
 */
class ZigZagElliotQueryRows : public SqliteQueryRows {
};

#endif // MSTNG_ANALYSIS_ZIGZAG_ELLIOT_QUERY_ROWS_MQH
