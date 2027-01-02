//+------------------------------------------------------------------+
//|                                           ZigZagElliotConfig.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#property copyright "Copyright 2026, MetaQuotes Ltd."
#property link      "https://www.mql5.com"

#ifndef MSTNG_INDICATOR_ZIGZAG_ELLIOT_CONFIG_MQH
#define MSTNG_INDICATOR_ZIGZAG_ELLIOT_CONFIG_MQH

#include <Mstng\Common\H1RangeWarning.mqh>
#include <Mstng\Database\CurrencyStrengthDatabaseDefaults.mqh>
#include <Mstng\Database\ZigZagElliotDatabaseDefaults.mqh>
#include <Mstng\Draw\Wave\ElliotParentDisplayRange.mqh>
#include <Mstng\ExpertAdvisor\Entry\Mtf3In3H1Policy.mqh>
#include <Mstng\ExpertAdvisor\H1\H1DirectionAlignmentMode.mqh>
#include <Mstng\ExpertAdvisor\H1\H1Ema200ConfirmationMode.mqh>
#include <Mstng\ExpertAdvisor\H1\H1W1ConfirmationMode.mqh>
#include <Mstng\Indicator\ZigZagElliot\Chart\ElliotHigherTimeFrameDisplayCount.mqh>
#include <Mstng\Strength\CurrencyStrengthCalculationProfile.mqh>
#include <Mstng\Strength\Rank\CurrencyStrengthRankDatabaseProfile.mqh>

/**
 * 通常チャートへ表示する保存Runの対象。
 */
enum ZigZagElliotDatabaseAlertRunScope {
    DATABASE_ALERT_RUN_SELECTED = 0, // 指定Run／最新Run
    DATABASE_ALERT_RUN_ALL = 1       // 期間内の全Run
};

/**
 * M1エントリーで順位差の増減を判定する集計期間。
 */
enum M1CurrencyStrengthGapDirectionMode {
    M1_CURRENCY_STRENGTH_GAP_OFF = 0,          // OFF（順位方向一致のみ）
    M1_CURRENCY_STRENGTH_GAP_MEDIUM_SHORT = 1, // 中短期
    M1_CURRENCY_STRENGTH_GAP_BOTH = 2          // 両方（長中期・中短期）
};

/**
 * 現在足自身を除く上位足のZigZag追加点上限。
 */
enum ZigZagElliotAddedPointLimit {
    ZZE_ADDED_POINT_UNLIMITED = -1, // 無制限（従来）
    ZZE_ADDED_POINT_NONE = 0,       // 0足
    ZZE_ADDED_POINT_ONE = 1,        // 1足
    ZZE_ADDED_POINT_TWO = 2         // 2足
};

/**
 * ZigZagElliotインジケータの設定を保持するクラス。
 */
class ZigZagElliotConfig {
public:
    /** Mail内容を検証用ファイルへ出力する場合true。 */
    bool mailValidationFileEnabled;

    /** MTF_3in3アラート検証CSVを出力する場合true。 */
    bool mtf3In3AlertCsvEnabled;

    /** テスターでElliott分析CSVを出力する場合true。 */
    bool testerAnalysisCsvEnabled;

    /** MTF_3in3アラートをデータベースへ保存する場合true。 */
    bool mtf3In3AlertDatabaseEnabled;

    /** MTF_3in3アラートデータベースファイル名。 */
    string mtf3In3AlertDatabaseFileName;

    /** LIVEのAlert DB分割開始年。0は固定DB。 */
    int alertFirstYear;

    /** MTF_3in3アラートデータベースで共通フォルダを使用する場合true。 */
    bool mtf3In3AlertDatabaseUseCommonFolder;

    /** テスターのAlert DB保存開始サーバー時刻。0は日時制限なし。 */
    datetime mtf3In3AlertTesterSaveStartTime;

    /** M5テスターの補正検証を専用DBへ保存する場合true。 */
    bool correctionHistoryEnabled;

    /** TESTERの補正保存・閲覧用DBのファイル名。 */
    string correctionHistoryDatabaseFileName;

    /** LIVEのM5保存観測と比較する補正DBのファイル名。 */
    string m5ObservationCorrectionLiveFileName;

    /** M5・M15・H1に保存済みDBアラートを表示する場合true。 */
    bool databaseAlertDisplayEnabled;

