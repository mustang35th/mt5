//+------------------------------------------------------------------+
//|                                 ZigZagElliotOutcomeRunSource.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZIG_ZAG_ELLIOT_OUTCOME_RUN_SOURCE_MQH
#define MSTNG_ZIG_ZAG_ELLIOT_OUTCOME_RUN_SOURCE_MQH

/**
 * エントリー評価とH1推移研究で共有するRun識別情報と分析元の記録。
 */
struct ZigZagElliotOutcomeRunSource {
    /** レコードID。 */
    long id;

    /** 同じ条件の再実行を識別するキー。 */
    string runKey;

    /** 参照元 DBファイル名。 */
    string sourceDatabaseFileName;

    /** 参照元 Run ID。 */
    long sourceRunId;

    /** 参照元 Run UID。 */
    string sourceRunUid;

    /** 参照元実行モード。 */
    string sourceMode;

    /** 参照元取引サーバー。 */
    string sourceServer;

    /** 参照元口座ログイン番号。 */
    long sourceLogin;

    /** 参照元プログラム名。 */
    string sourceProgramName;

    /** 参照元プログラムバージョン。 */
    string sourceProgramVersion;

    /** 参照元戦略名。 */
    string sourceStrategy;

    /** 参照元戦略バージョン。 */
    string sourceStrategyVersion;

    /** 参照元分析バージョン。 */
    string sourceAnalysisVersion;

    /** 参照元分析設定Hash。 */
    string sourceAnalysisInputHash;

    /** 参照元プログラム入力Hash。 */
    string sourceInputHash;

    /** 参照元テスター開始時刻。 */
    datetime sourceTesterFrom;

    /** 参照元テスター終了時刻。 */
    datetime sourceTesterTo;

    /** 参照元テスターモデル。 */
    string sourceTesterModel;

    /**
     * Run識別情報と分析元の全項目を初期化する。
     */
    void resetSource() {
        this.id = 0;
        this.runKey = "";
        this.sourceDatabaseFileName = "";
        this.sourceRunId = 0;
        this.sourceRunUid = "";
        this.sourceMode = "";
        this.sourceServer = "";
        this.sourceLogin = 0;
        this.sourceProgramName = "";
        this.sourceProgramVersion = "";
        this.sourceStrategy = "";
        this.sourceStrategyVersion = "";
        this.sourceAnalysisVersion = "";
        this.sourceAnalysisInputHash = "";
        this.sourceInputHash = "";
        this.sourceTesterFrom = 0;
        this.sourceTesterTo = 0;
        this.sourceTesterModel = "";
    }

    /**
     * 分析ごとに作成したRunキーを保持し、分析元16項目を転記する。
     */
    template<typename RunInfo>
    void setSource(const string fromDatabaseFileName, const RunInfo &fromInfo) {
        this.sourceDatabaseFileName = fromDatabaseFileName;
        this.sourceRunId = fromInfo.runId;
        this.sourceRunUid = fromInfo.runUid;
        this.sourceMode = fromInfo.sourceMode;
        this.sourceServer = fromInfo.sourceServer;
        this.sourceLogin = fromInfo.sourceLogin;
        this.sourceProgramName = fromInfo.programName;
        this.sourceProgramVersion = fromInfo.programVersion;
        this.sourceStrategy = fromInfo.strategy;
        this.sourceStrategyVersion = fromInfo.strategyVersion;
        this.sourceAnalysisVersion = fromInfo.analysisVersion;
        this.sourceAnalysisInputHash = fromInfo.analysisInputHash;
        this.sourceInputHash = fromInfo.inputHash;
        this.sourceTesterFrom = fromInfo.testerFrom;
        this.sourceTesterTo = fromInfo.testerTo;
        this.sourceTesterModel = fromInfo.testerModel;
    }
};

#endif // MSTNG_ZIG_ZAG_ELLIOT_OUTCOME_RUN_SOURCE_MQH
