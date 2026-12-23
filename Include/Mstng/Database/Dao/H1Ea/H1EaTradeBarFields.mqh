//+------------------------------------------------------------------+
//|                                           H1EaTradeBarFields.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DATABASE_DAO_H1EA_H1EATRADEBARFIELDS_MQH
#define MSTNG_DATABASE_DAO_H1EA_H1EATRADEBARFIELDS_MQH

#include <Mstng\Database\Entity\H1Ea\H1EaTradeEntity.mqh>
#include <Mstng\Database\Entity\H1Ea\H1EaTradeEventEntity.mqh>

/**
 * H1固有のバー時刻フィールドを共通DAOから直接読み書きする。
 */
class H1EaTradeBarFields {
public:
    /**
     * 最後にトレイルを評価したバー時刻を返す。
     */
    static long getLastTrailEvaluatedBarTime(const H1EaTradeEntity &fromEntity) {
        return fromEntity.lastTrailEvaluatedH1BarTime;
    }

    /**
     * 最後にトレイルを評価したバー時刻を既存の保存項目に読み込む。
     */
    static bool readLastTrailEvaluatedBarTime(const int fromRequest, const int fromColumn, H1EaTradeEntity &fromEntity) {
        return DatabaseColumnLong(fromRequest, fromColumn, fromEntity.lastTrailEvaluatedH1BarTime);
    }

    /**
     * SL変更待ちのバー時刻を返す。
     */
    static long getPendingStopLossBarTime(const H1EaTradeEntity &fromEntity) {
        return fromEntity.pendingStopLossH1BarTime;
    }

    /**
     * SL変更待ちのバー時刻を既存の保存項目に読み込む。
     */
    static bool readPendingStopLossBarTime(const int fromRequest, const int fromColumn, H1EaTradeEntity &fromEntity) {
        return DatabaseColumnLong(fromRequest, fromColumn, fromEntity.pendingStopLossH1BarTime);
    }

    /**
     * 最後にトレイルを適用したバー時刻を返す。
     */
    static long getLastAppliedTrailBarTime(const H1EaTradeEntity &fromEntity) {
        return fromEntity.lastAppliedTrailH1BarTime;
    }

    /**
     * 最後にトレイルを適用したバー時刻を既存の保存項目に読み込む。
     */
    static bool readLastAppliedTrailBarTime(const int fromRequest, const int fromColumn, H1EaTradeEntity &fromEntity) {
        return DatabaseColumnLong(fromRequest, fromColumn, fromEntity.lastAppliedTrailH1BarTime);
    }

    /**
     * イベントの対象バー時刻を返す。
     */
    static long getBarTime(const H1EaTradeEventEntity &fromEntity) {
        return fromEntity.h1BarTime;
    }

    /**
     * イベントの対象バー時刻を既存の保存項目に読み込む。
     */
    static bool readBarTime(const int fromRequest, const int fromColumn, H1EaTradeEventEntity &fromEntity) {
        return DatabaseColumnLong(fromRequest, fromColumn, fromEntity.h1BarTime);
    }
};

#endif
