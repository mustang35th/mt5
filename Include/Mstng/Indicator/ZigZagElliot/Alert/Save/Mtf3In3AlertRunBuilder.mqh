//+------------------------------------------------------------------+
//|                                       Mtf3In3AlertRunBuilder.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_INDICATOR_MTF3_IN3_ALERT_RUN_BUILDER_MQH
#define MSTNG_INDICATOR_MTF3_IN3_ALERT_RUN_BUILDER_MQH

#include <Mstng\Database\Entity\Alert\ZigZagElliotAlertRunEntity.mqh>
#include <Mstng\Elliot\Profile\ZigZagElliotVersion.mqh>
#include <Mstng\Indicator\ZigZagElliot\Alert\Policy\Mtf3In3StrategyVersion.mqh>
#include <Mstng\Indicator\ZigZagElliot\Alert\Save\Mtf3In3AlertRunInputBuilder.mqh>
#include <Mstng\Indicator\ZigZagElliot\Alert\Save\ZigZagElliotRunBuilder.mqh>
#include <Mstng\Indicator\ZigZagElliot\ZigZagElliotConfig.mqh>
#include <Mstng\Util\Util.mqh>

/**
 * 通常版アラートのRun情報を、適用済み設定と実行環境から組み立てる。
 * DB接続・保存は行わず、既存の識別子・版番号・設定書式を維持する。
 */
class Mtf3In3AlertRunBuilder {
public:
    /**
     * 出力先を初期化し、実行情報と入力設定のハッシュを設定する。
     *
     * @param fromConfig 呼出元で適用済みの設定。
     * @param fromTimeFrame 判定対象のチャート時間足。
     * @param fromEffectiveSaveStartTime 実行モードへ適用済みの保存開始日時。
     * @param fromRun 保存前のRun情報。以前のID・進捗等は初期化する。
     */
    static void build(const ZigZagElliotConfig &fromConfig, const ENUM_TIMEFRAMES fromTimeFrame,
            const datetime fromEffectiveSaveStartTime, ZigZagElliotAlertRunEntity &fromRun) {
        datetime localTime = TimeLocal();
        datetime marketTime = TimeCurrent();
        string inputText = Mtf3In3AlertRunInputBuilder::createInputText(fromConfig, fromTimeFrame, fromEffectiveSaveStartTime);

        ZigZagElliotRunBuilder::initialize(fromRun, localTime, marketTime, Util::isStrategyTester(), inputText);
        ZigZagElliotRunBuilder::applyAlertProfile(fromRun);
        applyProgramInformation(fromConfig, fromTimeFrame, fromRun);
    }

private:
    /**
     * 通常版またはList版のプログラム版と、判定条件に対応する戦略版を設定する。
     */
    static void applyProgramInformation(const ZigZagElliotConfig &fromConfig, const ENUM_TIMEFRAMES fromTimeFrame,
            ZigZagElliotAlertRunEntity &fromRun) {
        // 別名で組み込む既存の呼出元は従来の記録値を維持する。
        fromRun.programVersion = "1.62";
        if (fromRun.programName == "ZigZagElliot") {
            fromRun.programVersion = ZIGZAG_ELLIOT_PROGRAM_VERSION;
        } else if (fromRun.programName == "ZigZagElliotList") {
            fromRun.programVersion = ZIGZAG_ELLIOT_LIST_VERSION;
        }

        fromRun.strategyVersion = Mtf3In3StrategyVersion::resolve(fromConfig, fromTimeFrame);
    }
};

#endif
