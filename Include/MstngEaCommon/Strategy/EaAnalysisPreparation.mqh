//+------------------------------------------------------------------+
//|                                        EaAnalysisPreparation.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNGEACOMMON_STRATEGY_EAANALYSISPREPARATION_MQH
#define MSTNGEACOMMON_STRATEGY_EAANALYSISPREPARATION_MQH

#include <Mstng\Common\MarketContext.mqh>
#include <Mstng\Oscillator\OscillatorHandlePool.mqh>
#include <Mstng\Util\ElliotHistoryPreparation.mqh>
#include <Mstng\Util\Util.mqh>

/**
 * EAの分析対象ごとに価格履歴とハンドルを管理する。
 * 履歴の準備完了と、直前の分析を評価できる状態を区別する。
 */
class EaAnalysisPreparation {
public:
    /**
     * 分析前の状態で開始する。
     */
    EaAnalysisPreparation() {
        this.handlePool = NULL;
        this.isPrepared = false;
        this.lastError = "";
    }

    /**
     * 履歴準備だけを確認し、波動分析やJudge・Entry評価は行わない。
     * 成功してもevaluateは許可せず、通常のanalyzeを改めて必要とする。
     *
     * @param fromWarmupEndTime TESTER売買開始時刻。0は開始前の履歴確認間引きなし。
     * @return ハンドルプールと必要な価格系列が準備済みの場合true。
     */
    bool prepareHistory(const datetime fromWarmupEndTime = 0) {
        this.isPrepared = false;

        if (this.handlePool == NULL || !this.historyPreparation.prepare(fromWarmupEndTime)) {
            this.lastError = "ANALYSIS_HISTORY_UNAVAILABLE";

            return false;
        }

        this.lastError = "";

        return true;
    }

    /**
     * 直近の失敗理由を返す。
     */
    string getLastError() { return this.lastError; }

    /**
     * 最後に確認した価格履歴の準備結果だけを返す。市場参照・分析は行わない。
     */
    bool isHistoryPrepared() const { return this.historyPreparation.isReady(); }

    /**
     * 価格履歴を実際に確認済みかを返す。市場参照・分析は行わない。
     */
    bool isHistoryChecked() const { return this.historyPreparation.isChecked(); }

    /**
     * 直近の不足足を返す。bit 0のMN1から基準足まで降順。
     */
    int getHistoryMissingMask() const { return this.historyPreparation.getMissingMask(); }

    /**
     * 直近の未同期足を返す。不足足と同じビット順で、市場参照は行わない。
     */
    int getHistoryUnsynchronizedMask() const { return this.historyPreparation.getUnsynchronizedMask(); }

    /**
     * 直近の不足足だけの診断を返す。市場参照・分析は行わない。
     */
    string getHistoryMissingStatusText() const { return this.historyPreparation.getMissingStatusText(); }

    /**
     * 全分析時間足の同期・可視本数・必要本数・最古日時を返す。
     * 現在時刻は含めず、呼び出し側で状態変化時のログ抑制に使用する。
     */
    string getHistoryStatusText() { return this.historyPreparation.getStatusText(); }

protected:
    /**
     * 履歴準備とハンドル生成の間に追加の初期化を必要としない時間足で使用する。
     */
    bool initializeAnalysis(const string fromSymbol, const ENUM_TIMEFRAMES fromTimeFrame) {
        if (!this.initializeHistory(fromSymbol, fromTimeFrame)) {
            this.lastError = "ANALYSIS_HISTORY_CONFIGURATION_INVALID";

            return false;
        }

        return this.initializeHandles();
    }

    /**
     * 基準足を固定し、テスターでは必要本数も確認する。
     */
    bool initializeHistory(const string fromSymbol, const ENUM_TIMEFRAMES fromTimeFrame) {
        MarketContext context(fromSymbol, fromTimeFrame);
        this.marketContext = context;

        return this.historyPreparation.initialize(fromSymbol, fromTimeFrame, Util::isStrategyTester());
    }

    /**
     * 各EAの設定確認後に分析対象のハンドルを準備する。
     */
    bool initializeHandles() {
        this.handlePool = new OscillatorHandlePool(this.marketContext);

        if (this.handlePool == NULL) {
            this.lastError = "HANDLE_POOL_UNAVAILABLE";

            return false;
        }

        this.handlePool.setTimeframesFromMn1To();
        this.lastError = "";

        return true;
    }

    /**
     * 失敗理由を保持したまま評価許可と履歴診断を破棄する。
     */
    void resetHistory() {
        this.isPrepared = false;
        this.historyPreparation.reset();
    }

    /**
     * ハンドルを参照する分析結果の破棄後に呼び出す。
     */
    void releaseHandles() {
        if (this.handlePool != NULL) {
            delete this.handlePool;
            this.handlePool = NULL;
        }
    }

    /** 分析対象。 */
    MarketContext marketContext;

    /** 所有ハンドル。 */
    OscillatorHandlePool *handlePool;

    /** 直前分析のJudge未評価フラグ。 */
    bool isPrepared;

    /** 直近失敗理由。 */
    string lastError;

private:
    /** 観測版と共通の価格履歴準備。 */
    ElliotHistoryPreparation historyPreparation;
};

#endif
