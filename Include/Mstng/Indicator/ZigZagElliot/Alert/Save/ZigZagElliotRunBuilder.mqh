//+------------------------------------------------------------------+
//|                                       ZigZagElliotRunBuilder.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZIG_ZAG_ELLIOT_RUN_BUILDER_MQH
#define MSTNG_ZIG_ZAG_ELLIOT_RUN_BUILDER_MQH

#include <Mstng\Database\Entity\Alert\ZigZagElliotAlertRunEntity.mqh>
#include <Mstng\Elliot\Profile\ZigZagElliotAnalysisProfile.mqh>
#include <Mstng\Util\TextHashUtil.mqh>
#include <Mstng\Util\TimeUtil.mqh>

/**
 * 通常版・List版・観測版のRunに共通する実行元と入力設定を記録する。
 * 時刻は各呼出元が入力文字列の生成前に取得した値を使う。
 */
class ZigZagElliotRunBuilder {
public:
    /**
     * 以前のRunをクリアし、同じ起動時刻から識別子と表示日時を生成する。
     */
    static void initialize(ZigZagElliotAlertRunEntity &fromRun, const datetime fromLocalTime,
            const datetime fromMarketTime, const bool fromTester, const string fromInputText) {
        ZeroMemory(fromRun);
        fromRun.runUid = StringFormat(
            "%s_%I64u_%I64d",
            TimeUtil::formatYyyymmddhhmiss(fromLocalTime),
            GetTickCount64(),
            ChartID()
        );
        fromRun.sourceMode = "LIVE";
        if (fromTester) {
            fromRun.sourceMode = "TESTER";
        }

        fromRun.source = "ZIGZAG_ELLIOT";
        fromRun.programName = MQLInfoString(MQL_PROGRAM_NAME);
        fromRun.analysisVersion = ZigZagElliotAnalysisProfile::getAnalysisVersion();
        applyEnvironment(fromRun);
        applyInputSettings(fromInputText, fromRun);
        applyTimestamps(fromLocalTime, fromMarketTime, fromRun);
    }

    /**
     * 通常版とList版のアラート用スキーマと分析設定を適用する。
     */
    static void applyAlertProfile(ZigZagElliotAlertRunEntity &fromRun) {
        fromRun.schemaVersion = 10;
        fromRun.strategy = "MTF_3in3";
        fromRun.analysisInputText = ZigZagElliotAnalysisProfile::createCanonicalText();
        fromRun.analysisInputHash = ZigZagElliotAnalysisProfile::createHash();
    }

private:
    /**
     * 口座・チャート・端末を記録し、未取得のテスター条件を初期化する。
     */
    static void applyEnvironment(ZigZagElliotAlertRunEntity &fromRun) {
        fromRun.sourceServer = AccountInfoString(ACCOUNT_SERVER);
        fromRun.sourceLogin = (long)AccountInfoInteger(ACCOUNT_LOGIN);
        fromRun.sourceChartId = ChartID();
        fromRun.terminalBuild =
            (int)TerminalInfoInteger(TERMINAL_BUILD);

        fromRun.testerFrom = 0;
        fromRun.testerTo = 0;
        fromRun.testerModel = "";
    }

    /**
     * 同じ入力設定文字列を保存とハッシュ計算に使う。
     */
    static void applyInputSettings(const string fromInputText, ZigZagElliotAlertRunEntity &fromRun) {
        fromRun.inputText = fromInputText;
        fromRun.inputHash = TextHashUtil::createFnv1a64(fromInputText);
    }

    /**
     * 開始時に取得したローカル時刻とサーバー時刻から日時と表示文字列を設定する。
     */
    static void applyTimestamps(const datetime fromLocalTime, const datetime fromMarketTime,
            ZigZagElliotAlertRunEntity &fromRun) {
        fromRun.startedAt = fromLocalTime;
        fromRun.startedAtText =
            TimeUtil::formatYyyymmddhhmiss(fromLocalTime);
        fromRun.marketStartedAt = fromMarketTime;
        fromRun.marketStartedAtText =
            TimeUtil::formatYyyymmddhhmiss(fromMarketTime);
        fromRun.createdAt = fromLocalTime;
        fromRun.createdAtText = fromRun.startedAtText;
    }
};

#endif // MSTNG_ZIG_ZAG_ELLIOT_RUN_BUILDER_MQH