    /** 表示対象Run。0は最初に一致した最新Runを保持する。 */
    long databaseAlertDisplayRunId;

    /** 指定または最新の一Runか、期間内の全Runか。 */
    ZigZagElliotDatabaseAlertRunScope databaseAlertDisplayRunScope;

    /** 表示開始サーバー日付。0は制限なし。 */
    datetime databaseAlertDisplayStartDate;

    /** 表示終了サーバー日付。当日を含み0は制限なし。 */
    datetime databaseAlertDisplayEndDate;

    /** DB表示をENTRY成立だけに絞る場合true。 */
    bool databaseAlertDisplayEntryOnly;

    /** M1・M5・M15・H1・H4・D1チャートへ保存済みM5観測を表示する場合true。 */
    bool m5ObservationDisplayEnabled;

    /** 表示用のM5観測DBファイル名。 */
    string m5ObservationDisplayFileName;

    /** M5観測DBを共通フォルダから読む場合true。 */
    bool m5ObservationDisplayUseCommonFolder;

    /** 通常チャートでTESTERのM5観測を読む場合true。 */
    bool m5ObservationDisplayTesterData;

    /** 表示するM5観測Run。0は一致する最新Runへ読込ごとに追従する。 */
    long m5ObservationDisplayRunId;

    /** LIVE保存観測をサーバー年別に参照する。 */
    bool m5ObservationYearly;

    /** 年別フォルダーを使用する最初の年。 */
    int m5ObservationFirstYear;

    /** 年別化前の直下DBを参照する。 */
    bool m5ObservationReadLegacy;

    /** 通常版とM1 Monitorで実測EMA200に基づく最大2足の補正ルールを使用する。 */
    bool useIndicatorDirectionCorrection;

    /** H1はD1・H4、M15はD1・H4・H1の方向補正を使用する場合true。 */
    bool h1DirectionCorrectionEnabled;

    /** M1でM5の元方向一致を必須にし、D1・H4・H1・M15の方向補正を使用する場合true。 */
    bool m1DirectionCorrectionEnabled;

    /** 通常版とMonitorの判定比較用ログを出力する場合true。 */
    bool decisionLogEnabled;

    /** 通常版とMonitorで判定するD1から直上足までの追加点上限。 */
    ZigZagElliotAddedPointLimit higherAddedPointLimit;

    /** 通常版H1でD1～H1の方向とH1の主波（1・3・5）を判定する。 */
    bool h1D1ToH1EntryPolicyEnabled;

    /** 従来条件でMN1方向とW1 EMA200の両方を必須にする場合true。 */
    bool h1Mn1AndW1Ema200Required;

    /** H4の波番号を制限する場合true。従来条件では第5波の構造も確認する。 */
    bool h1H4WaveRestrictionEnabled;

    /** 通常版M5でMN1方向とW1 EMA200の両方を必須にする場合true。 */
    bool m5Mn1AndW1Ema200Required;

    /** 通常版M5でD1～M5の方向とH4・H1のEMA200を判定する。 */
    bool m5D1ToM5EntryPolicyEnabled;

    /** H1表示波ごとのエントリー回数制限を使用する場合true。 */
    bool h1DisplayWaveEntryLimitEnabled;

    /** 通常版M15でD1～M15の方向とH1・M15の主波を判定する。Listは従来条件を維持する。 */
    bool m15D1ToM15EntryPolicyEnabled;

    /** M15エントリーで使用するH4のFE上限（%）。0は制限なし。 */
    double m15H4MaxFibonacciExpansionPercent;

    /** M15エントリーで使用するH1のFE上限（%）。0は制限なし。 */
    double m15H1MaxFibonacciExpansionPercent;

    /** 従来のM15でJPY建て50pips・その他25pipsのEMA200距離上限を使用する場合true。 */
    bool m15CurrencyEma200DistanceEnabled;

    /** H1エントリーで使用するW1確認モード。 */
    H1W1ConfirmationMode h1W1ConfirmationMode;

    /** H1エントリーで使用する方向一致モード。 */
    H1DirectionAlignmentMode h1DirectionAlignmentMode;

    /** H1エントリーで使用するEMA200確認モード。 */
    H1Ema200ConfirmationMode h1Ema200ConfirmationMode;

