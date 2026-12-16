//+------------------------------------------------------------------+
//|                             ElliotDirectionAlignmentDecision.mqh |
//|                                  Copyright 2025, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#property copyright "Copyright 2025, MetaQuotes Ltd."
#property link      "https://www.mql5.com"

#ifndef ELLIOT_DIRECTION_ALIGNMENT_DECISION_MQH
#define ELLIOT_DIRECTION_ALIGNMENT_DECISION_MQH

#include <Mstng\Elliot\Decision\M15ElliotAlignmentDecision.mqh>
#include <Mstng\Elliot\Decision\TrendAlignDecision.mqh>
#include <Mstng\Elliot\ElliotAll.mqh>
#include <Mstng\Elliot\ElliotTimeFrameRange.mqh>

/** Elliott売買方向一致の判定ルール。 */
enum ElliotDirectionAlignmentRule {
    ELLIOT_DIRECTION_ALIGNMENT_RULE_ALL_TIME_FRAMES = 0,
    ELLIOT_DIRECTION_ALIGNMENT_RULE_D1_W1_WITH_MN1_OR_EMA200 = 1,
    ELLIOT_DIRECTION_ALIGNMENT_RULE_H1_W1_WITH_MN1_OR_EMA200 = 2,
    ELLIOT_DIRECTION_ALIGNMENT_RULE_H4_W1_WITH_MN1_OR_EMA200 = 3,
    ELLIOT_DIRECTION_ALIGNMENT_RULE_D1_W1_AND_H4_OR_H1 = 4,
    ELLIOT_DIRECTION_ALIGNMENT_RULE_D1_MN1_W1_AND_H4_OR_H1 = 5,
    ELLIOT_DIRECTION_ALIGNMENT_RULE_D1_W1_MN1_OR_EMA_AND_H4_OR_H1 = 6,
    ELLIOT_DIRECTION_ALIGNMENT_RULE_M5_D1_M15_WITH_H4_OR_H1 = 7,
    ELLIOT_DIRECTION_ALIGNMENT_RULE_M15_W1_WITH_EMA200 = 8,
    ELLIOT_DIRECTION_ALIGNMENT_RULE_M15_MN1_WITH_EMA200 = 9
};

/** H1次点候補で不足している一致条件。 */
enum H1ElliotAlignmentMissingCondition {
    h1ElliotAlignmentMissingNone = 0,
    h1ElliotAlignmentMissingH1 = 1,
    h1ElliotAlignmentMissingH4 = 2,
    h1ElliotAlignmentMissingD1 = 3,
    h1ElliotAlignmentMissingW1 = 4,
    h1ElliotAlignmentMissingMn1OrW1Ema200 = 5
};

/**
 * H1次点候補の判定結果。
 */
class H1ElliotAlignmentRunnerUpResult {
public:
    /** 次点候補の場合true。 */
    bool isRunnerUp;

    /** 完成時の売買方向。 */
    TrendAlignType alignType;

    /** 不足している一致条件。 */
    H1ElliotAlignmentMissingCondition missingCondition;

    /** 一致している条件数。 */
    int matchedConditionCount;

    /** 必要な条件数。 */
    int requiredConditionCount;

    /**
     * 未判定状態で初期化する。
     */
    H1ElliotAlignmentRunnerUpResult() {
        this.reset();
    }

    /**
     * 全フィールドを未判定状態へ戻す。
     */
    void reset() {
        this.isRunnerUp = false;
        this.alignType = trendAlignNone;
        this.missingCondition = h1ElliotAlignmentMissingNone;
        this.matchedConditionCount = 0;
        this.requiredConditionCount = 5;
    }
};

/**
 * 指定開始足から現在時間足までのElliott売買方向一致を判定するクラス。
 * 一覧表示と複数通貨スキャンで共通の対象時間足構成を提供する。
 */
class ElliotDirectionAlignmentDecision {
public:
    /**
     * 一致判定の開始時間足を指定して初期化する。
     *
     * @param fromAlignmentStartTimeFrame 一致判定の開始時間足
     * @param fromAlignmentRule 一致判定ルール
     * @param fromD1Ema200Required D1表示時にD1 EMA200方向一致を必須にする場合true
     */
    ElliotDirectionAlignmentDecision(
        ENUM_TIMEFRAMES fromAlignmentStartTimeFrame = PERIOD_D1,
        ElliotDirectionAlignmentRule fromAlignmentRule =
            ELLIOT_DIRECTION_ALIGNMENT_RULE_ALL_TIME_FRAMES,
        bool fromD1Ema200Required = false
    ) {
        this.alignmentStartTimeFrame = fromAlignmentStartTimeFrame;
        this.alignmentRule = fromAlignmentRule;
        this.d1Ema200Required = fromD1Ema200Required;
        this.h1D1AlignmentStartTimeFrame = PERIOD_CURRENT;
        this.h1D1AlignmentRule = ELLIOT_DIRECTION_ALIGNMENT_RULE_ALL_TIME_FRAMES;
    }

    /**
     * 一致判定の開始時間足を取得する。
     *
     * @return 一致判定の開始時間足
     */
    ENUM_TIMEFRAMES getAlignmentStartTimeFrame() {
        return this.alignmentStartTimeFrame;
    }

    /**
     * 一致判定ルールを取得する。
     *
     * @return 一致判定ルール
     */
    ElliotDirectionAlignmentRule getAlignmentRule() {
        return this.alignmentRule;
    }

    /**
     * D1表示時のEMA200方向一致が必須か取得する。
     *
     * @return D1 EMA200方向一致を必須にする場合true
     */
    bool isD1Ema200Required() {
        return this.d1Ema200Required;
    }

