//+------------------------------------------------------------------+
//|                                        ZigZagElliotListRetry.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZZE_ZIG_ZAG_ELLIOT_LIST_RETRY_MQH
#define MSTNG_ZZE_ZIG_ZAG_ELLIOT_LIST_RETRY_MQH

#include <Mstng\Common\MarketContext.mqh>
#include <Mstng\Elliot\Decision\ElliotDirectionAlignmentDecision.mqh>
#include <Mstng\Elliot\ElliotAllList.mqh>
#include <Mstng\Indicator\ZigZagElliot\List\ZigZagElliotListRetryDiagnostics.mqh>
#include <Mstng\Log\Logger.mqh>
#include <Mstng\Util\TimeUtil.mqh>

/**
 * List版の再試行条件、未完了銘柄の判定および診断の出力を管理する。
 */
class ZigZagElliotListRetry {
public:
    /** 分析未完了の対象が存在する場合true。 */
    bool hasPendingAnalysis;

    /**
     * 判定用の参照を登録する。判定クラスの所有権は呼び出し側に残す。
     */
    void initialize(MarketContext &fromContext, Logger &fromLogger, bool fromTester,
            ENUM_TIMEFRAMES fromUpdateTimeFrame, ElliotDirectionAlignmentDecision *fromDecision,
            ElliotDirectionAlignmentDecision *fromH1Decision, bool fromIndependent) {
        this.reset();
        this.marketContext = GetPointer(fromContext);
        this.logger = GetPointer(fromLogger);
        this.isTester = fromTester;
        this.updateTimeFrame = fromUpdateTimeFrame;
        this.alignmentDecision = fromDecision;
        this.h1AlignmentDecision = fromH1Decision;
        this.h1M5IndependentModeEnabled = fromIndependent;
    }

    /**
     * 再試行の状態と参照を破棄する。
     */
    void reset() {
        this.lastProcessedBarTime = 0;
        this.pendingRetryCount = 0;
        this.maxPendingRetryCount = 3;
        this.hasPendingAnalysis = false;
        this.retryDiagnostics.reset();
        this.marketContext = NULL;
        this.logger = NULL;
        this.alignmentDecision = NULL;
        this.h1AlignmentDecision = NULL;
    }

    /**
     * 新規足は初回、同じ足は未完了かつ上限内の場合だけ実行する。
     */
    bool begin(datetime fromBarTime, bool fromAllowPendingRetry) {
        bool isNewBar = fromBarTime != this.lastProcessedBarTime;

        if (!isNewBar) {
            if (!fromAllowPendingRetry
                    || !this.hasPendingAnalysis
                    || this.pendingRetryCount >= this.maxPendingRetryCount) {
                return false;
            }

            this.pendingRetryCount++;
        } else {
            this.pendingRetryCount = 0;
        }

        return true;
    }

    /**
     * 未完了の有無を維持して処理済み足を進める。
     */
    void complete(datetime fromBarTime) {
        this.lastProcessedBarTime = fromBarTime;
    }

    /**
     * 再試行しない足を処理済みにする。
     */
    void skip(datetime fromBarTime) {
        this.complete(fromBarTime);
        this.hasPendingAnalysis = false;
    }

    /**
     * 一致判定に必要な分析結果が欠けた対象があるか判定する。
     *
     * @param fromElliotAllList 複数シンボル分析結果
     * @return 分析未完了の対象が存在する場合true
     */
    bool containsPendingAnalysis(ElliotAllList *fromElliotAllList) {
        if (fromElliotAllList == NULL) {
            return true;
        }

        int total = fromElliotAllList.elliotAllList.Total();

        if (total != fromElliotAllList.targetCount) {
            return true;
        }

        for (int i = 0; i < total; i++) {
            ElliotAll *elliotAll = fromElliotAllList.elliotAllList.At(i);

            if (this.alignmentDecision == NULL
                    || !this.alignmentDecision.isReady(
                elliotAll,
                this.marketContext.timeFrame
            )) {
                return true;
            }

            if (this.h1M5IndependentModeEnabled
                    && (this.h1AlignmentDecision == NULL
                        || !this.h1AlignmentDecision.isReady(
                            elliotAll,
                            PERIOD_H1
                        ))) {
                return true;
            }
        }

        return false;
    }

