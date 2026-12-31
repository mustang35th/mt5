//+------------------------------------------------------------------+
//|                                      ElliotAnalysisResources.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ELLIOT_ANALYSIS_RESOURCES_MQH
#define MSTNG_ELLIOT_ANALYSIS_RESOURCES_MQH

#include <Mstng\Constant\SymbolNameInfoAll.mqh>
#include <Mstng\Oscillator\OscillatorHandleManager.mqh>

/**
 * List・観測で使う通貨一覧とハンドルを所有する。
 * 各画面の終了順に従い、初期化に失敗した場合も明示的に解放する。
 */
class ElliotAnalysisResources {
public:
    /**
     * リソースを未生成の状態にする。
     */
    ElliotAnalysisResources() {
        this.symbolNameInfoAll = NULL;
        this.oscillatorHandleManager = NULL;
    }

    /**
     * 分析用の共有ハンドル管理を取得する。
     */
    OscillatorHandleManager *getHandleManager() {
        return this.oscillatorHandleManager;
    }

protected:
    /** 全対象シンボル一覧。 */
    SymbolNameInfoAll *symbolNameInfoAll;

    /** 対象シンボル別オシレーターハンドル管理。 */
    OscillatorHandleManager *oscillatorHandleManager;

    /**
     * 対象の絞り込み前に通貨一覧を準備する。
     */
    bool createSymbols() {
        this.symbolNameInfoAll = new SymbolNameInfoAll();
        if (this.symbolNameInfoAll == NULL) {
            return false;
        }

        this.symbolNameInfoAll.setAll();

        return true;
    }

    /**
     * 各画面の履歴準備後に、対象通貨の全時間足を設定する。
     */
    bool createHandles(const ENUM_TIMEFRAMES fromTimeFrame) {
        this.oscillatorHandleManager = new OscillatorHandleManager(fromTimeFrame);
        if (this.oscillatorHandleManager == NULL
                || !this.oscillatorHandleManager.setSymbolNameInfoAll(this.symbolNameInfoAll)) {
            return false;
        }

        this.oscillatorHandleManager.setTimeframesFromMn1ToAll();

        return true;
    }

    /**
     * 通貨一覧を参照するハンドルを先に解放する。
     */
    void releaseAnalysisResources() {
        if (this.oscillatorHandleManager != NULL) {
            delete this.oscillatorHandleManager;
            this.oscillatorHandleManager = NULL;
        }

        if (this.symbolNameInfoAll != NULL) {
            delete this.symbolNameInfoAll;
            this.symbolNameInfoAll = NULL;
        }
    }
};

#endif // MSTNG_ELLIOT_ANALYSIS_RESOURCES_MQH
