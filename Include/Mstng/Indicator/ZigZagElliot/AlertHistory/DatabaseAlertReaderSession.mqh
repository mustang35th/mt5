//+------------------------------------------------------------------+
//|                                   DatabaseAlertReaderSession.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZZE_DATABASE_ALERT_READER_SESSION_MQH
#define MSTNG_ZZE_DATABASE_ALERT_READER_SESSION_MQH

#include <Mstng\Database\Query\ZigZagElliotAlertHistoryReader.mqh>
#include <Mstng\Indicator\ZigZagElliotAlertHistory\ZigZagElliotAlertHistoryConfig.mqh>
#include <Mstng\Log\Logger.mqh>

/**
 * 保存アラートの一覧・詳細で共有する読取接続と表示エラーの通知状態を管理する。
 */
class DatabaseAlertReaderSession {
public:
    /**
     * 初回読込まで接続しない。
     */
    DatabaseAlertReaderSession() {
        this.pinnedYear = -1;
        this.rangeYear = -1;
        this.readerConnected = false;
        this.lastError = "";
    }

    /**
     * 初回・失敗後だけ接続を開く。設定変更はinitializeで接続を解放してから反映する。
     */
    bool ensureReader(const ZigZagElliotAlertHistoryConfig &fromConfig, string &fromError) {
        fromError = "";
        if (this.readerConnected && this.openFile == fromConfig.databaseFileName) {
            return true;
        }

        this.openFile = fromConfig.databaseFileName;
        this.readerConnected = this.reader.open(fromConfig.databaseFileName, fromConfig.useCommonFolder, fromError);

        return this.readerConnected;
    }

    /**
     * 接続確認後の読込に使う。読取オブジェクトの所有権は移さない。
     */
    ZigZagElliotAlertHistoryReader *getReader() {
        return GetPointer(this.reader);
    }

    /**
     * 接続と列情報を解放する。再試行時の重複通知を防ぐためエラー状態は残す。
     */
    void closeReader() {
        this.reader.close();
        this.readerConnected = false;
    }

    /**
     * 復旧通知が必要な表示エラーがある場合true。
     */
    bool hasError() {
        return this.lastError != "";
    }

    /**
     * 一覧または詳細の表示成功を確定する。
     */
    void clearError() {
        this.lastError = "";
    }

    /**
     * 同じエラーを繰り返し記録せず、表示元のログ名を維持する。
     */
    void reportError(Logger &fromLogger, const string fromMethod, const string fromError) {
        if (this.lastError != fromError) {
            fromLogger.info(fromMethod, fromError);
            this.lastError = fromError;
        }
    }

    /** 指定Runの初回選択年。 */
    int pinnedYear;

    /** 差分照合を行った最新の対象年。 */
    int rangeYear;

private:
    /** 接続済みのDBファイル名。 */
    string openFile;

    /** 一覧・詳細で再利用する読取専用接続。トランザクションは各読込内で終了する。 */
    ZigZagElliotAlertHistoryReader reader;

    /** 読取接続の確立に成功し、まだ解放していない場合true。 */
    bool readerConnected;

    /** 重複ログを抑える直前のエラー。 */
    string lastError;
};

#endif // MSTNG_ZZE_DATABASE_ALERT_READER_SESSION_MQH
