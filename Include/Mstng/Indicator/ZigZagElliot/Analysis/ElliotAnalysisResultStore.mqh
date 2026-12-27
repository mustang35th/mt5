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
 * 通常版の分析領域、判定時の元波動、画面変更中に退避する直前の成功結果を所有する。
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
        this.judgmentOriginal = NULL;
    }

    /**
     * 明示解放されていない結果も破棄する。
     */
    ~ElliotAnalysisResultStore() {
        this.clear();
    }

    /**
     * 判定時の元波動はリセットせず、足内の更新には別の分析領域を使用する。
     */
    ElliotAll *prepareElliotAll(MarketContext &fromMarketContext) {
        if (this.judgmentOriginal != NULL && this.elliotAll == this.judgmentOriginal) {
            this.elliotAll = NULL;
        }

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
     * 比較可能な判定の元波動を次の分析による上書きから保護する。
     */
    void retainJudgmentOriginal() {
        this.releaseJudgmentOriginal();
        this.judgmentOriginal = this.elliotAll;
    }

    /**
     * 描画側の参照解除後に、通常の分析領域から分離済みの元波動だけを破棄する。
     */
    void releaseJudgmentOriginal() {
        if (this.judgmentOriginal != NULL && this.judgmentOriginal != this.elliotAll) {
            if (this.elliotAll == NULL || !this.elliotAll.isAnalysisSucceeded) {
                // 足替わりの通常分析に失敗した場合は直前の元波動を描画可能な状態に戻す。
                if (this.elliotAll != NULL) {
                    delete this.elliotAll;
                }

                this.elliotAll = this.judgmentOriginal;
            } else {
                delete this.judgmentOriginal;
            }
        }

        this.judgmentOriginal = NULL;
    }

    /**
     * 分析に失敗しても表示範囲を更新できる直前の成功結果がある場合true。
     */
    bool canHoldChartResult() {
        return this.heldChartResult == NULL && this.elliotAll != NULL
            && this.elliotAll != this.judgmentOriginal && this.elliotAll.isAnalysisSucceeded;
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
        this.releaseJudgmentOriginal();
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

    /** 判定時の元波動。次の分析までは通常の分析領域と同じインスタンス。 */
    ElliotAll *judgmentOriginal;
};

#endif // MSTNG_ELLIOT_ANALYSIS_RESULT_STORE_MQH