    /**
     * H1一覧で共通必須とするD1条件を設定する。
     *
     * D1 EMA200一致も必須とする。H1以外の表示足には適用しない。
     *
     * @param fromAlignmentStartTimeFrame D1条件の開始足。PERIOD_CURRENTは無効
     * @param fromAlignmentRule D1条件の一致判定ルール
     */
    void setH1D1Condition(
        ENUM_TIMEFRAMES fromAlignmentStartTimeFrame,
        ElliotDirectionAlignmentRule fromAlignmentRule
    ) {
        this.h1D1AlignmentStartTimeFrame = fromAlignmentStartTimeFrame;
        this.h1D1AlignmentRule = fromAlignmentRule;
    }

    /**
     * H1一覧でD1条件を共通必須にするか取得する。
     *
     * @return D1条件を設定済みの場合true
     */
    bool isH1D1ConditionRequired() {
        return this.h1D1AlignmentStartTimeFrame != PERIOD_CURRENT;
    }

    /**
     * H1一覧のD1共通条件で使用する開始足を取得する。
     *
     * @return D1条件の開始足
     */
    ENUM_TIMEFRAMES getH1D1AlignmentStartTimeFrame() {
        return this.h1D1AlignmentStartTimeFrame;
    }

    /**
     * H1一覧のD1共通条件で使用する判定ルールを取得する。
     *
     * @return D1条件の一致判定ルール
     */
    ElliotDirectionAlignmentRule getH1D1AlignmentRule() {
        return this.h1D1AlignmentRule;
    }

    /**
     * 指定開始足から現在時間足までの対象時間足一覧を生成する。
     *
     * @param fromCurrentTimeFrame 現在時間足
     * @param fromTimeFrames 対象時間足一覧の格納先
     * @return 対応時間足の場合true
     */
    bool buildTargetTimeFrames(
        ENUM_TIMEFRAMES fromCurrentTimeFrame,
        ENUM_TIMEFRAMES &fromTimeFrames[]
    ) {
        if (this.alignmentRule
                == ELLIOT_DIRECTION_ALIGNMENT_RULE_M5_D1_M15_WITH_H4_OR_H1
                && (fromCurrentTimeFrame != PERIOD_M5
                    || this.alignmentStartTimeFrame != PERIOD_D1)) {
            ArrayResize(fromTimeFrames, 0);

            return false;
        }

        if (this.alignmentRule
                == ELLIOT_DIRECTION_ALIGNMENT_RULE_M15_W1_WITH_EMA200
                && (fromCurrentTimeFrame != PERIOD_M15
                    || this.alignmentStartTimeFrame != PERIOD_W1)) {
            ArrayResize(fromTimeFrames, 0);

            return false;
        }

        if (this.alignmentRule
                == ELLIOT_DIRECTION_ALIGNMENT_RULE_M15_MN1_WITH_EMA200
                && (fromCurrentTimeFrame != PERIOD_M15
                    || this.alignmentStartTimeFrame != PERIOD_MN1)) {
            ArrayResize(fromTimeFrames, 0);

            return false;
        }

        return ElliotTimeFrameRange::build(
            this.alignmentStartTimeFrame,
            fromCurrentTimeFrame,
            fromTimeFrames
        );
    }

    /**
     * 一致判定に必要な全時間足の分析結果が揃っているか判定する。
     *
     * @param fromElliotAll 複数時間足Elliott分析結果
     * @param fromCurrentTimeFrame 現在時間足
     * @return 判定可能な場合true
     */
    bool isReady(
        ElliotAll *fromElliotAll,
        ENUM_TIMEFRAMES fromCurrentTimeFrame
    ) {
        if (this.alignmentRule
                == ELLIOT_DIRECTION_ALIGNMENT_RULE_D1_W1_WITH_MN1_OR_EMA200
                && (fromCurrentTimeFrame != PERIOD_D1
                    || this.alignmentStartTimeFrame != PERIOD_MN1)) {
            return false;
        }

        if (this.alignmentRule
                == ELLIOT_DIRECTION_ALIGNMENT_RULE_H1_W1_WITH_MN1_OR_EMA200
                && (fromCurrentTimeFrame != PERIOD_H1
                    || this.alignmentStartTimeFrame != PERIOD_MN1)) {
            return false;
        }

        if (this.alignmentRule
                == ELLIOT_DIRECTION_ALIGNMENT_RULE_H4_W1_WITH_MN1_OR_EMA200
                && (fromCurrentTimeFrame != PERIOD_H4
                    || this.alignmentStartTimeFrame != PERIOD_MN1)) {
            return false;
        }

        if (this.alignmentRule
                == ELLIOT_DIRECTION_ALIGNMENT_RULE_D1_W1_AND_H4_OR_H1
                && (fromCurrentTimeFrame != PERIOD_H1
                    || this.alignmentStartTimeFrame != PERIOD_W1)) {
            return false;
        }

        if (this.alignmentRule
                == ELLIOT_DIRECTION_ALIGNMENT_RULE_D1_MN1_W1_AND_H4_OR_H1
                && (fromCurrentTimeFrame != PERIOD_H1
                    || this.alignmentStartTimeFrame != PERIOD_MN1)) {
            return false;
        }

        if (this.alignmentRule
                == ELLIOT_DIRECTION_ALIGNMENT_RULE_D1_W1_MN1_OR_EMA_AND_H4_OR_H1
                && (fromCurrentTimeFrame != PERIOD_H1
                    || this.alignmentStartTimeFrame != PERIOD_MN1)) {
            return false;
        }

        ENUM_TIMEFRAMES timeFrames[];

        if (!this.buildTargetTimeFrames(fromCurrentTimeFrame, timeFrames)) {
            return false;
        }

        if (!this.isReadyWithTimeFrames(
            fromElliotAll,
            fromCurrentTimeFrame,
            timeFrames
        )) {
            return false;
        }

        if (fromCurrentTimeFrame == PERIOD_H1 && this.isH1D1ConditionRequired()) {
            ElliotDirectionAlignmentDecision d1Decision(
                this.h1D1AlignmentStartTimeFrame,
                this.h1D1AlignmentRule,
                true
            );

            return d1Decision.isReady(fromElliotAll, PERIOD_D1);
        }

        if (this.alignmentRule
                == ELLIOT_DIRECTION_ALIGNMENT_RULE_M15_MN1_WITH_EMA200) {
            M15ElliotAlignmentDecision decision;
            M15ElliotAlignmentResult result;
            decision.evaluate(fromElliotAll, result);

            return result.isEvaluated;
        }

        return true;
    }

