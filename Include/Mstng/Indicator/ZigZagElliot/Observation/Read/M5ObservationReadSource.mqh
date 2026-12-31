//+------------------------------------------------------------------+
//|                                      M5ObservationReadSource.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_M5_OBSERVATION_READ_SOURCE_MQH
#define MSTNG_M5_OBSERVATION_READ_SOURCE_MQH

#include <Mstng\Indicator\ZigZagElliot\Chart\ZigZagElliotDisplaySource.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\M5ObservationYear.mqh>
#include <Mstng\Indicator\ZigZagElliot\ZigZagElliotConfig.mqh>

/**
 * 1回の観測読込に使用する参照先。設定Runと前回解決したRunを区別する。
 */
struct M5ObservationReadSource {
    /** 対象銘柄。 */
    string symbol;

    /** LIVEまたはTESTER。 */
    string mode;

    /** 参照サーバー。 */
    string server;

    /** 設定Run。0は最新の対象Runに追従する。 */
    long runId;

    /** 観測DBのファイル名。 */
    string fileName;

    /** 共通フォルダーを参照する場合true。 */
    bool useCommonFolder;

    /** 同じモードの補正DBのファイル名。 */
    string correctionFile;

    /**
     * 観測の紐付け照合と補正読込で同じ年を使用する。
     */
    void selectYear(const int fromYear) {
        this.fileName = M5ObservationYear::path(this.fileName, fromYear);
        this.correctionFile = M5ObservationYear::path(this.correctionFile, fromYear);
    }

    /**
     * 一覧と選択中の観測で、同じモードの観測DBと補正DBを参照する。
     * 設定Runの解決は一覧読込時に行い、ここでは設定値を保持する。
     */
    void prepare(const ZigZagElliotConfig &fromConfig, const string fromSymbol,
            const string fromMode, const string fromServer) {
        this.symbol = fromSymbol;
        this.mode = fromMode;
        this.server = fromServer;
        this.runId = fromConfig.m5ObservationDisplayRunId;
        this.fileName = fromConfig.m5ObservationDisplayFileName;
        this.useCommonFolder = fromConfig.m5ObservationDisplayUseCommonFolder;
        if (this.isTesterMode()) {
            this.correctionFile = fromConfig.correctionHistoryDatabaseFileName;
        } else {
            this.correctionFile = fromConfig.m5ObservationCorrectionLiveFileName;
        }
    }

    /**
     * 通常チャートでTESTERの保存観測を選んだ場合もテスター用の補正を参照する。
     */
    bool isTesterMode() const {
        return ZigZagElliotDisplaySource::isTesterMode(this.mode);
    }
};

#endif // MSTNG_M5_OBSERVATION_READ_SOURCE_MQH
