//+------------------------------------------------------------------+
//|                                         H1EaTradeStateMapper.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNGH1EA_TRADE_H1EATRADESTATEMAPPER_MQH
#define MSTNGH1EA_TRADE_H1EATRADESTATEMAPPER_MQH

#include <Mstng\Database\Entity\H1Ea\H1EaTradeEntity.mqh>
#include <Mstng\Database\Entity\H1Ea\H1EaTradeEventEntity.mqh>
#include <MstngEaCommon\Runtime\EaTradeEvent.mqh>
#include <MstngEaCommon\Runtime\EaTradeState.mqh>

/**
 * H1保存形式と共通の取引状態・イベントを全項目で相互変換する。
 * 時間足を表す項目名だけを変え、未取得値と保存済み識別子を保持する。
 */
class H1EaTradeStateMapper {
public:
    /**
     * H1の取引状態を共通形式へ変換する。
     */
    static void toCommon(const H1EaTradeEntity &fromSource, EaTradeState &fromTarget) {
        copyTradeStateFields(fromSource, fromTarget);
        fromTarget.lastTrailEvaluatedBarTime = fromSource.lastTrailEvaluatedH1BarTime;
        fromTarget.pendingStopLossBarTime = fromSource.pendingStopLossH1BarTime;
        fromTarget.lastAppliedTrailBarTime = fromSource.lastAppliedTrailH1BarTime;
    }

    /**
     * 共通の取引状態を既存H1保存形式へ変換する。
     */
    static void toH1(const EaTradeState &fromSource, H1EaTradeEntity &fromTarget) {
        copyTradeStateFields(fromSource, fromTarget);
        fromTarget.lastTrailEvaluatedH1BarTime = fromSource.lastTrailEvaluatedBarTime;
        fromTarget.pendingStopLossH1BarTime = fromSource.pendingStopLossBarTime;
        fromTarget.lastAppliedTrailH1BarTime = fromSource.lastAppliedTrailBarTime;
    }

    /**
     * H1の取引イベントを共通形式へ変換する。
     */
    static void toCommon(const H1EaTradeEventEntity &fromSource, EaTradeEvent &fromTarget) {
        copyTradeEventFields(fromSource, fromTarget);
        fromTarget.barTime = fromSource.h1BarTime;
    }

    /**
     * 共通の取引イベントを既存H1保存形式へ変換する。
     */
    static void toH1(const EaTradeEvent &fromSource, H1EaTradeEventEntity &fromTarget) {
        copyTradeEventFields(fromSource, fromTarget);
        fromTarget.h1BarTime = fromSource.barTime;
    }


private:
    /**
     * 取引状態の共通部分だけを基底型同士でコピーする。
     */
    static void copyTradeStateFields(const EaTradeStateFields &fromSource, EaTradeStateFields &fromTarget) {
        fromTarget = fromSource;
    }

    /**
     * 取引イベントの共通部分だけを基底型同士でコピーする。
     */
    static void copyTradeEventFields(const EaTradeEventFields &fromSource, EaTradeEventFields &fromTarget) {
        fromTarget = fromSource;
    }
};

#endif
