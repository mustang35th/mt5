//+------------------------------------------------------------------+
//|                                                  EaRunMapper.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNGEACOMMON_RUNTIME_EARUNMAPPER_MQH
#define MSTNGEACOMMON_RUNTIME_EARUNMAPPER_MQH

#include <Mstng\Elliot\Profile\ZigZagElliotAnalysisProfile.mqh>
#include <MstngEaCommon\Runtime\EaTextUtil.mqh>

/**
 * M5・M15・H1の実行設定と分析設定から初回保存用のRunを組み立てる。
 */
class EaRunMapper {
public:
    /**
     * 時間足別の初期値とバージョンを維持し、正本の設定文字列とハッシュを記録する。
     */
    template<typename RunEntity, typename Config>
    static void initialize(RunEntity &fromRun, const Config &fromConfig,
            const string fromProgramVersion, const string fromStrategyVersion) {
        fromRun.reset();
        fromRun.runUid = fromConfig.runUid;
        fromRun.sourceMode = fromConfig.sourceMode;
        fromRun.contextKey = fromConfig.contextKey;
        fromRun.accountServer = fromConfig.accountServer;
        fromRun.accountLogin = fromConfig.accountLogin;
        fromRun.symbolName = fromConfig.symbolName;
        fromRun.magicNumber = EaTextUtil::ticket(fromConfig.magicNumber);

        fromRun.programVersion = fromProgramVersion;
        fromRun.strategyVersion = fromStrategyVersion;
        fromRun.analysisVersion = ZigZagElliotAnalysisProfile::getAnalysisVersion();
        fromRun.analysisInputText = ZigZagElliotAnalysisProfile::createCanonicalText();
        fromRun.analysisInputHash = ZigZagElliotAnalysisProfile::createHash();
        fromRun.configText = fromConfig.createCanonicalText();
        fromRun.configHash = EaTextUtil::hash(fromRun.configText);
        fromRun.startedAt = TimeLocal();
    }
};

#endif