    /**
     * 指定開始足から現在時間足までのElliott売買方向一致種別を取得する。
     *
     * @param fromElliotAll 複数時間足Elliott分析結果
     * @param fromCurrentTimeFrame 現在時間足
     * @return BUY一致、SELL一致、または不一致
     */
    TrendAlignType getAlignType(
        ElliotAll *fromElliotAll,
        ENUM_TIMEFRAMES fromCurrentTimeFrame
    ) {
        if (this.alignmentRule
                == ELLIOT_DIRECTION_ALIGNMENT_RULE_D1_W1_WITH_MN1_OR_EMA200
                && (fromCurrentTimeFrame != PERIOD_D1
                    || this.alignmentStartTimeFrame != PERIOD_MN1)) {
            return trendAlignNone;
        }

        if (this.alignmentRule
                == ELLIOT_DIRECTION_ALIGNMENT_RULE_H1_W1_WITH_MN1_OR_EMA200
                && (fromCurrentTimeFrame != PERIOD_H1
                    || this.alignmentStartTimeFrame != PERIOD_MN1)) {
            return trendAlignNone;
        }

        if (this.alignmentRule
                == ELLIOT_DIRECTION_ALIGNMENT_RULE_H4_W1_WITH_MN1_OR_EMA200
                && (fromCurrentTimeFrame != PERIOD_H4
                    || this.alignmentStartTimeFrame != PERIOD_MN1)) {
            return trendAlignNone;
        }

        if (this.alignmentRule
                == ELLIOT_DIRECTION_ALIGNMENT_RULE_D1_W1_AND_H4_OR_H1
                && (fromCurrentTimeFrame != PERIOD_H1
                    || this.alignmentStartTimeFrame != PERIOD_W1)) {
            return trendAlignNone;
        }

        if (this.alignmentRule
                == ELLIOT_DIRECTION_ALIGNMENT_RULE_D1_MN1_W1_AND_H4_OR_H1
                && (fromCurrentTimeFrame != PERIOD_H1
                    || this.alignmentStartTimeFrame != PERIOD_MN1)) {
            return trendAlignNone;
        }

        if (this.alignmentRule
                == ELLIOT_DIRECTION_ALIGNMENT_RULE_D1_W1_MN1_OR_EMA_AND_H4_OR_H1
                && (fromCurrentTimeFrame != PERIOD_H1
                    || this.alignmentStartTimeFrame != PERIOD_MN1)) {
            return trendAlignNone;
        }

        ENUM_TIMEFRAMES timeFrames[];

        if (!this.buildTargetTimeFrames(fromCurrentTimeFrame, timeFrames)) {
            return trendAlignNone;
        }

        if (!this.isReadyWithTimeFrames(
            fromElliotAll,
            fromCurrentTimeFrame,
            timeFrames
        )) {
            return trendAlignNone;
        }

        // M15の4分類は分析方向の多数派を基準に判定する。
        if (this.alignmentRule
                == ELLIOT_DIRECTION_ALIGNMENT_RULE_M15_MN1_WITH_EMA200) {
            M15ElliotAlignmentDecision decision;
            M15ElliotAlignmentResult result;
            decision.evaluate(fromElliotAll, result);

            return result.alignType;
        }

        // M5一覧はA案の分析方向一致と、D1からM5までのEMA200同方向一致を要求する。
        if (this.alignmentRule
                == ELLIOT_DIRECTION_ALIGNMENT_RULE_M5_D1_M15_WITH_H4_OR_H1) {
            Elliot *elliotD1 = fromElliotAll.getElliot(PERIOD_D1);
            Elliot *elliotH4 = fromElliotAll.getElliot(PERIOD_H4);
            Elliot *elliotH1 = fromElliotAll.getElliot(PERIOD_H1);
            Elliot *elliotM15 = fromElliotAll.getElliot(PERIOD_M15);
            Elliot *elliotM5 = fromElliotAll.getElliot(PERIOD_M5);
            bool isBuy = elliotM5.isBuy;

            if (elliotD1.isBuy != isBuy
                    || elliotM15.isBuy != isBuy
                    || (elliotH4.isBuy != isBuy && elliotH1.isBuy != isBuy)
                    || !this.isM5Ema200DirectionMatched(fromElliotAll, isBuy)) {
                return trendAlignNone;
            }

            if (isBuy) {
                return trendAlignBuy;
            }

            return trendAlignSell;
        }

        // M15一覧はW1一致を必須とし、D1・H4・H1の分析方向は最大1足まで逆方向を許可する。
        if (this.alignmentRule
                == ELLIOT_DIRECTION_ALIGNMENT_RULE_M15_W1_WITH_EMA200) {
            Elliot *elliotM15 = fromElliotAll.getElliot(PERIOD_M15);
            Elliot *elliotW1 = fromElliotAll.getElliot(PERIOD_W1);
            bool isBuy = elliotM15.isBuy;

            if (elliotW1.isBuy != isBuy) {
                return trendAlignNone;
            }

            ENUM_TIMEFRAMES intermediateTimeFrames[] = {
                PERIOD_D1, PERIOD_H4, PERIOD_H1
            };
            int oppositeCount = 0;
            for (int i = 0; i < ArraySize(intermediateTimeFrames); i++) {
                Elliot *elliot = fromElliotAll.getElliot(intermediateTimeFrames[i]);
                if (elliot.isBuy != isBuy) {
                    oppositeCount++;
                }
            }

            // 分析方向が逆の足も含め、EMA200は4足ともM15方向への一致を要求する。
            if (oppositeCount > 1
                    || !this.isM15Ema200DirectionMatched(fromElliotAll, isBuy)) {
                return trendAlignNone;
            }

            if (isBuy) {
                return trendAlignBuy;
            }

            return trendAlignSell;
        }

        // D1固定一覧の追加条件。既存の共有方向判定や他の表示足には適用しない。
        if (fromCurrentTimeFrame == PERIOD_D1
                && this.d1Ema200Required
                && !this.isD1Ema200DirectionMatched(fromElliotAll)) {
            return trendAlignNone;
        }

        // H1では既存条件にD1共通条件をAND追加する。EMAの基準方向はD1。
        if (fromCurrentTimeFrame == PERIOD_H1
                && this.isH1D1ConditionRequired()
                && this.getH1D1AlignType(fromElliotAll) == trendAlignNone) {
            return trendAlignNone;
        }

        if (this.alignmentRule
                == ELLIOT_DIRECTION_ALIGNMENT_RULE_D1_W1_WITH_MN1_OR_EMA200) {
            Elliot *elliotD1 = fromElliotAll.getElliot(PERIOD_D1);
            Elliot *elliotW1 = fromElliotAll.getElliot(PERIOD_W1);
            Elliot *elliotMN1 = fromElliotAll.getElliot(PERIOD_MN1);

            if (elliotD1 == NULL
                    || elliotW1 == NULL
                    || elliotMN1 == NULL) {
                return trendAlignNone;
            }

            return ElliotDirectionAlignmentDecision::evaluateD1W1WithMn1OrEma200(
                elliotD1.isBuy,
                elliotW1.isBuy,
                elliotMN1.isBuy,
                elliotW1.oscillator.ema200.isBuy,
                elliotW1.oscillator.ema200.isSell
            );
        }

        if (this.alignmentRule
                == ELLIOT_DIRECTION_ALIGNMENT_RULE_H1_W1_WITH_MN1_OR_EMA200) {
            Elliot *elliotH1 = fromElliotAll.getElliot(PERIOD_H1);
            Elliot *elliotH4 = fromElliotAll.getElliot(PERIOD_H4);
            Elliot *elliotD1 = fromElliotAll.getElliot(PERIOD_D1);
            Elliot *elliotW1 = fromElliotAll.getElliot(PERIOD_W1);
            Elliot *elliotMN1 = fromElliotAll.getElliot(PERIOD_MN1);

            if (elliotH1 == NULL
                    || elliotH4 == NULL
                    || elliotD1 == NULL
                    || elliotW1 == NULL
                    || elliotMN1 == NULL) {
                return trendAlignNone;
            }

            return ElliotDirectionAlignmentDecision::evaluateH1W1WithMn1OrEma200(
                elliotH1.isBuy,
                elliotH4.isBuy,
                elliotD1.isBuy,
                elliotW1.isBuy,
                elliotMN1.isBuy,
                elliotW1.oscillator.ema200.isBuy,
                elliotW1.oscillator.ema200.isSell
            );
        }

        if (this.alignmentRule
                == ELLIOT_DIRECTION_ALIGNMENT_RULE_H4_W1_WITH_MN1_OR_EMA200) {
            Elliot *elliotH4 = fromElliotAll.getElliot(PERIOD_H4);
            Elliot *elliotD1 = fromElliotAll.getElliot(PERIOD_D1);
            Elliot *elliotW1 = fromElliotAll.getElliot(PERIOD_W1);
            Elliot *elliotMN1 = fromElliotAll.getElliot(PERIOD_MN1);

            if (elliotH4 == NULL
                    || elliotD1 == NULL
                    || elliotW1 == NULL
                    || elliotMN1 == NULL) {
                return trendAlignNone;
            }

            return ElliotDirectionAlignmentDecision::evaluateH4W1WithMn1OrEma200(
                elliotH4.isBuy,
                elliotD1.isBuy,
                elliotW1.isBuy,
                elliotMN1.isBuy,
                elliotW1.oscillator.ema200.isBuy,
                elliotW1.oscillator.ema200.isSell
            );
        }

        if (this.alignmentRule
                == ELLIOT_DIRECTION_ALIGNMENT_RULE_D1_W1_AND_H4_OR_H1) {
            Elliot *elliotH1 = fromElliotAll.getElliot(PERIOD_H1);
            Elliot *elliotH4 = fromElliotAll.getElliot(PERIOD_H4);
            Elliot *elliotD1 = fromElliotAll.getElliot(PERIOD_D1);
            Elliot *elliotW1 = fromElliotAll.getElliot(PERIOD_W1);

            if (elliotH1 == NULL
                    || elliotH4 == NULL
                    || elliotD1 == NULL
                    || elliotW1 == NULL) {
                return trendAlignNone;
            }

            return ElliotDirectionAlignmentDecision::
                evaluateH1D1W1WithH4OrH1(
                    elliotH1.isBuy,
                    elliotH4.isBuy,
                    elliotD1.isBuy,
                    elliotW1.isBuy
                );
        }

        if (this.alignmentRule
                == ELLIOT_DIRECTION_ALIGNMENT_RULE_D1_MN1_W1_AND_H4_OR_H1) {
            Elliot *elliotH1 = fromElliotAll.getElliot(PERIOD_H1);
            Elliot *elliotH4 = fromElliotAll.getElliot(PERIOD_H4);
            Elliot *elliotD1 = fromElliotAll.getElliot(PERIOD_D1);
            Elliot *elliotW1 = fromElliotAll.getElliot(PERIOD_W1);
            Elliot *elliotMN1 = fromElliotAll.getElliot(PERIOD_MN1);

            if (elliotH1 == NULL
                    || elliotH4 == NULL
                    || elliotD1 == NULL
                    || elliotW1 == NULL
                    || elliotMN1 == NULL) {
                return trendAlignNone;
            }

            return ElliotDirectionAlignmentDecision::
                evaluateH1D1Mn1W1WithH4OrH1(
                    elliotH1.isBuy,
                    elliotH4.isBuy,
                    elliotD1.isBuy,
                    elliotW1.isBuy,
                    elliotMN1.isBuy
                );
        }

        if (this.alignmentRule
                == ELLIOT_DIRECTION_ALIGNMENT_RULE_D1_W1_MN1_OR_EMA_AND_H4_OR_H1) {
            Elliot *elliotH1 = fromElliotAll.getElliot(PERIOD_H1);
            Elliot *elliotH4 = fromElliotAll.getElliot(PERIOD_H4);
            Elliot *elliotD1 = fromElliotAll.getElliot(PERIOD_D1);
            Elliot *elliotW1 = fromElliotAll.getElliot(PERIOD_W1);
            Elliot *elliotMN1 = fromElliotAll.getElliot(PERIOD_MN1);

            if (elliotH1 == NULL
                    || elliotH4 == NULL
                    || elliotD1 == NULL
                    || elliotW1 == NULL
                    || elliotMN1 == NULL) {
                return trendAlignNone;
            }

            return ElliotDirectionAlignmentDecision::
                evaluateH1D1W1WithMn1OrEma200AndH4OrH1(
                    elliotH1.isBuy,
                    elliotH4.isBuy,
                    elliotD1.isBuy,
                    elliotW1.isBuy,
                    elliotMN1.isBuy,
                    elliotW1.oscillator.ema200.isBuy,
                    elliotW1.oscillator.ema200.isSell
                );
        }

        Elliot *elliotCurrent = fromElliotAll.getElliot(
            fromCurrentTimeFrame
        );

        if (elliotCurrent == NULL) {
            return trendAlignNone;
        }

        bool isBuy = elliotCurrent.isBuy;
        int total = ArraySize(timeFrames);

        for (int i = 0; i < total; i++) {
            Elliot *elliot = fromElliotAll.getElliot(timeFrames[i]);

            if (elliot.isBuy != isBuy) {
                return trendAlignNone;
            }
        }

        if (isBuy) {
            return trendAlignBuy;
        }

        return trendAlignSell;
    }

