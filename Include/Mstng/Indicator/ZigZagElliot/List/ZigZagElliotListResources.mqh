//+------------------------------------------------------------------+
//|                                    ZigZagElliotListResources.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZZE_ZIG_ZAG_ELLIOT_LIST_RESOURCES_MQH
#define MSTNG_ZZE_ZIG_ZAG_ELLIOT_LIST_RESOURCES_MQH

#include <Mstng\Indicator\ZigZagElliot\Analysis\ElliotAnalysisResources.mqh>
#include <Mstng\Indicator\ZigZagElliot\Analysis\ElliotTargetSymbolResolver.mqh>
#include <Mstng\Indicator\ZigZagElliot\List\ZigZagElliotListHistory.mqh>
#include <Mstng\Log\Logger.mqh>

/**
 * Listの対象通貨一覧と分析ハンドルを所有し、生成と解放の順序を管理する。
 */
class ZigZagElliotListResources : public ElliotAnalysisResources {
public:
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
        if (!this.createSymbols()) {
            fromLogger.error(__FUNCTION__, "failed to create symbol list");

            return false;
        }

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

        if (!this.createHandles(fromTimeFrame)) {
            if (this.oscillatorHandleManager == NULL) {
                fromLogger.error(__FUNCTION__, "failed to create handle manager");
            } else {
                fromLogger.error(__FUNCTION__, "failed to configure handle pools");
            }

            return false;
        }

        return true;
    }

    /**
     * 履歴準備・一覧分析・アラートで共有する通貨一覧を返す。
     */
    SymbolNameInfoAll *getSymbols() {
        return this.symbolNameInfoAll;
    }

    /**
     * ハンドルを解放した後に通貨一覧を破棄する。
     */
    void destroy() {
        this.releaseAnalysisResources();
    }

private:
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
