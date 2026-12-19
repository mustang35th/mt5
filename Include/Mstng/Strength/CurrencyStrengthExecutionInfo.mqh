//+------------------------------------------------------------------+
//|                                CurrencyStrengthExecutionInfo.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#property copyright "Copyright 2026, MetaQuotes Ltd."
#property link      "https://www.mql5.com"
#property strict

#ifndef MSTNG_CURRENCY_STRENGTH_EXECUTION_INFO_MQH
#define MSTNG_CURRENCY_STRENGTH_EXECUTION_INFO_MQH

#include <Mstng\Strength\Rank\CurrencyStrengthPairRankInfo.mqh>
#include <Mstng\Strength\Rank\CurrencyStrengthRankGapDirectionInfo.mqh>
#include <Mstng\Strength\Rank\CurrencyStrengthRankInfo.mqh>

/**
 * 実行時通貨強弱情報の取得状態。
 */
enum ENUM_CURRENCY_STRENGTH_EXECUTION_STATUS {
    /** 取得処理に失敗した。 */
    CURRENCY_STRENGTH_EXECUTION_STATUS_ERROR = -1,

    /** まだ取得していない。 */
    CURRENCY_STRENGTH_EXECUTION_STATUS_NOT_QUERIED = 0,

    /** 対象年のデータベースファイルが存在しない。 */
    CURRENCY_STRENGTH_EXECUTION_STATUS_DATABASE_NOT_FOUND = 1,

    /** データベースは存在するが対象レコードが存在しない。 */
    CURRENCY_STRENGTH_EXECUTION_STATUS_RECORD_NOT_FOUND = 2,

    /** 対象レコードを取得した。 */
    CURRENCY_STRENGTH_EXECUTION_STATUS_FOUND = 3
};

/**
 * 1回の分析・売買判定で参照する通貨強弱順位を保持する。
 */
struct CurrencyStrengthExecutionInfo {
    /** 取得状態。 */
    ENUM_CURRENCY_STRENGTH_EXECUTION_STATUS status;

    /** 検索対象となるM5バー開始時刻。 */
    datetime targetM5BarTime;

    /** 検索対象となるM5バー開始時刻表示文字列。 */
    string targetM5BarTimeText;

    /** 集計ルール識別子。 */
    string calculationVersion;

    /** 取得した順位の集計実行モード。 */
    string sourceMode;

    /** 取得元データベースファイル名。 */
    string sourceFileName;

    /** 通貨ペア順位検索結果。 */
    CurrencyStrengthPairRankInfo pairRankInfo;

    /** 長中期の増減方向をエントリーフィルタとして使用する場合true。 */
    bool longMediumGapDirectionFilterEnabled;

    /** 中短期の増減方向をエントリーフィルタとして使用する場合true。 */
    bool mediumShortGapDirectionFilterEnabled;

    /** 長中期・中短期の増減方向をメールの参考情報へ表示する場合true。 */
    bool gapDirectionMailEnabled;

    /** 今回の分析と同じ現在順位を使った長中期増減情報。 */
    CurrencyStrengthRankGapDirectionInfo longMediumGapDirection;

    /** 今回の分析と同じ現在順位を使った中短期増減情報。 */
    CurrencyStrengthRankGapDirectionInfo mediumShortGapDirection;

    /** 同一集計に含まれる全通貨の順位。 */
    CurrencyStrengthRankInfo currencyRankInfos[8];

    /** 全通貨順位の格納件数。 */
    int currencyRankCount;

    /**
     * 全フィールドを未取得状態へ初期化する。
     */
    void reset() {
        this.status = CURRENCY_STRENGTH_EXECUTION_STATUS_NOT_QUERIED;
        this.targetM5BarTime = 0;
        this.targetM5BarTimeText = "";
        this.calculationVersion = "";
        this.sourceMode = "";
        this.sourceFileName = "";
        this.pairRankInfo.reset();
        this.longMediumGapDirectionFilterEnabled = false;
        this.mediumShortGapDirectionFilterEnabled = false;
        this.gapDirectionMailEnabled = false;
        this.longMediumGapDirection.reset();
        this.mediumShortGapDirection.reset();
        this.currencyRankCount = 0;

        for (int i = 0; i < 8; i++) {
            this.currencyRankInfos[i].reset();
        }
    }

