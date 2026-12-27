//+------------------------------------------------------------------+
//|                                              ElliotPanelData.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DRAW_ELLIOT_PANEL_DATA_MQH
#define MSTNG_DRAW_ELLIOT_PANEL_DATA_MQH

#include <Mstng\Draw\Panel\Table\ElliotTableRowData.mqh>

/**
 * 共通パネルへ渡す一時間足の一覧・詳細・追加指標を保持する。
 * 分析結果と保存値の取得処理には依存しない。
 */
struct ElliotPanelFrame {
    /** 選択状態を保持する時間足。 */
    int timeFrame;

    /** 共通5列の表示値。 */
    ElliotTableRowData row;

    /** ポイントのサーバー時刻。未取得は0。 */
    datetime pointTime;

    /** ポイントの日本時刻。未取得は0。 */
    datetime pointJstTime;

    /** ライブ値動きの計算値を補足するツールチップ。 */
    string movementTooltip;

    /** 取得済みレートによるJPY換算pipsの表示文字列。 */
    string jpyPipsText;

    /** 現在換算・保存時換算の取得状態・レート・時刻。 */
    string jpyPipsTooltip;

    /** 追加指標数。最大8項目。 */
    int extraCount;

    /** 追加指標の項目名。 */
    string extraLabels[8];

    /** 追加指標の表示値。 */
    string extraValues[8];

    /** 追加指標の文字色。 */
    color extraColors[8];

    /**
     * 未取得状態で初期化する。
     */
    ElliotPanelFrame() {
        this.clear();
    }

    /**
     * 詳細と追加指標を未取得状態へ戻す。
     */
    void clear() {
        this.timeFrame = PERIOD_CURRENT;
        this.row.clear();
        this.pointTime = 0;
        this.pointJstTime = 0;
        this.movementTooltip = "";
        this.jpyPipsText = "—";
        this.jpyPipsTooltip = "JPY換算：未記録";
        this.extraCount = 0;
        for (int i = 0; i < 8; i++) {
            this.extraLabels[i] = "";
            this.extraValues[i] = "";
            this.extraColors[i] = clrSilver;
        }
    }
};

/**
 * 一集計期間の通貨順位と順位差を表示用に保持する。
 */
struct ElliotPanelStrengthPeriod {
    /** 両通貨の順位が有効な場合true。 */
    bool valid;

    /** 直前M5との比較が有効な場合true。 */
    bool comparable;

    /** 基軸通貨順位。 */
    int baseRank;

    /** 決済通貨順位。 */
    int quoteRank;

    /** 決済通貨順位から基軸通貨順位を引いた値。 */
    int gap;

    /** 直前M5からの順位差の増減。 */
    int delta;

    /**
     * 未取得状態で初期化する。
     */
    ElliotPanelStrengthPeriod() {
        this.clear();
    }

    /**
     * 有効状態と比較状態を解除する。
     */
    void clear() {
        this.valid = false;
        this.comparable = false;
        this.baseRank = 0;
        this.quoteRank = 0;
        this.gap = 0;
        this.delta = 0;
    }
};

/**
 * 現在値または保存履歴の取得元を明示した通貨強弱表示データ。
 */
struct ElliotPanelStrength {
    /** 通貨強弱の参照設定が有効な場合true。 */
    bool enabled;

    /** 現在値・同M5履歴と参照方式を示す見出し。 */
    string title;

    /** 取得元と時刻の補足。 */
    string tooltip;

    /** 取得済み・未記録などの状態。 */
    string status;

    /** 基軸通貨名。 */
    string baseCurrency;

    /** 決済通貨名。 */
    string quoteCurrency;

    /** 長中期の順位。 */
    ElliotPanelStrengthPeriod longMedium;

    /** 中短期の順位。 */
    ElliotPanelStrengthPeriod mediumShort;

    /**
     * 未取得状態で初期化する。
     */
    ElliotPanelStrength() {
        this.clear();
    }

    /**
     * 取得元と順位を未取得へ戻す。
     */
    void clear() {
        this.enabled = false;
        this.title = "通貨強弱";
        this.tooltip = "";
        this.status = "未記録";
        this.baseCurrency = "";
        this.quoteCurrency = "";
        this.longMedium.clear();
        this.mediumShort.clear();
    }
};

/**
 * 一枚の共通パネルへ渡す表示内容。
 * 選択・開閉状態は含めず、パネル側が現在値と保存値を別々に保持する。
 */
struct ElliotPanelData {
    /** 見出しの指定。空の場合は現在・保存の標準見出し。 */
    string title;

    /** 現在値へ戻れる場合true。履歴専用表示ではfalse。 */
    bool allowLive;

    /** 履歴専用の切替ボタン。空の場合は非表示。 */
    string alternateLabel;

    /** 対象通貨ペア。 */
    string symbolName;

    /** 分析時刻または観測時刻の表示文字列。 */
    string headerTime;

    /** 取得時刻・参照元などの補足。 */
    string metadata;

    /** 分析・アラートの対象足。保存観測の対象足は表示切替後もM5。 */
    int sourceTimeFrame;

    /** M5保存観測を選んだ上位チャート足。行切替の対象外はPERIOD_CURRENT。 */
    int observationPeriod;

    /** パネル下端の操作説明。 */
    string hint;

    /** 未取得などの状態表示。通常表示は空文字。 */
    string status;

    /** 価格小数桁数。 */
    int digits;

    /** 選択時間足の親情報と最新点の比較を詳細欄に追加する場合true。 */
    bool showParentWave;

    /** H1閾値比較の対象。現在・保存と、親波または固定方式のポイント区間を明記する。 */
    string h1RangeTargetText;

    /** 閾値と同じ単位で表したH1値幅。 */
    string h1RangeValueText;

