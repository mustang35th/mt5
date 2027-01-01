//+------------------------------------------------------------------+
//|                             CurrencyStrengthAllRankSelection.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_CURRENCY_STRENGTH_ALL_RANK_SELECTION_MQH
#define MSTNG_CURRENCY_STRENGTH_ALL_RANK_SELECTION_MQH

#include <Mstng\Strength\Rank\CurrencyStrengthAllRankHistoryProvider.mqh>
#include <Mstng\Strength\Rank\CurrencyStrengthHistoryTime.mqh>
#include <Mstng\Strength\Rank\CurrencyStrengthRankHistorySelection.mqh>

/**
 * 順位履歴のクリックと前後移動を通貨強弱パネルへ通知する。
 */
class CurrencyStrengthAllRankSelection {
public:
    /**
     * 初期化前の終了に備えて未使用にする。
     */
    CurrencyStrengthAllRankSelection() {
        rankHistorySourceId = 0;
    }

    /**
     * 前後移動に使う送信元を登録する。
     */
    bool initialize(CurrencyStrengthAllRankContext *fromContext, CurrencyStrengthAllRankHistoryProvider *fromProvider) {
        context = fromContext;
        provider = fromProvider;
        rankHistorySourceId = CurrencyStrengthRankHistoryNavigation::nextId();
        if (rankHistorySourceId == 0) {
            context.logger.error(__FUNCTION__, "rank history source ID allocation failed");

            return false;
        }

        return true;
    }

    /**
     * 同じ期間の複数パネルでも描画名が重複しないよう送信元IDを返す。
     */
    int sourceId() const { return rankHistorySourceId; }

    /**
     * 連携先に終了を通知する。
     */
    void shutdown() {
        if (rankHistorySourceId > 0) {
            EventChartCustom(ChartID(), CurrencyStrengthRankHistorySelection::sourceClosedEventId(),
                rankHistorySourceId, (double)context.weightMode, "CSRH_CLOSE");
            rankHistorySourceId = 0;
        }
    }

    /**
     * 自身のサブウィンドウのクリック時刻に一致する保存順位を送る。
     * 他の窓・未来・履歴欠損を最近傍の順位で補完せず、DBの追加検索もしない。
     */
    void sendRankHistorySelection(const int fromX, const int fromY) {
        int subWindow = -1;
        datetime clickedTime = 0;
        double clickedPrice = 0;
        if (!ChartXYToTimePrice(ChartID(), fromX, fromY, subWindow, clickedTime, clickedPrice)
                || subWindow <= 0 || subWindow != ChartWindowFind() || clickedTime <= 0) {
            return;
        }

        publishRankHistorySelection(context.floorToM5(clickedTime));
    }

    /**
     * 自身宛ての要求だけを受け、指定時刻より前／後の保存済み順位へ移動する。
     * キャッシュ更新で端へ達していた場合も同じ時刻を返してボタン状態を更新する。
     */
    void handleRankHistoryNavigation(const long fromTime, const double fromDirection,
            const string fromPayload) {
        string fields[];
        if (rankHistorySourceId <= 0 || !CurrencyStrengthHistoryTime::isM5Start(fromTime)
                || (fromDirection != -1 && fromDirection != 1)
                || StringSplit(fromPayload, '|', fields) != 3 || fields[0] != "CSRN1"
                || fields[1] != IntegerToString(rankHistorySourceId)) {
            return;
        }

        long requestId = StringToInteger(fields[2]);
        if (requestId <= 0 || requestId > 2147483647
                || fields[2] != StringFormat("%I64d", requestId)) {
            return;
        }

        datetime selectedTime = (datetime)fromTime;
        datetime adjacentTime = provider.adjacent(selectedTime, (int)fromDirection);
        if (adjacentTime > 0) {
            selectedTime = adjacentTime;
        }

        publishRankHistorySelection(selectedTime, (int)requestId);
    }

private:
    /** インスタンス共通の設定と計測先。 */
    CurrencyStrengthAllRankContext *context;

    /** 参照する順位履歴。 */
    CurrencyStrengthAllRankHistoryProvider *provider;

    /** 前後移動の送信元識別子。 */
    int rankHistorySourceId;

    /**
     * 選択時刻の保存順位と、キャッシュ内で前後に移動できる時刻を一括送信する。
     * fromRequestIdが0の場合は新規クリック、それ以外は対応する移動要求への応答。
     */
    void publishRankHistorySelection(const datetime fromTime, const int fromRequestId = 0) {
        CurrencyStrengthAllRankPoint point;
        point.reset();
        provider.readPoint(fromTime, point);
        datetime previousTime = provider.adjacent(fromTime, -1);
        datetime nextTime = provider.adjacent(fromTime, 1);

        string payload = CurrencyStrengthRankHistorySelection::encodeNavigation(
            point, rankHistorySourceId, fromTime, previousTime, nextTime);
        ushort eventId = CurrencyStrengthRankHistorySelection::eventId();
        double eventValue = (double)context.weightMode;
        if (fromRequestId > 0) {
            eventId = CurrencyStrengthRankHistorySelection::navigationReplyEventId();
            eventValue = (double)fromRequestId;
        }

        if (StringLen(payload) > 63 || !EventChartCustom(ChartID(), eventId,
                (long)fromTime, eventValue, payload)) {
            context.logger.error(__FUNCTION__, "rank history selection event failed");
        }
    }
};

#endif // MSTNG_CURRENCY_STRENGTH_ALL_RANK_SELECTION_MQH
