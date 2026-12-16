//+------------------------------------------------------------------+
//|                                        ElliotPointListCopier.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#property copyright "Copyright 2026, MetaQuotes Ltd."
#property link      "https://www.mql5.com"

#ifndef MSTNG_ELLIOT_POINT_LIST_COPIER_MQH
#define MSTNG_ELLIOT_POINT_LIST_COPIER_MQH

#include <Arrays\ArrayObj.mqh>
#include <Mstng\Elliot\ZigZag\ZigZagPoint.mqh>

/**
 * ポイント複製・追加の結果。呼び出し元で用途別の失敗理由へ変換する。
 */
enum ElliotPointCopyResult {
    elliotPointCopySuccess = 0,
    elliotPointCopyInvalidSource,
    elliotPointCopyCloneFailed,
    elliotPointCopyAddFailed
};

/**
 * ポイントの複製と一覧への追加を行うクラス。
 *
 * 元ポイントと既存の一覧要素は変更しない。追加成功時は複製を一覧へ渡し、
 * 追加失敗時は未追加の複製だけを解放する。一覧全体の破棄は呼び出し元で行う。
 */
class ElliotPointListCopier {
public:
    /**
     * 既存のclone仕様でポイントを複製し、一覧の末尾へ追加する。
     *
     * @param fromPoint 複製元ポイント
     * @param toPointList 追加先一覧
     * @return 複製・追加の結果
     */
    ElliotPointCopyResult appendClone(
        ZigZagPoint *fromPoint,
        CArrayObj &toPointList
    ) {
        return this.appendPoint(fromPoint, false, toPointList);
    }

    /**
     * 3Wave継続用に旧分析値を初期化した複製を一覧の末尾へ追加する。
     *
     * @param fromPoint 複製元ポイント
     * @param toPointList 追加先一覧
     * @return 複製・追加の結果
     */
    ElliotPointCopyResult appendContinuationAnchor(
        ZigZagPoint *fromPoint,
        CArrayObj &toPointList
    ) {
        return this.appendPoint(fromPoint, true, toPointList);
    }

private:
    /**
     * 複製・必要な初期化・追加と、追加失敗時の解放を行う。
     *
     * @param fromPoint 複製元ポイント
     * @param fromResetAnalysis 3Wave継続用の分析値初期化を行う場合true
     * @param toPointList 追加先一覧
     * @return 複製・追加の結果
     */
    ElliotPointCopyResult appendPoint(
        ZigZagPoint *fromPoint,
        const bool fromResetAnalysis,
        CArrayObj &toPointList
    ) {
        if (CheckPointer(fromPoint) == POINTER_INVALID) {
            return elliotPointCopyInvalidSource;
        }

        ZigZagPoint *clonedPoint = fromPoint.clone();

        if (clonedPoint == NULL) {
            return elliotPointCopyCloneFailed;
        }

        if (fromResetAnalysis) {
            this.resetContinuationAnchorAnalysis(clonedPoint);
        }

        if (!toPointList.Add(clonedPoint)) {
            delete clonedPoint;

            return elliotPointCopyAddFailed;
        }

        return elliotPointCopySuccess;
    }

    /**
     * 再構築前のWaveに由来する分析値をアンカーから消去する。
     *
     * @param fromPoint 初期化対象アンカー
     */
    void resetContinuationAnchorAnalysis(ZigZagPoint *fromPoint) {
        fromPoint.waveBarsFromStart = 0;
        fromPoint.pipsDiff = 0;
        fromPoint.fibonacciPercent = 0;
        fromPoint.fiboDepthZone = FIBO_DEPTH_UNKNOWN;
        fromPoint.fiboDepthZoneLabel = "";
        fromPoint.fibonacciExpansionPercent = 0;
        fromPoint.isElliotAlphabet = false;
        fromPoint.elliotIndex = 0;
        fromPoint.elliotLabel = "";
        fromPoint.subElliotIndex = 0;
        fromPoint.subElliotLabel = "";
        fromPoint.orgElliotIndex = 0;
        fromPoint.orgElliotLabel = "";
        fromPoint.parentWave = NULL;
    }

};

#endif
