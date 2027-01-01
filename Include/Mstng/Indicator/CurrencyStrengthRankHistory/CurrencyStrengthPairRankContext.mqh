//+------------------------------------------------------------------+
//|                              CurrencyStrengthPairRankContext.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_CURRENCY_STRENGTH_PAIR_RANK_CONTEXT_MQH
#define MSTNG_CURRENCY_STRENGTH_PAIR_RANK_CONTEXT_MQH

#include <Mstng\Constant\Constant.mqh>
#include <Mstng\Constant\ConstantCurrency.mqh>
#include <Mstng\Draw\Chart\ChartRedrawRequest.mqh>
#include <Mstng\Draw\Strength\DrawCurrencyStrengthRankAndRibbon.mqh>
#include <Mstng\Log\Logger.mqh>
#include <Mstng\Strength\CurrencyStrengthCalculationProfile.mqh>
#include <Mstng\Strength\Rank\CurrencyStrengthDatabaseProfileResolver.mqh>
#include <Mstng\Strength\Rank\CurrencyStrengthHistoryTime.mqh>
#include <Mstng\Strength\Rank\CurrencyStrengthRankAndSignal.mqh>
#include <Mstng\Strength\Rank\CurrencyStrengthRankDatabaseProfile.mqh>
#include <Mstng\Strength\Rank\CurrencyStrengthRankPeriodUtil.mqh>
#include <Mstng\Util\Util.mqh>

/**
 * サブパネルへ表示する通貨強弱順位の期間。
 */
enum CurrencyStrengthRankPeriod {
    /** 長中期平均順位を表示する。 */
    CURRENCY_STRENGTH_RANK_PERIOD_LONG_MEDIUM = 0, // 長中期

    /** 中短期平均順位を表示する。 */
    CURRENCY_STRENGTH_RANK_PERIOD_MEDIUM_SHORT = 1 // 中短期
};

/**
 * 選択期間の通貨強弱順位による売買方向。
 *
 * 値は履歴リボンの強調色と同順位色の番号として使用する。
 */
enum CurrencyStrengthRankSignal {
    /** 基軸通貨の順位が上の場合。 */
    CURRENCY_STRENGTH_RANK_SIGNAL_BUY = 0,

    /** 決済通貨の順位が上の場合。 */
    CURRENCY_STRENGTH_RANK_SIGNAL_SELL = 1,

    /** 基軸通貨と決済通貨が同順位の場合。 */
    CURRENCY_STRENGTH_RANK_SIGNAL_NON = 2
};

/** 通常チャートのDB再読込間隔を60秒に固定する。M5新足時は即時再読込する。 */
const int refreshSeconds = 60;

/** 通常チャートで帯の表示・描画担当と描画失敗を再確認する間隔（秒）。 */
const int displayCheckSeconds = 10;

/** 履歴配列のメモリ確保時に追加する予備件数。M5足の1日分。 */
const int rankPointReserveCount = 288;

/** 順位方向の表示位置。 */
const double rankSignalDisplayPosition = -9.0;

/** 塗り領域、方向バー、帯と右上ラベルの順位差基準。方向に合う端順位は長中期の強調と、帯の長中期・中短期判定に使用する。 */
const int rankSignalHighlightDifference = 4;

/**
 * 通貨ペア順位履歴の設定、時刻変換、表示と検索の共有状態。
 */
class CurrencyStrengthPairRankContext {
public:
    /** 表示する順位。 */
    CurrencyStrengthRankPeriod periodMode;

    /** 履歴の表示日数（1～366日）。 */
    int displayDays;

    /** サブ画面の高さ（px・0＝指定なし）。 */
    int panelHeight;

    /** メインチャートに強弱帯を表示。 */
    bool showRibbon;

    /** 参照する履歴。 */
    CurrencyStrengthRankDatabaseProfile profile;

    /** 参照するスコアの計算方式。 */
    CurrencyStrengthVoteWeightMode weightMode;

    /** DBファイル名（年なし）。 */
    string fileName;

    /** 年別DBファイルを参照。 */
    bool splitByYear;

    /** MT5共通フォルダから読み込む。 */
    bool useCommonFolder;

    /** このインスタンスのラベルと帯の再描画要求をイベントごとにまとめる。 */
    ChartRedrawRequest chartRedrawRequest;

    /** 描画色が同じでも、帯詳細の参照順位や取得元を更新する必要がある場合true。 */
    bool rankRibbonTooltipDirty;

    /** ログ出力先。 */
    Logger logger;

    /** メインチャート下端のAND帯描画。 */
    DrawCurrencyStrengthRankAndRibbon *rankAndRibbonDraw;

    /** 初期化時に取得し、M5時刻変換で使用する秒数。 */
    int m5Seconds;

    /** 基軸通貨。 */
    string baseCurrency;

    /** 決済通貨。 */
    string quoteCurrency;

    /** 順位の取得元。 */
    string sourceMode;

    /** 同時表示時にAND帯の描画担当を識別するインジケータ名。 */
    string indicatorShortName;

