//+------------------------------------------------------------------+
//|                                  ZigZagElliotReportCsvWriter.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZIG_ZAG_ELLIOT_REPORT_CSV_WRITER_MQH
#define MSTNG_ZIG_ZAG_ELLIOT_REPORT_CSV_WRITER_MQH

#include <Mstng\Common\File\CsvFileWriter.mqh>
#include <Mstng\Log\Logger.mqh>

/**
 * 出力と件数検査が完了した分析CSVだけを指定ファイルに反映する。
 */
class ZigZagElliotReportCsvWriter {
public:
    /**
     * 同一チャートでの再実行や別チャートの出力と一時ファイルを分ける。
     */
    ZigZagElliotReportCsvWriter(
        const string fromFileName,
        const bool fromUseCommonFolder
    ) : writer("", fromUseCommonFolder, ",", false, true, "", CSV_FILE_WRITE_MODE_OVERWRITE) {
        this.fileName = fromFileName;
        this.commonFlag = 0;

        if (fromUseCommonFolder) {
            this.commonFlag = FILE_COMMON;
        }

        this.temporaryFileName = fromFileName
            + StringFormat(".%I64d.%I64u.tmp", ChartID(), GetMicrosecondCount());
        this.writer.setFileName(this.temporaryFileName);
    }

    /**
     * 中断時は未反映の一時ファイルだけを削除する。
     */
    ~ZigZagElliotReportCsvWriter() {
        this.writer.close();

        if (this.temporaryFileName != ""
                && FileIsExist(this.temporaryFileName, this.commonFlag)) {
            FileDelete(this.temporaryFileName, this.commonFlag);
        }
    }

    /**
     * ヘッダーを一時CSVへ出力する。
     */
    bool writeHeader(string &fromValues[]) {
        return this.writer.writeHeader(fromValues, false);
    }

    /**
     * 集計行を一時CSVへ出力する。
     */
    bool writeRow(string &fromValues[]) {
        return this.writer.writeRow(fromValues);
    }

    /**
     * 書込を終了し、同じフォルダ内で出力先を置換する。
     */
    bool commit(Logger &fromLogger) {
        this.writer.close();

        if (IsStopped() || this.temporaryFileName == "") {
            return false;
        }

        ResetLastError();

        if (!FileMove(
                this.temporaryFileName,
                this.commonFlag,
                this.fileName,
                FILE_REWRITE | this.commonFlag
            )) {
            int moveErrorCode = GetLastError();
            fromLogger.error(
                __FUNCTION__,
                StringFormat(
                    "CSV atomic replace failed. file=%s error=%d",
                    this.fileName,
                    moveErrorCode
                )
            );

            return false;
        }

        this.temporaryFileName = "";

        return true;
    }

private:
    /** 出力先のファイル名。 */
    string fileName;

    /** 反映前の一時ファイル名。 */
    string temporaryFileName;

    /** 共有フォルダ指定。 */
    int commonFlag;

    /** 一時CSVの書込先。 */
    CsvFileWriter writer;
};

#endif // MSTNG_ZIG_ZAG_ELLIOT_REPORT_CSV_WRITER_MQH
