//+------------------------------------------------------------------+
//|                                    ElliotAnalysisResultStore.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ELLIOT_ANALYSIS_RESULT_STORE_MQH
#define MSTNG_ELLIOT_ANALYSIS_RESULT_STORE_MQH

#include <Mstng\Common\MarketContext.mqh>
#include <Mstng\Elliot\ElliotAll.mqh>

/**
 * 通常版の分析領域と、画面変更中に退避する直前の成功結果を所有する。
 * オシレーターのハンドルは借用し、呼出元によるプール解放の前に結果を破棄する。
 */
class ElliotAnalysisResultStore {
public:
    /**
     * 分析領域と退避先を空で初期化する。
     */
    ElliotAnalysisResultStore() {
        this.elliotAll = NULL;
        this.heldChartResult = NULL;
    }

    /**
     * 明示解放されていない結果も破棄する。
     */
    ~ElliotAnalysisResultStore() {
        this.clear();
    }

    /**
     * 初回だけ分析領域を作成し、再利用時は前回の分析結果を消去する。
     */
    ElliotAll *prepareElliotAll(MarketContext &fromMarketContext) {
        if (this.elliotAll == NULL) {
            this.elliotAll = new ElliotAll(fromMarketContext);
        } else {
            this.elliotAll.resetForAnalysis();
        }

        return this.elliotAll;
    }

    /**
     * 現在の分析結果を非所有参照で返す。退避中で未分析の場合はNULL。
     */
    ElliotAll *getElliotAll() const {
        return this.elliotAll;
    }

    /**
     * 分析に失敗しても表示範囲を更新できる直前の成功結果がある場合true。
     */
    bool canHoldChartResult() {
        return this.heldChartResult == NULL && this.elliotAll != NULL && this.elliotAll.isAnalysisSucceeded;
    }

    /**
     * 画面変更と分析が重なった回だけ、再分析による初期化から直前の成功結果を保護する。
     */
    void holdChartResult() {
        if (this.canHoldChartResult()) {
            this.heldChartResult = this.elliotAll;
            this.elliotAll = NULL;
        }
    }

    /**
     * 新しい描画が済めば旧結果を解放し、未描画なら失敗した分析を破棄して旧結果に戻す。
     */
    void finishChartResult(const bool fromDrawn) {
        if (this.heldChartResult == NULL) {
            return;
        }

        if (fromDrawn) {
            delete this.heldChartResult;
        } else {
            if (this.elliotAll != NULL) {
                delete this.elliotAll;
            }

            this.elliotAll = this.heldChartResult;
        }

        this.heldChartResult = NULL;
    }

    /**
     * 退避中の結果と現在の結果を両方解放する。繰り返し呼出し可能。
     */
    void clear() {
        this.finishChartResult(true);
        if (this.elliotAll != NULL) {
            delete this.elliotAll;
            this.elliotAll = NULL;
        }
    }

private:
    /** 最新のElliott分析結果。 */
    ElliotAll *elliotAll;

    /** 画面変更を保留した分析中だけ所有する直前の成功結果。 */
    ElliotAll *heldChartResult;
};

#endif // MSTNG_ELLIOT_ANALYSIS_RESULT_STORE_MQH
