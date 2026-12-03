//+------------------------------------------------------------------+
//|                                    ZigZagElliotObjectCleanup.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZIGZAG_ELLIOT_OBJECT_CLEANUP_MQH
#define MSTNG_ZIGZAG_ELLIOT_OBJECT_CLEANUP_MQH

#include <Mstng\Constant\Constant.mqh>
#include <Mstng\Draw\DrawChartRedrawBatch.mqh>
#include <Mstng\Draw\DrawWaveObjectCache.mqh>
#include <Mstng\Draw\DrawZigZagElliotEntryLines.mqh>
#include <Mstng\Draw\DrawZigZagLineCache.mqh>
#include <Mstng\Indicator\ZigZagElliot\DatabaseAlertDisplayController.mqh>

/**
 * チャート終了時に残ったZigZagElliotの所有オブジェクトを削除する。
 * 各Controllerの解放後に呼び、固定名・接頭辞による最終削除を一箇所にまとめる。
 */
class ZigZagElliotObjectCleanup {
public:
    /**
     * 初期化失敗や異常終了で残ったオブジェクトを、従来と同じ範囲・順序で削除する。
     */
    static void clear() {
        DatabaseAlertDisplayController::cleanupOrphanedObjects(false);
        DrawZigZagElliotEntryLines::clear();
        ObjectsDeleteAll(0, Constant::PREFIX, 0, -1);
        ObjectsDeleteAll(0, DrawZigZagLineCache::getPrefix(), 0, -1);
        ObjectsDeleteAll(0, DrawWaveObjectCache::getPrefix(), 0, -1);

        string prefixSuffixes[] = {
            "ZigZagElliotRound", "ZigZagElliotInfo", "ArrowMTF_3in3",
            "CurrencyStrengthPairRank", "Ema200Label", "JapanTimeAxis",
            "ZigZagElliotProcessingTime", "TextMTF_3in3"
        };
        for (int i = 0; i < ArraySize(prefixSuffixes); i++) {
            ObjectsDeleteAll(0, Constant::PREFIX_FIXED + prefixSuffixes[i], 0, -1);
        }

        string buttonSuffixes[] = {
            "ElliotInfoButton", "ElliotInfoModeButton", "ElliotVerticalFitButton"
        };
        for (int i = 0; i < ArraySize(buttonSuffixes); i++) {
            ObjectDelete(0, Constant::PREFIX_FIXED + buttonSuffixes[i]);
        }

        DrawChartRedrawBatch::request();
    }
};

#endif