    /**
     * H1、H4、D1、W1、MN1またはW1 EMA200のうち、
     * BUY完成形またはSELL完成形まであと1条件の結果を取得する。
     *
     * @param fromElliotAll 複数時間足Elliott分析結果
     * @param fromCurrentTimeFrame 現在時間足
     * @param fromResult 次点候補判定結果の格納先
     * @return 判定可能な場合true
     */
    bool getH1RunnerUpResult(
        ElliotAll *fromElliotAll,
        ENUM_TIMEFRAMES fromCurrentTimeFrame,
        H1ElliotAlignmentRunnerUpResult &fromResult
    ) {
        fromResult.reset();

        if (this.alignmentRule
                != ELLIOT_DIRECTION_ALIGNMENT_RULE_H1_W1_WITH_MN1_OR_EMA200
                || fromCurrentTimeFrame != PERIOD_H1
                || this.alignmentStartTimeFrame != PERIOD_MN1) {
            return false;
        }

        ENUM_TIMEFRAMES timeFrames[];

        if (!this.buildTargetTimeFrames(fromCurrentTimeFrame, timeFrames)
                || !this.isReadyWithTimeFrames(
                    fromElliotAll,
                    fromCurrentTimeFrame,
                    timeFrames
                )) {
            return false;
        }

        if (this.isH1D1ConditionRequired()) {
            if (!this.isReady(fromElliotAll, fromCurrentTimeFrame)) {
                return false;
            }

            if (this.getH1D1AlignType(fromElliotAll) == trendAlignNone) {
                return true;
            }
        }

        Elliot *elliotH1 = fromElliotAll.getElliot(PERIOD_H1);
        Elliot *elliotH4 = fromElliotAll.getElliot(PERIOD_H4);
        Elliot *elliotD1 = fromElliotAll.getElliot(PERIOD_D1);
        Elliot *elliotW1 = fromElliotAll.getElliot(PERIOD_W1);
        Elliot *elliotMN1 = fromElliotAll.getElliot(PERIOD_MN1);

        if (elliotH1 == NULL
                || elliotH4 == NULL
                || elliotD1 == NULL
                || elliotW1 == NULL
                || elliotMN1 == NULL) {
            return false;
        }

        return ElliotDirectionAlignmentDecision::
            evaluateH1W1WithMn1OrEma200RunnerUp(
                elliotH1.isBuy,
                elliotH4.isBuy,
                elliotD1.isBuy,
                elliotW1.isBuy,
                elliotMN1.isBuy,
                elliotW1.oscillator.ema200.isBuy,
                elliotW1.oscillator.ema200.isSell,
                fromResult
            );
    }

