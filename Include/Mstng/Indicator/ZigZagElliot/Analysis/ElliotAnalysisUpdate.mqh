//+------------------------------------------------------------------+
//|                                         ElliotAnalysisUpdate.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ELLIOT_ANALYSIS_UPDATE_MQH
#define MSTNG_ELLIOT_ANALYSIS_UPDATE_MQH

#include <Mstng\Strength\CurrencyStrengthExecutionInfo.mqh>

/**
 * 分析の実行元。途中で準備待ちや分析失敗になっても開始時の区分を維持する。
 */
enum ElliotAnalysisSource {
    analysisTimer,
    analysisCalculateFallback,
    analysisTester
};

/**
 * 波動描画の準備までの実行結果。足・順位・補正判定はElliotUpdateResultで管理する。
 */
enum ElliotAnalysisOutcome {
    analysisDependenciesMissing,
    analysisHistoryWaiting,
    analysisWaveFailed,
    analysisEndBarMissing,
    analysisBarChanged,
    analysisWavesDrawn
};

/**
 * executeの1回分だけ保持する分析情報。
 * 分析開始時の足と順位を固定し、描画と判定で同じ組み合わせを使う。
 */
struct ElliotAnalysisUpdate {
    /** 今回の分析を開始した処理。 */
    ElliotAnalysisSource source;

    /** 準備待ち・分析失敗・終了足未取得・描画準備完了の区別。 */
    ElliotAnalysisOutcome outcome;

    /** 分析開始時に通常チャートのタイマー更新を使用している場合true。 */
    bool timerMode;

    /** 通常チャートのM1で期限判定と待機時の再試行を行う場合true。 */
    bool liveM1;

    /** 通常チャートのM5で両期間の順位・補正を同じ足の間だけ待つ場合true。 */
    bool liveM5;

    /** 補正の判定結果を待ち、判定後に波動を一度だけ描画する場合true。 */
    bool drawAfterDecision;

    /** 処理時間を計測する起点。マイクロ秒。 */
    ulong started;

    /** 一連の更新でログに残す呼出元名。 */
    string methodName;

    /** 分析開始時の表示足時刻。 */
    datetime startBarTime;

    /** 分析終了時の表示足時刻。未取得の場合は0。 */
    datetime endBarTime;

    /** 分析前に取得した通貨強弱と対象時刻。 */
    CurrencyStrengthExecutionInfo executionInfo;
};

#endif
