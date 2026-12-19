//+------------------------------------------------------------------+
//|                                    ZigZagElliotListResources.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZZE_ZIG_ZAG_ELLIOT_LIST_RESOURCES_MQH
#define MSTNG_ZZE_ZIG_ZAG_ELLIOT_LIST_RESOURCES_MQH

#include <Mstng\Constant\SymbolNameInfoAll.mqh>
#include <Mstng\Indicator\ZigZagElliot\Analysis\ElliotTargetSymbolResolver.mqh>
#include <Mstng\Indicator\ZigZagElliot\List\ZigZagElliotListHistory.mqh>
#include <Mstng\Log\Logger.mqh>
#include <Mstng\Oscillator\OscillatorHandleManager.mqh>

/**
 * Listの対象通貨一覧と分析ハンドルを所有し、生成と解放の順序を管理する。
 */
class ZigZagElliotListResources {
public:
    /**
     * 銘柄とハンドルを未生成の状態にする。
     */
    ZigZagElliotListResources() {
        this.symbolNameInfoAll = NULL;
        this.oscillatorHandleManager = NULL;
    }

    /**
     * アラート収集時だけ全28通貨を解決し、履歴準備後にハンドルを生成する。
     * 失敗時の解放は呼出元の終了処理で行う。
     */
    bool initialize(
        const ENUM_TIMEFRAMES fromTimeFrame,
        const bool fromResolveTargets,
        ZigZagElliotListHistory &fromHistory,
        Logger &fromLogger
    ) {
        this.symbolNameInfoAll = new SymbolNameInfoAll();

        if (this.symbolNameInfoAll == NULL) {
            fromLogger.error(__FUNCTION__, "failed to create symbol list");

            return false;
        }

        this.symbolNameInfoAll.setAll();

        if (fromResolveTargets
                && !ElliotTargetSymbolResolver::resolveTargetSymbols(this.symbolNameInfoAll, fromLogger)) {
            fromLogger.error(
                __FUNCTION__,
                "failed to resolve all-symbol alert targets"
            );

            return false;
        }

        if (this.getTargetSymbolCount() == 0) {
            fromLogger.error(__FUNCTION__, "target symbol list is empty");

            return false;
        }

        fromHistory.warmUpTargetSymbols(this.symbolNameInfoAll, fromLogger);

        this.oscillatorHandleManager =
            new OscillatorHandleManager(fromTimeFrame);

        if (this.oscillatorHandleManager == NULL) {
            fromLogger.error(__FUNCTION__, "failed to create handle manager");

            return false;
        }

        if (!this.oscillatorHandleManager.setSymbolNameInfoAll(
            this.symbolNameInfoAll
        )) {
            fromLogger.error(__FUNCTION__, "failed to configure handle pools");

            return false;
        }

        this.oscillatorHandleManager.setTimeframesFromMn1ToAll();

        return true;
    }

    /**
     * 履歴準備・一覧分析・アラートで共有する通貨一覧を返す。
     */
    SymbolNameInfoAll *getSymbols() {
        return this.symbolNameInfoAll;
    }

    /**
     * 分析に使用するハンドル管理を返す。
     */
    OscillatorHandleManager *getHandleManager() {
        return this.oscillatorHandleManager;
    }

    /**
     * ハンドルを解放した後に通貨一覧を破棄する。
     */
    void destroy() {
        if (this.oscillatorHandleManager != NULL) {
            delete this.oscillatorHandleManager;
            this.oscillatorHandleManager = NULL;
        }

        if (this.symbolNameInfoAll != NULL) {
            delete this.symbolNameInfoAll;
            this.symbolNameInfoAll = NULL;
        }
    }

private:
    /** 全対象シンボル一覧。 */
    SymbolNameInfoAll *symbolNameInfoAll;

    /** 対象シンボル別オシレーターハンドル管理。 */
    OscillatorHandleManager *oscillatorHandleManager;

    /**
     * 対象シンボル数を取得する。
     *
     * @return isTargetがtrueのシンボル数
     */
    int getTargetSymbolCount() {
        if (this.symbolNameInfoAll == NULL) {
            return 0;
        }

        int count = 0;
        int total = this.symbolNameInfoAll.size();

        for (int i = 0; i < total; i++) {
            SymbolNameInfo *info = this.symbolNameInfoAll.getSymbolNameInfo(i);

            if (info != NULL && info.isTarget) {
                count++;
            }
        }

        return count;
    }
};

#endif // MSTNG_ZZE_ZIG_ZAG_ELLIOT_LIST_RESOURCES_MQH