    /**
     * D1とW1の方向一致に、MN1またはW1 EMA200の方向一致を加えて判定する。
     *
     * @param fromIsD1Buy D1がBUYの場合true
     * @param fromIsW1Buy W1がBUYの場合true
     * @param fromIsMn1Buy MN1がBUYの場合true
     * @param fromIsW1Ema200Buy W1 EMA200がBUYの場合true
     * @param fromIsW1Ema200Sell W1 EMA200がSELLの場合true
     * @return BUY一致、SELL一致、または不一致
     */
    static TrendAlignType evaluateD1W1WithMn1OrEma200(
        bool fromIsD1Buy,
        bool fromIsW1Buy,
        bool fromIsMn1Buy,
        bool fromIsW1Ema200Buy,
        bool fromIsW1Ema200Sell
    ) {
        if (fromIsW1Ema200Buy && fromIsW1Ema200Sell) {
            return trendAlignNone;
        }

        if (fromIsD1Buy != fromIsW1Buy) {
            return trendAlignNone;
        }

        bool isMn1Matched = fromIsD1Buy == fromIsMn1Buy;
        bool isW1Ema200Matched = false;

        if (fromIsD1Buy && fromIsW1Ema200Buy) {
            isW1Ema200Matched = true;
        } else if (!fromIsD1Buy && fromIsW1Ema200Sell) {
            isW1Ema200Matched = true;
        }

        if (!isMn1Matched && !isW1Ema200Matched) {
            return trendAlignNone;
        }

        if (fromIsD1Buy) {
            return trendAlignBuy;
        }

        return trendAlignSell;
    }