    /**
     * 同一集計の全8通貨順位を保持しているか判定する。
     *
     * @return 8通貨すべての順位が有効な場合true。
     */
    bool hasAllCurrencyRanks() const {
        if (this.currencyRankCount != 8) {
            return false;
        }

        bool isBaseCurrencyFound = false;
        bool isQuoteCurrencyFound = false;

        for (int i = 0; i < this.currencyRankCount; i++) {
            if (!this.currencyRankInfos[i].isValid()) {
                return false;
            }

            if (this.currencyRankInfos[i].currencyName
                    == this.pairRankInfo.baseCurrency) {
                if (this.currencyRankInfos[i].longMediumTermAverageRank
                            != this.pairRankInfo
                                .baseLongMediumTermAverageRank
                        || this.currencyRankInfos[i]
                                .mediumShortTermAverageRank
                            != this.pairRankInfo
                                .baseMediumShortTermAverageRank) {
                    return false;
                }

                isBaseCurrencyFound = true;
            }

            if (this.currencyRankInfos[i].currencyName
                    == this.pairRankInfo.quoteCurrency) {
                if (this.currencyRankInfos[i].longMediumTermAverageRank
                            != this.pairRankInfo
                                .quoteLongMediumTermAverageRank
                        || this.currencyRankInfos[i]
                                .mediumShortTermAverageRank
                            != this.pairRankInfo
                                .quoteMediumShortTermAverageRank) {
                    return false;
                }

                isQuoteCurrencyFound = true;
            }

            for (int j = i + 1; j < this.currencyRankCount; j++) {
                if (this.currencyRankInfos[i].currencyName
                        == this.currencyRankInfos[j].currencyName) {
                    return false;
                }
            }
        }

        return isBaseCurrencyFound && isQuoteCurrencyFound;
    }

    /**
     * 通貨名と4種類の順位が売買判定に使用可能か判定する。
     *
     * @return 通貨名が設定済みで、全順位が1～8の場合true。
     */
    bool hasValidRanks() const {
        if (this.pairRankInfo.baseCurrency == ""
                || this.pairRankInfo.quoteCurrency == "") {
            return false;
        }

        if (this.pairRankInfo.baseLongMediumTermAverageRank < 1
                || this.pairRankInfo.baseLongMediumTermAverageRank > 8
                || this.pairRankInfo.baseMediumShortTermAverageRank < 1
                || this.pairRankInfo.baseMediumShortTermAverageRank > 8
                || this.pairRankInfo.quoteLongMediumTermAverageRank < 1
                || this.pairRankInfo.quoteLongMediumTermAverageRank > 8
                || this.pairRankInfo.quoteMediumShortTermAverageRank < 1
                || this.pairRankInfo.quoteMediumShortTermAverageRank > 8) {
            return false;
        }

        return true;
    }

    /**
     * 通常版H1の方向判定に必要な通貨名と長中期順位だけを検証する。
     */
    bool hasValidLongMediumRanks() const {
        return this.pairRankInfo.baseCurrency != "" && this.pairRankInfo.quoteCurrency != ""
            && this.pairRankInfo.baseCurrency != this.pairRankInfo.quoteCurrency
            && this.pairRankInfo.baseLongMediumTermAverageRank >= 1
            && this.pairRankInfo.baseLongMediumTermAverageRank <= 8
            && this.pairRankInfo.quoteLongMediumTermAverageRank >= 1
            && this.pairRankInfo.quoteLongMediumTermAverageRank <= 8;
    }

    /**
     * 中短期の欠損に依存せず、対象M5の長中期順位だけが揃っているか確認する。
     */
    bool isExactLongMediumM5Bar() const {
        return this.status == CURRENCY_STRENGTH_EXECUTION_STATUS_FOUND
            && this.hasValidLongMediumRanks() && this.targetM5BarTime > 0
            && this.pairRankInfo.m5BarTime == this.targetM5BarTime;
    }

    /**
     * 長中期順位で基軸通貨と決済通貨の強弱を比較する。同順位は一致としない。
     */
    bool isLongMediumDirectionAligned(const bool fromIsBuy) const {
        if (!this.isExactLongMediumM5Bar()) {
            return false;
        }

        if (fromIsBuy) {
            return this.pairRankInfo.baseLongMediumTermAverageRank < this.pairRankInfo.quoteLongMediumTermAverageRank;
        }

        return this.pairRankInfo.baseLongMediumTermAverageRank > this.pairRankInfo.quoteLongMediumTermAverageRank;
    }

    /**
     * M1の方向判定に必要な通貨名と中短期順位だけを検証する。
     */
    bool hasValidMediumShortRanks() const {
        return this.pairRankInfo.baseCurrency != "" && this.pairRankInfo.quoteCurrency != ""
            && this.pairRankInfo.baseCurrency != this.pairRankInfo.quoteCurrency
            && this.pairRankInfo.baseMediumShortTermAverageRank >= 1
            && this.pairRankInfo.baseMediumShortTermAverageRank <= 8
            && this.pairRankInfo.quoteMediumShortTermAverageRank >= 1
            && this.pairRankInfo.quoteMediumShortTermAverageRank <= 8;
    }

    /**
     * 長中期の欠損に依存せず、中短期の順位が対象M5と一致するか判定する。
     */
    bool isExactMediumShortM5Bar() const {
        return this.status == CURRENCY_STRENGTH_EXECUTION_STATUS_FOUND
            && this.hasValidMediumShortRanks() && this.targetM5BarTime > 0
            && this.pairRankInfo.m5BarTime == this.targetM5BarTime;
    }

