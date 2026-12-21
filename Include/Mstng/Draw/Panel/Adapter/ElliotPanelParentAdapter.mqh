//+------------------------------------------------------------------+
//|                                     ElliotPanelParentAdapter.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DRAW_ELLIOT_PANEL_PARENT_ADAPTER_MQH
#define MSTNG_DRAW_ELLIOT_PANEL_PARENT_ADAPTER_MQH

#include <Mstng\Draw\Panel\Table\ElliotTableRowData.mqh>
#include <Mstng\Elliot\Parent\ElliotParentWaveCalculator.mqh>

/**
 * 同じ主波番号のポイント群を一つの親区間として、パネル・チャートの親情報を作る。
 * 最終結果で破棄される再カウント作業列に依存せず、分析結果は変更しない。
 */
class ElliotPanelParentAdapter {
public:
    /**
     * 最新点の親区間と比較元の親区間から、値幅とF/FEを取得する。
     * 親1は比率対象外。基準区間の欠落・ゼロ幅は未取得として保持する。
     */
    static void fill(Wave *fromWave, ElliotTableRowData &fromRow) {
        int endPosition = -1;
        if (fromWave != NULL) {
            endPosition = fromWave.zigZagPointList.Total() - 1;
        }

        fillAt(fromWave, endPosition, fromRow);
    }

    /**
     * 指定した終点までの親区間を取得する。後続ポイントの値は参照しない。
     *
     * @param fromWave 分析済みのWave
     * @param fromEndPosition 親区間の終点位置
     * @param fromRow 親情報の反映先
     * @param fromAllowAddedEnd 2足補正後の同一足内の追加点を許可する。
     */
    static void fillAt(Wave *fromWave, const int fromEndPosition, ElliotTableRowData &fromRow,
            const bool fromAllowAddedEnd = false) {
        ElliotParentWaveData parent;
        ElliotParentWaveCalculator::fillAt(fromWave, fromEndPosition, parent, fromAllowAddedEnd);

        string status = "UNAVAILABLE";
        if (parent.hasParentWave) {
            status = "AVAILABLE";
        }

        fillValues(parent, status, parent.hasParentWave, parent.hasParentRatio, fromRow);
    }

    /**
     * 現在・保存アラート・保存観測で共通の親波情報を転記する。
     * 取得状態と比率の有無は各データの判定を引き継ぎ、未記録と区別する。
     */
    template<typename ParentSource>
    static void fillValues(const ParentSource &fromSource, const string fromStatus,
            const bool fromHasParent, const bool fromHasRatio, ElliotTableRowData &fromRow) {
        fromRow.hasParentWave = fromHasParent;
        fromRow.parentInfoStatus = fromStatus;
        fromRow.hasParentRatio = fromHasRatio;
        fromRow.parentWaveIndex = fromSource.parentWaveIndex;
        fromRow.parentWaveLabel = fromSource.parentWaveLabel;
        fromRow.parentIsUptrend = fromSource.parentIsUptrend;
        fromRow.parentStartTime = fromSource.parentStartTime;
        fromRow.parentEndTime = fromSource.parentEndTime;
        fromRow.parentStartRate = fromSource.parentStartRate;
        fromRow.parentEndRate = fromSource.parentEndRate;
        fromRow.parentPipsDiff = fromSource.parentPipsDiff;
        fromRow.parentRatio = fromSource.parentRatio;
    }
};

#endif // MSTNG_DRAW_ELLIOT_PANEL_PARENT_ADAPTER_MQH