    /**
     * H4、D1、W1の方向一致に、MN1またはW1 EMA200の方向一致を加えて判定する。
     *
     * @param fromIsH4Buy H4がBUYの場合true
     * @param fromIsD1Buy D1がBUYの場合true
     * @param fromIsW1Buy W1がBUYの場合true
     * @param fromIsMn1Buy MN1がBUYの場合true
     * @param fromIsW1Ema200Buy W1 EMA200がBUYの場合true
     * @param fromIsW1Ema200Sell W1 EMA200がSELLの場合true
     * @return BUY一致、SELL一致、または不一致
     */
    static TrendAlignType evaluateH4W1WithMn1OrEma200(
        bool fromIsH4Buy,
        bool fromIsD1Buy,
        bool fromIsW1Buy,
        bool fromIsMn1Buy,
        bool fromIsW1Ema200Buy,
        bool fromIsW1Ema200Sell
    ) {
        if (fromIsH4Buy != fromIsD1Buy) {
            return trendAlignNone;
        }

        return ElliotDirectionAlignmentDecision::evaluateD1W1WithMn1OrEma200(
            fromIsD1Buy,
            fromIsW1Buy,
            fromIsMn1Buy,
            fromIsW1Ema200Buy,
            fromIsW1Ema200Sell
        );
    }

    /**
     * H1、H4、D1、W1の方向一致に、MN1またはW1 EMA200の方向一致を加えて判定する。
     *
     * @param fromIsH1Buy H1がBUYの場合true
     * @param fromIsH4Buy H4がBUYの場合true
     * @param fromIsD1Buy D1がBUYの場合true
     * @param fromIsW1Buy W1がBUYの場合true
     * @param fromIsMn1Buy MN1がBUYの場合true
     * @param fromIsW1Ema200Buy W1 EMA200がBUYの場合true
     * @param fromIsW1Ema200Sell W1 EMA200がSELLの場合true
     * @return BUY一致、SELL一致、または不一致
     */
    static TrendAlignType evaluateH1W1WithMn1OrEma200(
        bool fromIsH1Buy,
        bool fromIsH4Buy,
        bool fromIsD1Buy,
        bool fromIsW1Buy,
        bool fromIsMn1Buy,
        bool fromIsW1Ema200Buy,
        bool fromIsW1Ema200Sell
    ) {
        if (fromIsH1Buy != fromIsH4Buy
                || fromIsH1Buy != fromIsD1Buy) {
            return trendAlignNone;
        }

        return ElliotDirectionAlignmentDecision::evaluateD1W1WithMn1OrEma200(
            fromIsD1Buy,
            fromIsW1Buy,
            fromIsMn1Buy,
            fromIsW1Ema200Buy,
            fromIsW1Ema200Sell
        );
    }

    /**
     * D1とW1が一致し、H4またはH1の少なくとも一方がD1と一致するか判定する。
     *
     * @param fromIsH1Buy H1がBUYの場合true
     * @param fromIsH4Buy H4がBUYの場合true
     * @param fromIsD1Buy D1がBUYの場合true
     * @param fromIsW1Buy W1がBUYの場合true
     * @return BUY一致、SELL一致、または不一致
     */
    static TrendAlignType evaluateH1D1W1WithH4OrH1(
        bool fromIsH1Buy,
        bool fromIsH4Buy,
        bool fromIsD1Buy,
        bool fromIsW1Buy
    ) {
        if (fromIsD1Buy != fromIsW1Buy) {
            return trendAlignNone;
        }

        if (fromIsH4Buy != fromIsD1Buy
                && fromIsH1Buy != fromIsD1Buy) {
            return trendAlignNone;
        }

        if (fromIsD1Buy) {
            return trendAlignBuy;
        }

        return trendAlignSell;
    }

    /**
     * MN1、W1、D1が一致し、H4またはH1の少なくとも一方がD1と一致するか判定する。
     *
     * @param fromIsH1Buy H1がBUYの場合true
     * @param fromIsH4Buy H4がBUYの場合true
     * @param fromIsD1Buy D1がBUYの場合true
     * @param fromIsW1Buy W1がBUYの場合true
     * @param fromIsMn1Buy MN1がBUYの場合true
     * @return BUY一致、SELL一致、または不一致
     */
    static TrendAlignType evaluateH1D1Mn1W1WithH4OrH1(
        bool fromIsH1Buy,
        bool fromIsH4Buy,
        bool fromIsD1Buy,
        bool fromIsW1Buy,
        bool fromIsMn1Buy
    ) {
        if (fromIsD1Buy != fromIsMn1Buy) {
            return trendAlignNone;
        }

        return ElliotDirectionAlignmentDecision::evaluateH1D1W1WithH4OrH1(
            fromIsH1Buy,
            fromIsH4Buy,
            fromIsD1Buy,
            fromIsW1Buy
        );
    }

    /**
     * D1とW1の一致、MN1またはW1 EMA200の一致、
     * H4またはH1の少なくとも一方のD1一致を判定する。
     *
     * @param fromIsH1Buy H1がBUYの場合true
     * @param fromIsH4Buy H4がBUYの場合true
     * @param fromIsD1Buy D1がBUYの場合true
     * @param fromIsW1Buy W1がBUYの場合true
     * @param fromIsMn1Buy MN1がBUYの場合true
     * @param fromIsW1Ema200Buy W1 EMA200がBUYの場合true
     * @param fromIsW1Ema200Sell W1 EMA200がSELLの場合true
     * @return BUY一致、SELL一致、または不一致
     */
    static TrendAlignType evaluateH1D1W1WithMn1OrEma200AndH4OrH1(
        bool fromIsH1Buy,
        bool fromIsH4Buy,
        bool fromIsD1Buy,
        bool fromIsW1Buy,
        bool fromIsMn1Buy,
        bool fromIsW1Ema200Buy,
        bool fromIsW1Ema200Sell
    ) {
        TrendAlignType baseAlignType =
            ElliotDirectionAlignmentDecision::evaluateD1W1WithMn1OrEma200(
                fromIsD1Buy,
                fromIsW1Buy,
                fromIsMn1Buy,
                fromIsW1Ema200Buy,
                fromIsW1Ema200Sell
            );

        if (baseAlignType == trendAlignNone) {
            return trendAlignNone;
        }

        return ElliotDirectionAlignmentDecision::evaluateH1D1W1WithH4OrH1(
            fromIsH1Buy,
            fromIsH4Buy,
            fromIsD1Buy,
            fromIsW1Buy
        );
    }