    /** 通貨強弱を利用する場合true。 */
    bool currencyStrengthEnabled;

    /** 通貨強弱をエントリー条件として使用する場合true。 */
    bool currencyStrengthEntryFilterEnabled;

    /** 従来のM15で長中期だけの順位差2以上または方向に合う1位・8位を使用する場合true。 */
    bool m15LongMediumCurrencyStrengthEnabled;

    /** 通常版M5の順位差基準。長中期・中短期はそれぞれ方向に合う1位・8位でも通過。 */
    int m5CurrencyStrengthMinimumRankDifference;

    /** M5の長中期順位差に直近増減方向の一致を要求する場合true。 */
    bool m5LongMediumGapDirectionEnabled;

    /** M15の長中期順位差にM5履歴での直近増減方向一致を要求する場合true。 */
    bool m15LongMediumGapDirectionEnabled;

    /** M1で順位差の増減を判定する集計期間。 */
    M1CurrencyStrengthGapDirectionMode m1CurrencyStrengthGapDirectionMode;

    /** 判定の有効化とは独立して、両期間の増減をメールに表示する場合true。 */
    bool currencyStrengthGapMailEnabled;

    /** 通貨強弱順位パネルを表示する場合true。 */
    bool currencyStrengthRankVisible;

    /** 通常版チャートに両期間の順位差増減帯を表示する場合true。 */
    bool currencyStrengthRankDeltaBandVisible;

    /** 価格・時計・通貨強弱・操作ボタンで共用する右端からの余白。 */
    int currencyStrengthRankPanelXDistance;

    /** 通貨強弱情報の再取得間隔秒。 */
    int currencyStrengthRefreshSeconds;

    /** 通貨強弱DB参照プロファイル。 */
    CurrencyStrengthRankDatabaseProfile currencyStrengthDatabaseProfile;

    /** 通貨強弱の投票ウェイト方式。 */
    CurrencyStrengthVoteWeightMode currencyStrengthVoteWeightMode;

    /** 通貨強弱DBファイル名。 */
    string currencyStrengthDatabaseFileName;

    /** 通貨強弱DBを年単位で分割する場合true。 */
    bool currencyStrengthDatabaseSplitByYear;

    /** 通貨強弱DBで共通フォルダを使用する場合true。 */
    bool currencyStrengthDatabaseUseCommonFolder;

    /** 現在足・上位足の副次波に各時間足の親波情報を添える場合true。 */
    bool elliotParentInfoVisible;

    /** 親情報を表示する波動の範囲。 */
    ElliotParentDisplayRange elliotParentDisplayRange;

    /** チャートへ波動ラベルを表示する上位時間足数。 */
    ElliotHigherTimeFrameDisplayCount elliotHigherTimeFrameDisplayCount;

    /** 新規ENTRYとDB表示対象の保存済みENTRYへ縦線を表示する場合true。 */
    bool entryVerticalLineEnabled;

    /** 保存パネルから現在へ自動復帰する無操作秒数。0は無効。 */
    int savedPanelAutoReturnSeconds;

    /** H1値幅の同方向エントリー注意を表示する場合true。条件除外には使わない。 */
    bool h1RangeWarningEnabled;

    /** H1値幅注意の閾値方式。 */
    H1RangeWarningMode h1RangeWarningMode;

    /** H1値幅注意の閾値。JPY換算pips。 */
    double h1RangeWarningJpyPips;

    /**
     * デフォルト設定で初期化する。
     */
    ZigZagElliotConfig() {
        this.initializeAlertDefaults();
        this.initializeDatabaseDefaults();
        this.initializeObservationDefaults();
        this.initializeEntryDefaults();
        this.initializeStrengthDefaults();
        this.initializeDisplayDefaults();
    }

    /**
     * H1・M15の判定とRun設定が一致するように共通条件と明示したAND設定を適用する。
     */
    void applyH1EntryPolicy() {
        this.h1W1ConfirmationMode = Mtf3In3H1Policy::getW1ConfirmationMode(
            this.h1Mn1AndW1Ema200Required
        );
        this.h1DirectionAlignmentMode = Mtf3In3H1Policy::getDirectionAlignmentMode(
            this.h1Mn1AndW1Ema200Required
        );
        this.h1Ema200ConfirmationMode = Mtf3In3H1Policy::getEma200ConfirmationMode();
    }

