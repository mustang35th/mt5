//+------------------------------------------------------------------+
//|                                               M5EaEventTimer.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNGM5EA_RUNTIME_EVENTTIMER_MQH
#define MSTNGM5EA_RUNTIME_EVENTTIMER_MQH

#include <MstngEaCommon\Runtime\EaEventTimer.mqh>
#include <MstngM5Ea\Runtime\M5EaOperationLogger.mqh>

/**
 * M5EAの運用ログを使って共通Timerの周期を切り替える。
 */
class M5EaEventTimer : public EaEventTimer {
public:
    /**
     * 通常1秒、高速ウォームアップ30秒へ切り替える。失敗後は最短5秒で再試行する。
     *
     * @param fromFastWarmup 高速ウォームアップを選択する場合true。
     * @param fromLogger 既存の通貨別運用ログ。
     * @param fromResetMaintenance 通常周期への設定試行時true。失敗時も保守待ちを解除する。
     * @return 指定周期のTimer設定に成功済みの場合true。
     */
    bool update(const bool fromFastWarmup, M5EaOperationLogger &fromLogger,
            bool &fromResetMaintenance) {
        return this.updatePeriod(fromFastWarmup, fromLogger, fromResetMaintenance,
            "M5EaController.updateEventTimer");
    }
};

#endif