    /**
     * H1専用一致条件のBUY完成形とSELL完成形に対する次点を判定する。
     * MN1またはW1 EMA200は1条件として扱う。
     *
     * @param fromIsH1Buy H1がBUYの場合true
     * @param fromIsH4Buy H4がBUYの場合true
     * @param fromIsD1Buy D1がBUYの場合true
     * @param fromIsW1Buy W1がBUYの場合true
     * @param fromIsMn1Buy MN1がBUYの場合true
     * @param fromIsW1Ema200Buy W1 EMA200がBUYの場合true
     * @param fromIsW1Ema200Sell W1 EMA200がSELLの場合true
     * @param fromResult 次点候補判定結果の格納先
     * @return 判定可能な場合true
     */
    static bool evaluateH1W1WithMn1OrEma200RunnerUp(
        bool fromIsH1Buy,
        bool fromIsH4Buy,
        bool fromIsD1Buy,
        bool fromIsW1Buy,
        bool fromIsMn1Buy,
        bool fromIsW1Ema200Buy,
        bool fromIsW1Ema200Sell,
        H1ElliotAlignmentRunnerUpResult &fromResult
    ) {
        fromResult.reset();

        if (fromIsW1Ema200Buy && fromIsW1Ema200Sell) {
            return false;
        }

        int buyMatchCount = 0;
        H1ElliotAlignmentMissingCondition buyMissingCondition =
            h1ElliotAlignmentMissingNone;

        if (fromIsH1Buy) {
            buyMatchCount++;
        } else {
            buyMissingCondition = h1ElliotAlignmentMissingH1;
        }

        if (fromIsH4Buy) {
            buyMatchCount++;
        } else {
            buyMissingCondition = h1ElliotAlignmentMissingH4;
        }

        if (fromIsD1Buy) {
            buyMatchCount++;
        } else {
            buyMissingCondition = h1ElliotAlignmentMissingD1;
        }

        if (fromIsW1Buy) {
            buyMatchCount++;
        } else {
            buyMissingCondition = h1ElliotAlignmentMissingW1;
        }

        if (fromIsMn1Buy || fromIsW1Ema200Buy) {
            buyMatchCount++;
        } else {
            buyMissingCondition = h1ElliotAlignmentMissingMn1OrW1Ema200;
        }

        int sellMatchCount = 0;
        H1ElliotAlignmentMissingCondition sellMissingCondition =
            h1ElliotAlignmentMissingNone;

        if (!fromIsH1Buy) {
            sellMatchCount++;
        } else {
            sellMissingCondition = h1ElliotAlignmentMissingH1;
        }

        if (!fromIsH4Buy) {
            sellMatchCount++;
        } else {
            sellMissingCondition = h1ElliotAlignmentMissingH4;
        }

        if (!fromIsD1Buy) {
            sellMatchCount++;
        } else {
            sellMissingCondition = h1ElliotAlignmentMissingD1;
        }

        if (!fromIsW1Buy) {
            sellMatchCount++;
        } else {
            sellMissingCondition = h1ElliotAlignmentMissingW1;
        }

        if (!fromIsMn1Buy || fromIsW1Ema200Sell) {
            sellMatchCount++;
        } else {
            sellMissingCondition = h1ElliotAlignmentMissingMn1OrW1Ema200;
        }

        if (buyMatchCount == fromResult.requiredConditionCount
                || sellMatchCount == fromResult.requiredConditionCount) {
            return true;
        }

        if (buyMatchCount == fromResult.requiredConditionCount - 1) {
            fromResult.isRunnerUp = true;
            fromResult.alignType = trendAlignBuy;
            fromResult.missingCondition = buyMissingCondition;
            fromResult.matchedConditionCount = buyMatchCount;

            return true;
        }

        if (sellMatchCount == fromResult.requiredConditionCount - 1) {
            fromResult.isRunnerUp = true;
            fromResult.alignType = trendAlignSell;
            fromResult.missingCondition = sellMissingCondition;
            fromResult.matchedConditionCount = sellMatchCount;
        }

        return true;
    }

private:
    /** 一致判定の開始時間足。 */
    ENUM_TIMEFRAMES alignmentStartTimeFrame;

    /** 一致判定ルール。 */
    ElliotDirectionAlignmentRule alignmentRule;

    /** D1表示時にのみ適用するEMA200方向一致必須設定。 */
    bool d1Ema200Required;

    /** H1のD1共通条件開始足。PERIOD_CURRENTの場合は無効。 */
    ENUM_TIMEFRAMES h1D1AlignmentStartTimeFrame;

    /** H1のD1共通条件で使用するD1一致判定ルール。 */
    ElliotDirectionAlignmentRule h1D1AlignmentRule;

    /**
     * 選択されたD1条件とD1 EMA200一致を、既存のD1判定で評価する。
     *
     * @param fromElliotAll 複数時間足Elliott分析結果
     * @return D1条件を満たす方向。不成立または分析不足は不一致
     */
    TrendAlignType getH1D1AlignType(ElliotAll *fromElliotAll) {
        ElliotDirectionAlignmentDecision d1Decision(
            this.h1D1AlignmentStartTimeFrame,
            this.h1D1AlignmentRule,
            true
        );

        return d1Decision.getAlignType(fromElliotAll, PERIOD_D1);
    }