    /**
     * 初回取得前と初期化失敗時の状態を設定する。
     */
    CurrencyStrengthPairRankContext() {
        this.rankRibbonTooltipDirty = false;
        this.rankAndRibbonDraw = NULL;
        this.m5Seconds = 0;
        this.baseCurrency = "";
        this.quoteCurrency = "";
        this.sourceMode = "";
        this.indicatorShortName = "";
    }

    /**
     * 選択中の順位期間を表示文字列へ変換する。
     *
     * @return Long-MediumまたはMedium-Short。
     */
    string getRankPeriodLabel() {
        return CurrencyStrengthRankPeriodUtil::label(this.periodMode == CURRENCY_STRENGTH_RANK_PERIOD_MEDIUM_SHORT);
    }

    /**
     * 選択中の順位期間をチャート表示用の日本語へ変換する。
     *
     * @return 長中期または中短期。
     */
    string getRankPeriodDisplayLabel() {
        return CurrencyStrengthRankPeriodUtil::displayLabel(this.periodMode == CURRENCY_STRENGTH_RANK_PERIOD_MEDIUM_SHORT);
    }

    /**
     * テスター用DBプロファイルを参照するか判定する。
     *
     * @param fromRuntimeTester ストラテジーテスターで実行中の場合true。
     * @return テスター用DBプロファイルを参照する場合true。
     */
    bool usesTesterDatabaseProfile(const bool fromRuntimeTester) {
        return CurrencyStrengthDatabaseProfileResolver::usesTester(this.profile, fromRuntimeTester);
    }

    /**
     * LIVE優先・TESTER補完プロファイルが選択されているか判定する。
     *
     * @return LIVE優先・TESTER補完の場合true。
     */
    bool usesLiveThenTesterDatabaseProfile() {
        return CurrencyStrengthDatabaseProfileResolver::prefersLive(this.profile);
    }

    /**
     * 現在時刻を超えないDB検索上限M5時刻を取得する。
     *
     * @param fromCurrentBarTime 現在チャートバーの開始時刻。
     * @return DB検索上限となるM5バー開始時刻。
     */
    datetime getTargetM5BarTime(const datetime fromCurrentBarTime) {
        return CurrencyStrengthHistoryTime::target(fromCurrentBarTime, this.m5Seconds);
    }

    /**
     * 表示開始M5時刻を取得する。
     *
     * @param fromTargetM5BarTime 表示終端となるM5バー時刻。
     * @return 表示開始M5時刻。
     */
    datetime getDisplayStartM5BarTime(const datetime fromTargetM5BarTime) {
        return CurrencyStrengthHistoryTime::displayStart(fromTargetM5BarTime, this.displayDays);
    }

    /**
     * 日時をM5バー開始時刻へ切り下げる。
     * M5の秒数は初期化時に取得した値を共用する。
     *
     * @param fromTime 切り下げ対象時刻。
     * @return M5バー開始時刻。
     */
    datetime floorToM5(const datetime fromTime) {
        return CurrencyStrengthHistoryTime::floorToM5(fromTime, this.m5Seconds);
    }

    /**
     * 選択期間の基軸通貨と決済通貨の順位から売買方向を取得する。
     *
     * @param fromBaseRank 基軸通貨の順位。
     * @param fromQuoteRank 決済通貨の順位。
     * @return BUY、SELLまたはNON。
     */
    CurrencyStrengthRankSignal getRankSignal(
        const int fromBaseRank,
        const int fromQuoteRank
    ) {
        int rankDifference = fromQuoteRank - fromBaseRank;

        if (rankDifference > 0) {
            return CURRENCY_STRENGTH_RANK_SIGNAL_BUY;
        }

        if (rankDifference < 0) {
            return CURRENCY_STRENGTH_RANK_SIGNAL_SELL;
        }

        return CURRENCY_STRENGTH_RANK_SIGNAL_NON;
    }

    /**
     * 選択期間の塗り・方向バー・◆に使用する共通強調条件を判定する。
     * 長中期は順位差または端順位、中短期は順位差だけを使用する。
     *
     * @param fromBaseRank 基軸通貨の順位。
     * @param fromQuoteRank 決済通貨の順位。
     * @return 強調対象の場合true。同順位と無効順位は対象外。
     */
    bool isRankSignalHighlighted(const int fromBaseRank, const int fromQuoteRank) {
        if (this.periodMode == CURRENCY_STRENGTH_RANK_PERIOD_LONG_MEDIUM) {
            return CurrencyStrengthRankAndSignal::getLongMediumDirection(
                fromBaseRank, fromQuoteRank, rankSignalHighlightDifference
            ) != 0;
        }

        if (fromBaseRank < 1 || fromBaseRank > 8
                || fromQuoteRank < 1 || fromQuoteRank > 8) {
            return false;
        }

        return MathAbs(fromQuoteRank - fromBaseRank) >= rankSignalHighlightDifference;
    }
};

#endif // MSTNG_CURRENCY_STRENGTH_PAIR_RANK_CONTEXT_MQH
