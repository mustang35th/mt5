//+------------------------------------------------------------------+
//|                                                  EaRunEntity.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNGEACOMMON_PERSISTENCE_EARUNENTITY_MQH
#define MSTNGEACOMMON_PERSISTENCE_EARUNENTITY_MQH

/**
 * M5・M15・H1 EA共通のRunの保存スナップショット。
 * 任意文字列は空文字、任意正値は0、数量・損益はEMPTY_VALUEをNULLとして扱う。
 */
struct EaRunEntity {
    /** 主キー。 */
    long id;

    /** 起動ごとの一意ID。 */
    string runUid;

    /** 複数通貨EAの共通起動ID。単一通貨・旧Runは空文字。 */
    string sessionUid;

    /** 保存契約バージョン。 */
    int schemaVersion;

    /** LIVEまたはTESTER。 */
    string sourceMode;

    /** LIVEまたはTesterの実行コンテキストキー。 */
    string contextKey;

    /** 接続サーバー。 */
    string accountServer;

    /** 口座番号。 */
    long accountLogin;

    /** brokerシンボル名。 */
    string symbolName;

    /** EAの基準足。 */
    int timeFrame;

    /** Magic Number。 */
    string magicNumber;

    /** EAバージョン。 */
    string programVersion;

    /** エントリーおよびポジション管理ロジック世代。 */
    string strategyVersion;

    /** 分析計算世代。 */
    string analysisVersion;

    /** 分析結果へ影響する設定のCanonical Text。 */
    string analysisInputText;

    /** analysis_input_textのSHA-256。 */
    string analysisInputHash;

    /** 有効設定のCanonical Text。 */
    string configText;

    /** config_textのSHA-256。 */
    string configHash;

    /** TimeLocal()による起動時刻。 */
    long startedAt;

    /** TimeLocal()による終了時刻。 */
    long endedAt;

    /** 最終Lease更新時刻。 */
    long heartbeatAt;

    /** Lease失効時刻。 */
    long leaseExpiresAt;

    /** Run状態。 */
    string status;

    /** 終了または異常理由。通常は空文字。 */
    string errorText;

protected:
    /**
     * 起動時と再利用時に、各EAの基準足で未取得状態に戻す。
     */
    void resetFor(const ENUM_TIMEFRAMES fromTimeFrame) {
        this.id = 0;
        this.runUid = "";
        this.sessionUid = "";
        this.schemaVersion = 1;
        this.sourceMode = "";
        this.contextKey = "";
        this.accountServer = "";
        this.accountLogin = 0;
        this.symbolName = "";
        this.timeFrame = fromTimeFrame;
        this.magicNumber = "";
        this.programVersion = "";
        this.strategyVersion = "";
        this.analysisVersion = "";
        this.analysisInputText = "";
        this.analysisInputHash = "";
        this.configText = "";
        this.configHash = "";
        this.startedAt = 0;
        this.endedAt = 0;
        this.heartbeatAt = 0;
        this.leaseExpiresAt = 0;
        this.status = "";
        this.errorText = "";
    }
};

#endif