    /**
     * D1分析方向とD1 EMA200方向が厳密に一致するか判定する。
     *
     * NONE、BUY・SELL競合、ラベル不整合および対象足の不整合は通過させない。
     *
     * @param fromElliotAll 複数時間足Elliott分析結果
     * @return D1 EMA200方向がD1分析方向と一致する場合true
     */
    bool isD1Ema200DirectionMatched(ElliotAll *fromElliotAll) {
        Elliot *elliotD1 = fromElliotAll.getElliot(PERIOD_D1);

        if (elliotD1 == NULL
                || elliotD1.marketContext.timeFrame != PERIOD_D1
                || elliotD1.oscillator.marketContext.timeFrame != PERIOD_D1
                || elliotD1.oscillator.ema200.marketContext.timeFrame != PERIOD_D1) {
            return false;
        }

        bool isEma200Buy = elliotD1.oscillator.ema200.isBuy;
        bool isEma200Sell = elliotD1.oscillator.ema200.isSell;
        string direction = elliotD1.oscillator.ema200.getBuySellLabel();

        if (elliotD1.isBuy) {
            return isEma200Buy && !isEma200Sell && direction == "BUY";
        }

        return !isEma200Buy && isEma200Sell && direction == "SELL";
    }

    /**
     * D1からM5までのEMA200がM5分析方向と一致するか判定する。
     *
     * @param fromElliotAll 複数時間足Elliott分析結果
     * @param fromIsBuy M5分析方向がBUYの場合true
     * @return 全5足の時間足・フラグ・ラベルが整合して同方向の場合true
     */
    bool isM5Ema200DirectionMatched(
        ElliotAll *fromElliotAll,
        const bool fromIsBuy
    ) {
        if (fromElliotAll == NULL) {
            return false;
        }

        ENUM_TIMEFRAMES timeFrames[] = {
            PERIOD_D1, PERIOD_H4, PERIOD_H1, PERIOD_M15, PERIOD_M5
        };
        for (int i = 0; i < ArraySize(timeFrames); i++) {
            Elliot *elliot = fromElliotAll.getElliot(timeFrames[i]);
            if (elliot == NULL
                    || elliot.marketContext.timeFrame != timeFrames[i]
                    || elliot.oscillator.marketContext.timeFrame != timeFrames[i]
                    || elliot.oscillator.ema200.marketContext.timeFrame != timeFrames[i]) {
                return false;
            }

            bool isEma200Buy = elliot.oscillator.ema200.isBuy;
            bool isEma200Sell = elliot.oscillator.ema200.isSell;
            string direction = elliot.oscillator.ema200.getBuySellLabel();
            if (fromIsBuy) {
                if (!isEma200Buy || isEma200Sell || direction != "BUY") {
                    return false;
                }
            } else {
                if (isEma200Buy || !isEma200Sell || direction != "SELL") {
                    return false;
                }
            }
        }

        return true;
    }

    /**
     * D1からM15までのEMA200がM15分析方向と一致するか判定する。
     *
     * @param fromElliotAll 複数時間足Elliott分析結果
     * @param fromIsBuy M15分析方向がBUYの場合true
     * @return 全4足の時間足・フラグ・ラベルが整合して同方向の場合true
     */
    bool isM15Ema200DirectionMatched(
        ElliotAll *fromElliotAll,
        const bool fromIsBuy
    ) {
        if (fromElliotAll == NULL) {
            return false;
        }

        ENUM_TIMEFRAMES timeFrames[] = {
            PERIOD_D1, PERIOD_H4, PERIOD_H1, PERIOD_M15
        };
        for (int i = 0; i < ArraySize(timeFrames); i++) {
            Elliot *elliot = fromElliotAll.getElliot(timeFrames[i]);
            if (elliot == NULL
                    || elliot.marketContext.timeFrame != timeFrames[i]
                    || elliot.oscillator.marketContext.timeFrame != timeFrames[i]
                    || elliot.oscillator.ema200.marketContext.timeFrame != timeFrames[i]) {
                return false;
            }

            bool isEma200Buy = elliot.oscillator.ema200.isBuy;
            bool isEma200Sell = elliot.oscillator.ema200.isSell;
            string direction = elliot.oscillator.ema200.getBuySellLabel();
            if (fromIsBuy) {
                if (!isEma200Buy || isEma200Sell || direction != "BUY") {
                    return false;
                }
            } else {
                if (isEma200Buy || !isEma200Sell || direction != "SELL") {
                    return false;
                }
            }
        }

        return true;
    }

    /**
     * 指定時間足一覧の分析結果が一致判定に利用可能か判定する。
     *
     * @param fromElliotAll 複数時間足Elliott分析結果
     * @param fromCurrentTimeFrame 現在時間足
     * @param fromTimeFrames 対象時間足一覧
     * @return 判定可能な場合true
     */
    bool isReadyWithTimeFrames(
        ElliotAll *fromElliotAll,
        ENUM_TIMEFRAMES fromCurrentTimeFrame,
        ENUM_TIMEFRAMES &fromTimeFrames[]
    ) {
        if (fromElliotAll == NULL) {
            return false;
        }

        if (!fromElliotAll.isAnalysisSucceeded) {
            return false;
        }

        Elliot *elliotCurrent = fromElliotAll.getElliot(
            fromCurrentTimeFrame
        );

        if (elliotCurrent == NULL) {
            return false;
        }

        int total = ArraySize(fromTimeFrames);

        if (total == 0) {
            return false;
        }

        for (int i = 0; i < total; i++) {
            Elliot *elliot = fromElliotAll.getElliot(fromTimeFrames[i]);

            if (elliot == NULL) {
                return false;
            }

            if (elliot.getLatestWave() == NULL) {
                return false;
            }

            if (elliot.getLatestPoint() == NULL) {
                return false;
            }
        }

        return true;
    }
};

#endif