    /**
     * 保存DBアラートを表示できる時間足か判定する。
     */
    static bool supportsDatabaseAlertDisplay(const ENUM_TIMEFRAMES fromTimeFrame) {
        return fromTimeFrame == PERIOD_M1 || fromTimeFrame == PERIOD_M5
            || fromTimeFrame == PERIOD_M15 || fromTimeFrame == PERIOD_H1;
    }

    /**
     * 保存M5観測を表示できる時間足か判定する。
     */
    static bool supportsM5ObservationDisplay(const ENUM_TIMEFRAMES fromTimeFrame) {
        return fromTimeFrame == PERIOD_M1 || fromTimeFrame == PERIOD_M5 || fromTimeFrame == PERIOD_M15
            || fromTimeFrame == PERIOD_H1 || fromTimeFrame == PERIOD_H4 || fromTimeFrame == PERIOD_D1;
    }

    /**
     * 通貨強弱のエントリー条件が有効な対象足で、長中期の増減条件を使用する。
     */
    bool isLongMediumGapDirectionEnabled(const ENUM_TIMEFRAMES fromTimeFrame) const {
        if (!this.currencyStrengthEnabled || !this.currencyStrengthEntryFilterEnabled) {
            return false;
        }

        if (fromTimeFrame == PERIOD_M5) {
            return !this.m5D1ToM5EntryPolicyEnabled && this.m5LongMediumGapDirectionEnabled;
        }

        if (fromTimeFrame == PERIOD_M15) {
            return this.m15LongMediumGapDirectionEnabled;
        }

        if (fromTimeFrame == PERIOD_M1) {
            return this.m1CurrencyStrengthGapDirectionMode == M1_CURRENCY_STRENGTH_GAP_BOTH;
        }

        return false;
    }

    /**
     * M1の中短期または両方モードで、中短期の増減条件を使用する。
     */
    bool isMediumShortGapDirectionEnabled(const ENUM_TIMEFRAMES fromTimeFrame) const {
        if (!this.currencyStrengthEnabled || !this.currencyStrengthEntryFilterEnabled
                || fromTimeFrame != PERIOD_M1) {
            return false;
        }

        return this.m1CurrencyStrengthGapDirectionMode == M1_CURRENCY_STRENGTH_GAP_MEDIUM_SHORT
            || this.m1CurrencyStrengthGapDirectionMode == M1_CURRENCY_STRENGTH_GAP_BOTH;
    }

    /**
     * いずれかの期間の増減条件を使用する場合に、判定時刻固定とデータ待機を行う。
     */
    bool isGapDirectionEnabled(const ENUM_TIMEFRAMES fromTimeFrame) const {
        return this.isLongMediumGapDirectionEnabled(fromTimeFrame)
            || this.isMediumShortGapDirectionEnabled(fromTimeFrame);
    }

private:
    /**
     * H1値幅注意と通知・CSV出力を初期化する。
     */
    void initializeAlertDefaults() {
        this.h1RangeWarningEnabled = false;
        this.h1RangeWarningMode = H1_RANGE_WARNING_P75;
        this.h1RangeWarningJpyPips = 100.0;
        this.mailValidationFileEnabled = false;
        this.mtf3In3AlertCsvEnabled = false;
        this.testerAnalysisCsvEnabled = false;
    }

    /**
     * アラート・補正の保存先とDBアラート表示を初期化する。
     */
    void initializeDatabaseDefaults() {
        this.mtf3In3AlertDatabaseEnabled = false;
        this.mtf3In3AlertDatabaseFileName =
            ZZE_DATABASE_ALERT;
        this.alertFirstYear = 0;
        this.mtf3In3AlertDatabaseUseCommonFolder = true;
        this.mtf3In3AlertTesterSaveStartTime = 0;
        this.correctionHistoryEnabled = false;
        this.correctionHistoryDatabaseFileName = ZZE_DATABASE_CORRECTION_TEST;
        this.databaseAlertDisplayEnabled = false;
        this.databaseAlertDisplayRunId = 0;
        this.databaseAlertDisplayRunScope = DATABASE_ALERT_RUN_SELECTED;
        this.databaseAlertDisplayStartDate = 0;
        this.databaseAlertDisplayEndDate = 0;
        this.databaseAlertDisplayEntryOnly = false;
    }