    /**
     * 通常チャートの再試行結果だけを出力する。
     */
    void logRetryOutcome(const datetime fromBarTime, ElliotAllList *fromList) {
        if (this.isTester) {
            return;
        }

        string details = "";
        if (this.hasPendingAnalysis) {
            details = this.buildPendingAnalysisDetails(fromList);
        }

        string message = this.retryDiagnostics.record(fromBarTime, this.pendingRetryCount,
            this.maxPendingRetryCount, this.hasPendingAnalysis, details);
        if (message == "") {
            return;
        }

        message += " updateTimeFrame=" + TimeUtil::convertTimeFrameToString(this.updateTimeFrame);
        if (this.hasPendingAnalysis) {
            this.logger.error(__FUNCTION__, message);
        } else {
            this.logger.info(__FUNCTION__, message);
        }
    }

private:
    /** 最後に分析した更新基準足のバー時刻。 */
    datetime lastProcessedBarTime;

    /** 現在バーで実行した分析再試行回数。 */
    int pendingRetryCount;

    /** 1バー内の最大分析再試行回数。 */
    int maxPendingRetryCount;

    /** 通常チャートの再試行結果と重複出力の管理。 */
    ZigZagElliotListRetryDiagnostics retryDiagnostics;

    /** 一覧基準の市場コンテキスト。 */
    MarketContext *marketContext;

    /** ロガー。 */
    Logger *logger;

    /** ストラテジーテスターの場合true。 */
    bool isTester;

    /** 分析更新の基準時間足。ライブではM5。 */
    ENUM_TIMEFRAMES updateTimeFrame;

    /** 指定開始足から表示足までの方向一致判定。 */
    ElliotDirectionAlignmentDecision *alignmentDecision;

    /** 独立2段表示で使用するH1方向一致判定。 */
    ElliotDirectionAlignmentDecision *h1AlignmentDecision;

    /** H1・M5を独立した上下2段で表示する場合true。 */
    bool h1M5IndependentModeEnabled;

    /**
     * 未完了時だけ通貨を列挙し、分析待ちと描画失敗を区別する。
     * 欠落した分析オブジェクトの通貨名は推測せず件数で記録する。
     */
    string buildPendingAnalysisDetails(ElliotAllList *fromList) {
        if (fromList == NULL) {
            return "reason=BATCH_ALLOCATION symbols=UNKNOWN";
        }

        string symbols = "";
        int total = fromList.elliotAllList.Total();
        for (int i = 0; i < total; i++) {
            ElliotAll *elliotAll = fromList.elliotAllList.At(i);
            bool ready = this.alignmentDecision != NULL
                && this.alignmentDecision.isReady(elliotAll, this.marketContext.timeFrame);
            if (this.h1M5IndependentModeEnabled) {
                ready = ready && this.h1AlignmentDecision != NULL
                    && this.h1AlignmentDecision.isReady(elliotAll, PERIOD_H1);
            }

            if (!ready) {
                if (symbols != "") {
                    symbols += ",";
                }

                if (elliotAll == NULL) {
                    symbols += "UNKNOWN";
                } else {
                    symbols += elliotAll.marketContext.symbolName;
                }
            }
        }

        string reason = "ANALYSIS";
        if (symbols == "" && total == fromList.targetCount) {
            reason = "DRAW";
        }

        if (symbols == "") {
            symbols = "--";
        }

        return "reason=" + reason + " symbols=" + symbols
            + " analyzed=" + IntegerToString(total)
            + "/" + IntegerToString(fromList.targetCount);
    }
};

#endif // MSTNG_ZZE_ZIG_ZAG_ELLIOT_LIST_RETRY_MQH
