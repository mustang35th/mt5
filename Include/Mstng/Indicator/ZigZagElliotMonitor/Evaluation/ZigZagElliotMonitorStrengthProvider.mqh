//+------------------------------------------------------------------+
//|                          ZigZagElliotMonitorStrengthProvider.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZIGZAG_ELLIOT_MONITOR_STRENGTH_PROVIDER_MQH
#define MSTNG_ZIGZAG_ELLIOT_MONITOR_STRENGTH_PROVIDER_MQH

#include <Mstng\Common\MarketContext.mqh>
#include <Mstng\Database\Service\CurrencyStrengthExecutionInfoProvider.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\M5BarTime.mqh>
#include <Mstng\Indicator\ZigZagElliot\Strength\CurrencyStrengthGapDirectionUpdater.mqh>
#include <Mstng\Indicator\ZigZagElliot\Strength\CurrencyStrengthProviderFactory.mqh>
#include <Mstng\Indicator\ZigZagElliot\Strength\ZigZagElliotEntryRanks.mqh>
#include <Mstng\Indicator\ZigZagElliot\ZigZagElliotConfig.mqh>
#include <Mstng\Strength\Rank\CurrencyStrengthRankGapDirectionProvider.mqh>

/**
 * 1通貨の現在順位と、参考表示用の両期間の増減を既存の取得方式で読み取る。
 * 描画、DB作成・保存、メール送信は行わない。
 */
class ZigZagElliotMonitorStrengthProvider {
public:
    /**
     * 所有する取得先を未作成状態にする。
     */
    ZigZagElliotMonitorStrengthProvider() {
        this.executionProvider = NULL;
        this.ownsExecutionProvider = false;
        this.gapProvider = NULL;
    }

    /**
     * 所有する接続と履歴キャッシュを解放する。
     */
    ~ZigZagElliotMonitorStrengthProvider() {
        this.close();
    }

    /**
     * 実際のシンボルの通貨属性と、通常版のDB設定を保持する。
     *
     * @param fromSharedProvider 評価器から借用する現在順位取得先。省略時は自分で所有する。
     * @return 必要な取得先を作成できた場合true。
     */
    bool initialize(MarketContext &fromMarketContext, ZigZagElliotConfig &fromConfig,
            CurrencyStrengthExecutionInfoProvider *fromSharedProvider = NULL) {
        this.close();
        this.marketContext = fromMarketContext;
        CurrencyStrengthPairInfo pair;
        pair.load(fromMarketContext.symbolName);
        if (fromMarketContext.symbolName == "" || !pair.isDistinctPair()
                || fromConfig.currencyStrengthDatabaseFileName == "") {
            return false;
        }

        CurrencyStrengthReadSettings settings;
        settings.initialize(fromConfig);
        this.executionProvider = fromSharedProvider;
        this.ownsExecutionProvider = fromSharedProvider == NULL;
        if (this.ownsExecutionProvider) {
            this.executionProvider = CurrencyStrengthProviderFactory::createExecution(
                settings, CURRENCY_STRENGTH_RANK_QUERY_MODE_EXACT, false);
        }

        this.gapProvider = CurrencyStrengthProviderFactory::createGap(settings, pair, false);
        if (this.executionProvider == NULL) {
            this.close();

            return false;
        }

        return true;
    }

    /**
     * 固定したM5時刻の順位を取得し、参考表示用に両期間の増減を付加する。
     * 増減の不明・取得待ちはエントリー判定を止めない。
     *
     * @param fromTargetM5BarTime 今回の監視足評価に固定したM5開始時刻。
     * @param fromInfo 取得状態を含む結果の値コピー。
     * @return 有効な現在順位が対象M5時刻と一致した場合true。
     */
    bool load(const datetime fromTargetM5BarTime, CurrencyStrengthExecutionInfo &fromInfo) {
        fromInfo.reset();
        fromInfo.targetM5BarTime = fromTargetM5BarTime;
        if (this.executionProvider == NULL
                || !M5BarTime::isBarTime(fromTargetM5BarTime)) {
            fromInfo.status = CURRENCY_STRENGTH_EXECUTION_STATUS_ERROR;

            return false;
        }

        this.executionProvider.load(this.marketContext, fromTargetM5BarTime, fromInfo,
            ZigZagElliotEntryRanks::mediumShortOnly(_Period), false, ZigZagElliotEntryRanks::retryIncomplete(_Period));
        fromInfo.longMediumGapDirectionFilterEnabled = false;
        fromInfo.mediumShortGapDirectionFilterEnabled = false;
        fromInfo.gapDirectionMailEnabled = false;
        if (!ZigZagElliotEntryRanks::hasRanksAt(fromInfo, _Period, fromTargetM5BarTime)) {
            return false;
        }

        if (this.gapProvider != NULL) {
            CurrencyStrengthGapDirectionUpdater::loadDirections(fromInfo, this.gapProvider, true);
        }

        return true;
    }

    /**
     * 作成済みの取得先だけを解放する。
     */
    void close() {
        if (this.gapProvider != NULL) {
            delete this.gapProvider;
            this.gapProvider = NULL;
        }

        if (this.executionProvider != NULL && this.ownsExecutionProvider) {
            delete this.executionProvider;
        }

        this.executionProvider = NULL;
        this.ownsExecutionProvider = false;
    }

private:
    /** 通貨属性の参照と現在順位取得に使う市場コンテキスト。 */
    MarketContext marketContext;

    /** 現在順位の読み取り専用取得先。共有時は評価器からの借用。 */
    CurrencyStrengthExecutionInfoProvider *executionProvider;

    /** 現在順位の取得先を自分で作成・所有する場合true。 */
    bool ownsExecutionProvider;

    /** 両期間で共用する増減履歴の読み取り先。 */
    CurrencyStrengthRankGapDirectionProvider *gapProvider;
};

#endif // MSTNG_ZIGZAG_ELLIOT_MONITOR_STRENGTH_PROVIDER_MQH
