//+------------------------------------------------------------------+
//|                                            EaOperationLogger.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNGEACOMMON_RUNTIME_EAOPERATIONLOGGER_MQH
#define MSTNGEACOMMON_RUNTIME_EAOPERATIONLOGGER_MQH

#include <Mstng\Log\Logger.mqh>
#include <MstngEaCommon\Runtime\EaTextUtil.mqh>

/**
 * 既存Loggerと、DB障害時にも利用できる追記専用運用ログ。
 */
class EaOperationLogger {
public:
    /**
     * 初期化前の終了処理ではファイルへ書き込まない。
     */
    EaOperationLogger() {
        this.identity = "";
        this.fileName = "";
    }

    /**
     * 各EAの取引ログ名を維持し、ERROR以外は従来どおりINFOとして記録する。
     */
    void writeTradeLog(const string fromMethod, const string fromLevel, const string fromMessage) {
        if (fromLevel == "ERROR") {
            this.error(fromMethod, fromMessage);
        } else {
            this.info(fromMethod, fromMessage);
        }
    }

    /**
     * 通常の状態変更を記録する。
     */
    void info(const string fromMethod, const string fromMessage) {
        this.logger.info(fromMethod, fromMessage);
        this.append("INFO", fromMethod, fromMessage);
    }

    /**
     * 判定拒否・保存失敗を記録する。
     */
    void error(const string fromMethod, const string fromMessage) {
        this.logger.error(fromMethod, fromMessage);
        this.append("ERROR", fromMethod, fromMessage);
    }

    /**
     * 通常時は出力しない診断情報を渡す。
     */
    void debug(const string fromMethod, const string fromMessage) {
        this.logger.debug(fromMethod, fromMessage);
    }

protected:
    /**
     * 出力先を初期化する。ファイルは出力時だけ開く。
     */
    void initializeFor(const string fromEaName, const ENUM_TIMEFRAMES fromTimeFrame,
            const string fromSymbol, const ulong fromMagic, const string fromRunUid) {
        this.logger.setSymbolNameAndTimeFrame(fromSymbol, fromTimeFrame);
        this.logger.setLevel(LOG_INFO);
        this.identity = fromSymbol + "|" + EaTextUtil::ticket(fromMagic) + "|" + fromRunUid;

        string directory = "Mstng" + fromEaName;
        this.appendMethod = fromEaName + "OperationLogger.append";
        this.fileName = directory + "\\Logs\\" + fromRunUid + ".log";
        FolderCreate(directory, FILE_COMMON);
        FolderCreate(directory + "\\Logs", FILE_COMMON);
    }

private:
    /** ファイル操作失敗時に出力するEA別の従来のメソッド名。 */
    string appendMethod;

    /** 既存形式のターミナルログ。 */
    Logger logger;

    /** 実行識別情報。 */
    string identity;

    /** Common内の追記先。 */
    string fileName;

    /**
     * DBに依存せず1行追記し、直ちにハンドルを閉じる。
     */
    void append(const string fromLevel, const string fromMethod, const string fromMessage) {
        if (this.fileName == "") {
            return;
        }

        int fileHandle = FileOpen(this.fileName,
            FILE_READ | FILE_WRITE | FILE_TXT | FILE_ANSI | FILE_COMMON | FILE_SHARE_READ,
            0, CP_UTF8);
        if (fileHandle == INVALID_HANDLE) {
            this.logger.error(this.appendMethod, "LOG_UNAVAILABLE: " + this.fileName);
            return;
        }

        FileSeek(fileHandle, 0, SEEK_END);
        string record = TimeToString(TimeLocal(), TIME_DATE | TIME_SECONDS)
            + " [" + fromLevel + "] " + this.identity + " " + fromMethod + ": " + fromMessage + "\r\n";
        if (FileWriteString(fileHandle, record) == 0) {
            this.logger.error(this.appendMethod, "LOG_WRITE_FAILED");
        }

        FileFlush(fileHandle);
        FileClose(fileHandle);
    }
};

#endif