    /**
     * 通常版・MonitorのM1で、評価する足に対応するM5枠の中短期順位が揃ったか確認する。
     * 同順位・逆方向も取得済みとして、方向の判定に進める。
     */
    bool hasMediumShortRanksAt(const datetime fromTargetM5BarTime) const {
        return this.targetM5BarTime == fromTargetM5BarTime && this.isExactMediumShortM5Bar();
    }

    /**
     * 同時刻の中短期順位だけで売買方向を確認する。同順位は一致としない。
     */
    bool isMediumShortDirectionAligned(const bool fromIsBuy) const {
        if (!this.isExactMediumShortM5Bar()) {
            return false;
        }

        if (fromIsBuy) {
            return this.pairRankInfo.baseMediumShortTermAverageRank
                < this.pairRankInfo.quoteMediumShortTermAverageRank;
        }

        return this.pairRankInfo.baseMediumShortTermAverageRank
            > this.pairRankInfo.quoteMediumShortTermAverageRank;
    }

    /**
     * 通貨強弱順位を取得済みか判定する。
     *
     * @return 取得済みの場合true。
     */
    bool isAvailable() const {
        return this.status == CURRENCY_STRENGTH_EXECUTION_STATUS_FOUND
            && this.hasValidRanks();
    }

    /**
     * 検索対象と取得レコードのM5バー時刻が一致するか判定する。
     *
     * @return 取得済みかつM5バー時刻が一致する場合true。
     */
    bool isExactM5Bar() const {
        return this.isAvailable()
            && this.pairRankInfo.m5BarTime == this.targetM5BarTime;
    }

    /**
     * M1の両期間モードで、現在順位と同じM5の長中期が逆行1の例外を満たすか確認する。
     * 中短期の増減、波動など他の条件は呼び出し側で判定する。
     */
    bool isM1LongMediumPullbackApplied(const bool fromIsBuy) const {
        return this.longMediumGapDirectionFilterEnabled && this.mediumShortGapDirectionFilterEnabled
            && this.longMediumGapDirection.targetM5BarTime == this.targetM5BarTime
            && this.longMediumGapDirection.isM1LongMediumPullbackAllowed(fromIsBuy)
            && this.isExactM5Bar()
            && this.longMediumGapDirection.currentGap == this.getLongMediumRankDifference();
    }

    /**
     * 長中期の増減条件を確認する。M1の両期間モードでは逆行1の例外も適用する。
     *
     * @param fromIsBuy BUYの判定である場合true。
     * @param fromAllowM1Pullback M1の長中期で逆行を許容する場合true。
     */
    bool isLongMediumGapDirectionMatched(const bool fromIsBuy, const bool fromAllowM1Pullback) const {
        if (!this.longMediumGapDirectionFilterEnabled) {
            return true;
        }

        if (!this.longMediumGapDirection.enabled
                || this.longMediumGapDirection.targetM5BarTime != this.targetM5BarTime) {
            return false;
        }

        return this.longMediumGapDirection.isMatched(fromIsBuy)
            || (fromAllowM1Pullback && this.isM1LongMediumPullbackApplied(fromIsBuy));
    }

    /**
     * 長中期平均順位の通貨ペア差を取得する。
     *
     * @return 決済通貨順位から基軸通貨順位を引いた値。未取得の場合0。
     */
    int getLongMediumRankDifference() const {
        if (!this.isAvailable()) {
            return 0;
        }

        return this.pairRankInfo.quoteLongMediumTermAverageRank
            - this.pairRankInfo.baseLongMediumTermAverageRank;
    }

    /**
     * 中短期平均順位の通貨ペア差を取得する。
     *
     * @return 決済通貨順位から基軸通貨順位を引いた値。未取得の場合0。
     */
    int getMediumShortRankDifference() const {
        if (!this.isAvailable()) {
            return 0;
        }

        return this.pairRankInfo.quoteMediumShortTermAverageRank
            - this.pairRankInfo.baseMediumShortTermAverageRank;
    }

    /**
     * 長中期と中短期の順位方向が売買方向と一致するか判定する。
     *
     * @param fromIsBuy 買い方向の場合true。
     * @return 両方の順位差が売買方向と一致する場合true。
     */
    bool isDirectionAligned(const bool fromIsBuy) const {
        if (!this.isAvailable()) {
            return false;
        }

        int longMediumDifference = this.getLongMediumRankDifference();
        int mediumShortDifference = this.getMediumShortRankDifference();

        if (fromIsBuy) {
            return longMediumDifference > 0 && mediumShortDifference > 0;
        }

        return longMediumDifference < 0 && mediumShortDifference < 0;
    }
};

#endif // MSTNG_CURRENCY_STRENGTH_EXECUTION_INFO_MQH
