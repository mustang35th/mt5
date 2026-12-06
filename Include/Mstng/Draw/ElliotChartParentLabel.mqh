//+------------------------------------------------------------------+
//|                                         ElliotChartParentLabel.mqh |
//+------------------------------------------------------------------+
#ifndef MSTNG_ELLIOT_CHART_PARENT_LABEL_MQH
#define MSTNG_ELLIOT_CHART_PARENT_LABEL_MQH

#include <Mstng\Draw\ElliotPanelParentAdapter.mqh>
#include <Mstng\Draw\ElliotParentDisplayRange.mqh>
#include <Mstng\Draw\ElliotTableFormatter.mqh>
#include <Mstng\Util\TimeUtil.mqh>

/**
 * 副次波の最後のポイントに追加する親FE・pipsの接尾文字列を作る。
 * 座標やオブジェクトは作成せず、パネルと同じ親区間計算を使う。
 */
class ElliotChartParentLabel {
public:
    /**
     * 親区間が確認できる最後の副次波ポイントにだけ追加情報を返す。
     * 元の波動情報は呼出し元が維持し、副次波なし・途中の点では変更しない。
     *
     * @param fromWave 描画対象の時間足の分析済みWave
     * @param fromPosition 対象ポイントの位置
     * @param fromRange 親情報の表示範囲
     * @param fromText 親情報の接尾文字列の反映先
     * @param fromTooltip 親区間の説明の反映先
     * @return 元の波動情報へ親情報を追加する場合true
     */
    static bool build(Wave *fromWave, const int fromPosition, const ElliotParentDisplayRange fromRange,
            string &fromText, string &fromTooltip) {
        fromText = "";
        fromTooltip = "";
        if (fromWave == NULL || !isElliotParentDisplayRangeValid(fromRange)
                || fromPosition < 1 || fromPosition >= fromWave.zigZagPointList.Total()) {
            return false;
        }

        if (fromRange != ELLIOT_PARENT_VISIBLE_RANGE && fromWave.index != 0) {
            return false;
        }

        if (fromRange == ELLIOT_PARENT_LATEST_POINT
                && fromPosition != fromWave.zigZagPointList.Total() - 1) {
            return false;
        }

        ZigZagPoint *point = fromWave.zigZagPointList.At(fromPosition);
        // 未設定の文字列も副次波なしとする。""との比較だけでは判定しない。
        if (point == NULL || StringLen(point.subElliotLabel) == 0) {
            return false;
        }

        // 同じ親番号の後続に副次波があれば、元情報だけを表示する。
        for (int i = fromPosition + 1; i < fromWave.zigZagPointList.Total(); i++) {
            ZigZagPoint *nextPoint = fromWave.zigZagPointList.At(i);
            if (nextPoint == NULL || nextPoint.elliotIndex != point.elliotIndex) {
                break;
            }

            if (StringLen(nextPoint.subElliotLabel) > 0) {
                return false;
            }
        }

        ElliotTableRowData row;
        row.clear();
        ElliotPanelParentAdapter::fillAt(fromWave, fromPosition, row);
        if (!row.hasParentWave) {
            return false;
        }

        string ratio = "FE?";
        string pips = DoubleToString(row.parentPipsDiff, 1);
        if (row.parentWaveIndex == 1 || row.parentWaveIndex % 2 == 0) {
            ratio = "FE—";
        } else if (row.hasParentRatio) {
            ratio = "FE" + DoubleToString(row.parentRatio, 1) + "%";
        }

        fromText = "［親 " + ratio + " / " + pips + "p］";
        fromTooltip = "現在の分析結果から再構成した親区間（対象ポイントまで）"
            + "\n" + ElliotTableFormatter::parentTooltip(row, fromWave.marketContext.digits);
        if (row.hasParentWave) {
            fromTooltip += "\n起点 SRV " + TimeUtil::formatYyyymmddhhmiss(row.parentStartTime)
                + "\n終点 SRV " + TimeUtil::formatYyyymmddhhmiss(row.parentEndTime);
            if (row.parentWaveIndex == 1 || row.parentWaveIndex % 2 == 0) {
                fromTooltip += "\nこの親波はFEの対象外。チャートにはFE—と値幅を表示";
            }
        }

        return true;
    }
};

#endif // MSTNG_ELLIOT_CHART_PARENT_LABEL_MQH
