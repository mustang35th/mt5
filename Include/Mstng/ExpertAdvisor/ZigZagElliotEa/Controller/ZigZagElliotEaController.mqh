//+------------------------------------------------------------------+
//|                                     ZigZagElliotEaController.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZIG_ZAG_ELLIOT_EA_CONTROLLER_MQH
#define MSTNG_ZIG_ZAG_ELLIOT_EA_CONTROLLER_MQH

#include <Mstng\ExpertAdvisor\ZigZagElliotEa\ZigZagElliotEaConfig.mqh>
#include <MstngEaCommon\Runtime\EaSymbolRegistry.mqh>

/**
 * 統合EAの起動・通知・終了契約。時間足別のControllerはこの契約の内側で所有する。
 */
class IZigZagElliotEaController {
public:
    /**
     * Factoryが返した派生インスタンスを安全に解放する。
     */
    virtual ~IZigZagElliotEaController() {}

    /**
     * 管理専用の場合は子のTimerと新規判定を開始しない。
     */
    virtual bool initialize(const string fromSymbol, const ZigZagElliotEaConfig &fromConfig,
            const bool fromProtectionOnly, EaSymbolRegistry *fromRegistry = NULL) = 0;

    /**
     * Tickを処理する。
     */
    virtual void onTick() = 0;

    /**
     * 通常の巡回または旧時間足の保護を実行する。
     */
    virtual void onTimer() = 0;

    /**
     * 選択した時間足の新規エントリーだけを保留する。
     */
    virtual void suspend(const string fromSymbol, const bool fromBlocked) = 0;

    /**
     * 旧時間足の保護と監査が終了したかの判定に使う。
     */
    virtual bool hasManagedWork() = 0;

    /**
     * 約定・SL通知を引き渡す。
     */
    virtual void onTradeTransaction(const MqlTradeTransaction &fromTransaction,
            const MqlTradeRequest &fromRequest, const MqlTradeResult &fromResult) = 0;

    /**
     * 保存して資源を解放する。時間足変更を理由に決済しない。
     */
    virtual void shutdown(const int fromReason) = 0;
};

#endif // MSTNG_ZIG_ZAG_ELLIOT_EA_CONTROLLER_MQH
