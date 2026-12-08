//+------------------------------------------------------------------+
//|                                      ElliotPanelParentAdapter.mqh |
//+------------------------------------------------------------------+
#ifndef MSTNG_DRAW_ELLIOT_PANEL_PARENT_ADAPTER_MQH
#define MSTNG_DRAW_ELLIOT_PANEL_PARENT_ADAPTER_MQH

#include <Mstng\Draw\ElliotTableRowData.mqh>
#include <Mstng\Elliot\ElliotParentWaveCalculator.mqh>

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
     */
    static void fillAt(Wave *fromWave, const int fromEndPosition, ElliotTableRowData &fromRow) {
        ElliotParentWaveData parent;
        ElliotParentWaveCalculator::fillAt(fromWave, fromEndPosition, parent);
        fromRow.hasParentWave = parent.hasParentWave;
        fromRow.parentInfoStatus = "UNAVAILABLE";
        if (parent.hasParentWave) {
            fromRow.parentInfoStatus = "AVAILABLE";
        }

        fromRow.hasParentRatio = parent.hasParentRatio;
        fromRow.parentWaveIndex = parent.parentWaveIndex;
        fromRow.parentWaveLabel = parent.parentWaveLabel;
        fromRow.parentIsUptrend = parent.parentIsUptrend;
        fromRow.parentStartTime = parent.parentStartTime;
        fromRow.parentEndTime = parent.parentEndTime;
        fromRow.parentStartRate = parent.parentStartRate;
        fromRow.parentEndRate = parent.parentEndRate;
        fromRow.parentPipsDiff = parent.parentPipsDiff;
        fromRow.parentRatio = parent.parentRatio;
    }
};

#endif // MSTNG_DRAW_ELLIOT_PANEL_PARENT_ADAPTER_MQH
