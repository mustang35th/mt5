//+------------------------------------------------------------------+
//|                                             EaTradeBarFields.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNGEACOMMON_PERSISTENCE_EATRADEBARFIELDS_MQH
#define MSTNGEACOMMON_PERSISTENCE_EATRADEBARFIELDS_MQH

#include <MstngEaCommon\Runtime\EaTradeEvent.mqh>
#include <MstngEaCommon\Runtime\EaTradeState.mqh>

/**
 * M5・M15共通のバー時刻フィールドを取引・取引イベントのDAOに接続する。
 */
class EaTradeBarFields {
public:
    /**
     * 最後にトレイルを評価したバー時刻を返す。
     */
    static long getLastTrailEvaluatedBarTime(const EaTradeState &fromEntity) {
        return fromEntity.lastTrailEvaluatedBarTime;
    }

    /**
     * 最後にトレイルを評価したバー時刻を既存の保存項目に読み込む。
     */
    static bool readLastTrailEvaluatedBarTime(const int fromRequest, const int fromColumn, EaTradeState &fromEntity) {
        return DatabaseColumnLong(fromRequest, fromColumn, fromEntity.lastTrailEvaluatedBarTime);
    }

    /**
     * SL変更待ちのバー時刻を返す。
     */
    static long getPendingStopLossBarTime(const EaTradeState &fromEntity) {
        return fromEntity.pendingStopLossBarTime;
    }

    /**
     * SL変更待ちのバー時刻を既存の保存項目に読み込む。
     */
    static bool readPendingStopLossBarTime(const int fromRequest, const int fromColumn, EaTradeState &fromEntity) {
        return DatabaseColumnLong(fromRequest, fromColumn, fromEntity.pendingStopLossBarTime);
    }

    /**
     * 最後にトレイルを適用したバー時刻を返す。
     */
    static long getLastAppliedTrailBarTime(const EaTradeState &fromEntity) {
        return fromEntity.lastAppliedTrailBarTime;
    }

    /**
     * 最後にトレイルを適用したバー時刻を既存の保存項目に読み込む。
     */
    static bool readLastAppliedTrailBarTime(const int fromRequest, const int fromColumn, EaTradeState &fromEntity) {
        return DatabaseColumnLong(fromRequest, fromColumn, fromEntity.lastAppliedTrailBarTime);
    }

    /**
     * イベントの対象バー時刻を返す。
     */
    static long getBarTime(const EaTradeEvent &fromEntity) {
        return fromEntity.barTime;
    }

    /**
     * イベントの対象バー時刻を既存の保存項目に読み込む。
     */
    static bool readBarTime(const int fromRequest, const int fromColumn, EaTradeEvent &fromEntity) {
        return DatabaseColumnLong(fromRequest, fromColumn, fromEntity.barTime);
    }
};

#endif