    /**
     * 保存M5観測の表示と補正DBの参照先を初期化する。
     */
    void initializeObservationDefaults() {
        this.m5ObservationDisplayEnabled = false;
        this.m5ObservationDisplayFileName = ZZE_DATABASE_M5_OBSERVATION;
        this.m5ObservationDisplayUseCommonFolder = true;
        this.m5ObservationDisplayTesterData = false;
        this.m5ObservationDisplayRunId = 0;
        this.m5ObservationYearly = ZZE_DATABASE_YEARLY;
        this.m5ObservationFirstYear = ZZE_DATABASE_FIRST_YEAR;
        this.m5ObservationReadLegacy = true;
        this.m5ObservationCorrectionLiveFileName = ZZE_DATABASE_CORRECTION_LIVE;
    }

    /**
     * 波動・EMA200・方向補正と通貨強弱の判定条件を初期化する。
     */
    void initializeEntryDefaults() {
        this.useIndicatorDirectionCorrection = false;
        this.h1DirectionCorrectionEnabled = false;
        this.m1DirectionCorrectionEnabled = false;
        this.decisionLogEnabled = false;
        this.higherAddedPointLimit = ZZE_ADDED_POINT_UNLIMITED;
        this.h1D1ToH1EntryPolicyEnabled = false;
        this.h1Mn1AndW1Ema200Required = false;
        this.h1H4WaveRestrictionEnabled = true;
        this.m5Mn1AndW1Ema200Required = false;
        this.m5D1ToM5EntryPolicyEnabled = false;
        this.h1DisplayWaveEntryLimitEnabled = false;
        this.m15D1ToM15EntryPolicyEnabled = false;
        this.m15H4MaxFibonacciExpansionPercent = 161.8;
        this.m15H1MaxFibonacciExpansionPercent = 161.8;
        this.m15CurrencyEma200DistanceEnabled = false;
        this.applyH1EntryPolicy();
        this.currencyStrengthEnabled = true;
        this.currencyStrengthEntryFilterEnabled = false;
        this.m15LongMediumCurrencyStrengthEnabled = false;
        this.m5CurrencyStrengthMinimumRankDifference = 4;
        this.m5LongMediumGapDirectionEnabled = false;
        this.m15LongMediumGapDirectionEnabled = false;
        this.m1CurrencyStrengthGapDirectionMode = M1_CURRENCY_STRENGTH_GAP_OFF;
        this.currencyStrengthGapMailEnabled = false;
    }

    /**
     * 通貨強弱の表示・更新間隔と参照DBを初期化する。
     */
    void initializeStrengthDefaults() {
        this.currencyStrengthRankVisible = true;
        this.currencyStrengthRankDeltaBandVisible = false;
        this.currencyStrengthRankPanelXDistance = 5;
        this.currencyStrengthRefreshSeconds = 15;
        this.currencyStrengthDatabaseProfile =
            CURRENCY_STRENGTH_RANK_DATABASE_PROFILE_LIVE_THEN_TESTER;
        this.currencyStrengthVoteWeightMode =
            CURRENCY_STRENGTH_VOTE_WEIGHT_WEIGHTED;
        this.currencyStrengthDatabaseFileName = CURRENCY_STRENGTH_DATABASE_FILE;
        this.currencyStrengthDatabaseSplitByYear = CURRENCY_STRENGTH_DATABASE_SPLIT_BY_YEAR;
        this.currencyStrengthDatabaseUseCommonFolder = true;
    }

    /**
     * 波動ラベル・縦線と保存パネルの自動復帰を初期化する。
     */
    void initializeDisplayDefaults() {
        this.elliotParentInfoVisible = true;
        this.elliotParentDisplayRange = ELLIOT_PARENT_VISIBLE_RANGE;
        this.elliotHigherTimeFrameDisplayCount =
            ELLIOT_HIGHER_TIME_FRAME_DISPLAY_THREE;
        this.entryVerticalLineEnabled = false;
        this.savedPanelAutoReturnSeconds = 60;
    }
};

#endif // MSTNG_INDICATOR_ZIGZAG_ELLIOT_CONFIG_MQH