    /** 採用した閾値方式と閾値。 */
    string h1RangeThresholdText;

    /** 閾値までのあと・到達・超過pips。比較不能は—。 */
    string h1RangeRemainingText;

    /** 閾値比較の取得元・単位・計算式の説明。 */
    string h1RangeRemainingTooltip;

    /** 閾値到達・超過を示す色。売買方向一致の注意フラグとは独立する。 */
    color h1RangeRemainingColor;

    /** 一覧行数。最大8時間足。 */
    int rowCount;

    /** 保存モードの対象足開始時刻。 */
    datetime savedTime;

    /** 保存アラートID。観測データ・現在値は0。 */
    long savedAlertId;

    /** 前の保存データへ移動できる場合true。 */
    bool canPrevious;

    /** 次の保存データへ移動できる場合true。 */
    bool canNext;

    /** 一覧の表示順に並んだ時間足。 */
    ElliotPanelFrame frames[8];

    /** 通貨強弱の表示内容。 */
    ElliotPanelStrength strength;

    /** 一覧の配色。 */
    ElliotTablePalette palette;

    /**
     * 未取得状態で初期化する。
     */
    ElliotPanelData() {
        this.clear();
    }

    /**
     * 比較元の全行から指定足だけを探す。未収録なら別の時間足で代用しない。
     */
    int findFrameIndex(const int fromTimeFrame) const {
        for (int i = 0; i < this.rowCount; i++) {
            if (this.frames[i].timeFrame == fromTimeFrame) {
                return i;
            }
        }

        return -1;
    }

    /**
     * MN1からH1までの表示行に絞る。H1のデータ欠損時も上位足は残す。
     * @return H1の行が所定の位置にある場合true。行構成が異なる場合は変更しない。
     */
    bool limitToH1() {
        const int h1Index = 4;
        if (this.rowCount <= h1Index || this.frames[h1Index].timeFrame != PERIOD_H1) {
            return false;
        }

        this.rowCount = h1Index + 1;

        return true;
    }

    /**
     * 内容を未取得状態へ戻す。
     */
    void clear() {
        this.symbolName = "";
        this.title = "";
        this.allowLive = true;
        this.alternateLabel = "";
        this.headerTime = "";
        this.metadata = "";
        this.sourceTimeFrame = PERIOD_CURRENT;
        this.observationPeriod = PERIOD_CURRENT;
        this.hint = "";
        this.status = "";
        this.digits = 0;
        this.rowCount = 0;
        this.showParentWave = false;
        this.h1RangeTargetText = "H1";
        this.h1RangeValueText = "—";
        this.h1RangeThresholdText = "—";
        this.h1RangeRemainingText = "—";
        this.h1RangeRemainingTooltip = "H1閾値まで：未記録。保存された値幅・閾値がない場合は補完しません。";
        this.h1RangeRemainingColor = clrSilver;
        this.savedTime = 0;
        this.savedAlertId = 0;
        this.canPrevious = false;
        this.canNext = false;
        this.strength.clear();
        ElliotTablePalette defaultPalette;
        this.palette = defaultPalette;
        for (int i = 0; i < 8; i++) {
            this.frames[i].clear();
        }
    }
};

/**
 * 同じ判定時点の元分析・補正分析を対で保持する表示専用スナップショット。
 * 分析オブジェクトを参照しない。通常はメモリのみ、明示したM5検証では別DBへ固定する。
 */
struct ElliotPanelComparisonData {
    /** 比較する2枚を取得できた場合true。 */
    bool available;

    /** 取得元の銘柄。 */
    string symbolName;

    /** 判定対象のチャート時間足。 */
    int timeFrame;

    /** 判定対象足。異なる足の最新表示へ持ち越さない。 */
    datetime barTime;

    /** 補正結果の有無・対象外・準備待ちを説明する。 */
    string reason;

    /** 現在・保存波動の補正対象行。補正なし・比較不可はPERIOD_CURRENT。 */
    int correctionTimeFrame;

    /** 2足検証の下位側。失敗時も対象を伝えるために保持する。 */
    int secondCorrectionTimeFrame;

    /** 判定に渡した元分析の表示内容。 */
    ElliotPanelData original;

    /** 同じ判定で採用した補正分析の表示内容。 */
    ElliotPanelData corrected;

    /** 現在チャート用の対象足と変化方向。保存比較では使わない。 */
    string chartLabel;

    /**
     * 未判定状態で初期化する。
     */
    ElliotPanelComparisonData() { this.clear(); }

    /**
     * 2足の検証に失敗した場合も対象を案内できるようにする。
     */
    bool isDoubleCorrection() const {
        return this.secondCorrectionTimeFrame != PERIOD_CURRENT;
    }

    /**
     * 補正が成立し、かつその時間足を補正した場合だけ行を強調する。
     */
    bool isCorrectionTarget(const int fromTimeFrame) const {
        return this.available && fromTimeFrame != PERIOD_CURRENT
            && (fromTimeFrame == this.correctionTimeFrame || fromTimeFrame == this.secondCorrectionTimeFrame);
    }

    /**
     * 前回の比較値を全て消去する。
     */
    void clear() {
        this.available = false;
        this.symbolName = "";
        this.timeFrame = PERIOD_CURRENT;
        this.barTime = 0;
        this.reason = "現在の足では、補正前後を比較できる判定結果がまだありません。";
        this.chartLabel = "";
        this.correctionTimeFrame = PERIOD_CURRENT;
        this.secondCorrectionTimeFrame = PERIOD_CURRENT;
        this.original.clear();
        this.corrected.clear();
    }
};

#endif // MSTNG_DRAW_ELLIOT_PANEL_DATA_MQH
