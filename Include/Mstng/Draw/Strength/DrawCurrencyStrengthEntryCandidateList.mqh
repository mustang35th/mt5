//+------------------------------------------------------------------+
//|                       DrawCurrencyStrengthEntryCandidateList.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#property copyright "Copyright 2026, MetaQuotes Ltd."
#property link      "https://www.mql5.com"
#property strict

#ifndef MSTNG_DRAW_CURRENCY_STRENGTH_ENTRY_CANDIDATE_LIST_MQH
#define MSTNG_DRAW_CURRENCY_STRENGTH_ENTRY_CANDIDATE_LIST_MQH

#include <Mstng\Constant\Constant.mqh>
#include <Mstng\Constant\SymbolNameInfoAll.mqh>
#include <Mstng\Draw\Chart\DrawChartRedrawBatch.mqh>
#include <Mstng\Strength\Entry\CurrencyStrengthEntryAndTracker.mqh>
#include <Mstng\Strength\Entry\CurrencyStrengthEntryCandidateList.mqh>
#include <Mstng\Util\TimeUtil.mqh>
#include <Mstng\Util\Util.mqh>

/**
 * 通貨強弱のエントリー候補一覧を
 * 通貨強弱スコアパネルの左側へ固定表示する。
 */
class DrawCurrencyStrengthEntryCandidateList {
public:
    /**
     * 描画対象チャートと表示位置を指定して初期化する。
     * 初期表示は全足一致のGMO対象ペアに絞り込む。
     * 通常チャート・テスターともH4・H1の確定足EMA200を使用する。
     *
     * @param fromChartId 描画対象チャートID。0の場合はカレント。
     * @param fromXDistance チャート左端からの距離。
     * @param fromYDistance チャート上端からの距離。
     * @param fromMaximumCount 最大表示件数。
     * @param fromInstanceKey 同一チャート内のインスタンス識別子。
     */
    DrawCurrencyStrengthEntryCandidateList(
        const long fromChartId,
        const int fromXDistance,
        const int fromYDistance,
        const int fromMaximumCount,
        const string fromInstanceKey = ""
    ) {
        this.chartId = fromChartId;
        string baseObjectPrefix = Constant::PREFIX_FIXED
            + "CurrencyStrengthEntryCandidateList_";

        if (fromInstanceKey != "") {
            baseObjectPrefix = Constant::PREFIX_FIXED
                + "CurrencyStrengthEntry_"
                + fromInstanceKey
                + "_";
        }

        int instanceIndex = 0;
        this.objectPrefix = baseObjectPrefix + IntegerToString(instanceIndex) + "_";

        while (ObjectFind(this.chartId, this.objectPrefix + "Panel") >= 0) {
            instanceIndex++;
            this.objectPrefix = baseObjectPrefix
                + IntegerToString(instanceIndex)
                + "_";
        }

        this.created = false;
        this.pairSelectionEnabled = false;
        this.readyHighlightEnabled = false;
        this.frameFilter = 1;
        this.gmoOnly = true;
        this.continuationMode = false;
        this.continuationStatus = "";
        this.selectedSymbol = "";
        this.hasNewMarkers = false;
        this.displayedSelectedRow = -2;
        this.corner = CORNER_LEFT_UPPER;
        this.xDistance = fromXDistance;
        this.yDistance = fromYDistance;
        this.maximumCount = fromMaximumCount;
        this.gmoSymbolNameInfoAll.setGmo();
        this.panelWidth = 500;
        this.headerHeight = 25;
        this.columnHeaderYDistance = 87;
        this.separatorYDistance = 106;
        this.firstRowYDistance = 113;
        this.rowHeight = 19;
        this.bottomPadding = 10;
        this.fontName = "MS Gothic";
        this.titleFontSize = 11;
        this.bodyFontSize = 10;
        this.panelBackgroundColor = C'18,18,18';
        this.headerBackgroundColor = C'56,74,104';
        this.borderColor = clrDimGray;
        this.titleColor = clrWhite;
        this.headerColor = C'180,180,180';
        this.normalColor = clrWhiteSmoke;
        this.mutedColor = C'130,130,130';
        this.buyColor = clrAqua;
        this.sellColor = clrHotPink;
        this.warningColor = clrGold;
        this.selectionBackgroundColor = C'29,44,58';
    }

    /**
     * 保持しているチャートオブジェクトを破棄する。
     */
    ~DrawCurrencyStrengthEntryCandidateList() {
        this.clear();
    }

    /**
     * エントリー候補一覧を描画する。
     *
     * @param fromCandidateList 描画対象の候補一覧。
     * @param fromUpdateTracking 実データ更新で時間足別の成立を追跡する場合true。
     * @return 描画に成功した場合true。
     */
    bool draw(CurrencyStrengthEntryCandidateList *fromCandidateList,
            const bool fromUpdateTracking = true) {
        if (fromCandidateList == NULL || !fromCandidateList.isRankingReady()) {
            this.suspendAndTracking();
            if (!this.created && !this.create()) {
                return false;
            }

            this.updateSummary("集計待ち");

            return fromCandidateList != NULL;
        }

        if (!this.created && !this.create()) {
            return false;
        }

        datetime serverTime = TimeCurrent();
        ulong nowMs = this.markerTime();
        int visible = 0;
        int matches = 0;
        int waiting = 0;
        int groupCounts[4] = {0, 0, 0, 0};
        this.hasNewMarkers = false;
        if (fromUpdateTracking) {
            for (int i = 0; i < 4; i++) {
                this.trackers[i].beginUpdate(true);
            }
        }

        for (int i = 0; i < fromCandidateList.size(); i++) {
            CurrencyStrengthEntryCandidate candidate;
            if (!fromCandidateList.get(i, candidate)) {
                this.suspendAndTracking();

                return false;
            }

            if (fromUpdateTracking) {
                this.trackCandidate(candidate, serverTime, nowMs);
            }

            if (this.gmoOnly && !this.gmoSymbolNameInfoAll.isTarget(candidate.symbolName)) {
                continue;
            }

            if (!candidate.h4EmaAvailable || !candidate.h1EmaAvailable) {
                waiting++;
            }

            int group = this.getCandidateGroup(candidate.frameMask);
            groupCounts[group]++;
            if (!this.matchesGroup(group)) {
                continue;
            }

            matches++;
            if (visible < this.maximumCount) {
                this.drawRow(visible, candidate, group, nowMs);
                visible++;
            }
        }

        if (fromUpdateTracking) {
            for (int i = 0; i < 4; i++) {
                this.trackers[i].endUpdate();
            }
        }

        for (int i = visible; i < this.maximumCount; i++) {
            this.clearRow(i);
        }

        string summary = StringFormat("表示 %d / %d件", visible, matches);
        if (waiting > 0) {
            summary += StringFormat("   EMA取得待ち %d件", waiting);
        }

        if (this.continuationMode && this.continuationStatus != "") {
            summary += "   3h：" + this.continuationStatus;
        }

        this.updateSummary(summary, StringFormat("全足 %d件     H1のみ %d件     M1のみ %d件",
            groupCounts[1], groupCounts[2], groupCounts[3]));
        this.updatePairTooltips();
        this.updateSelectionBackground();
        DrawChartRedrawBatch::request(this.chartId);

        return true;
    }

    /**
     * 未集計時の候補とNEWを消去する。復旧直後の成立は新規扱いしない。
     */
    void suspendAndTracking() {
        for (int i = 0; i < 4; i++) {
            this.trackers[i].suspend();
        }

        this.hasNewMarkers = false;
        if (!this.created) {
            return;
        }

        for (int i = 0; i < this.maximumCount; i++) {
            this.clearRow(i);
        }

        this.updateSummary("集計待ち");
        this.updateSelectionBackground();
        DrawChartRedrawBatch::request(this.chartId);
    }

    /**
     * 新たに成立した時間足がすべて60秒を過ぎたら、候補の区分色に戻す。
     */
    void refreshNewMarkers() {
        if (!this.created || !this.hasNewMarkers) {
            return;
        }

        ulong nowMs = this.markerTime();
        bool changed = false;
        this.hasNewMarkers = false;
        for (int i = 0; i < this.maximumCount; i++) {
            int group = this.displayedNewGroup[i];
            if (group == 0) {
                continue;
            }

            if (this.hasNewFrame(this.displayedSymbols[i], this.displayedBuy[i], nowMs)) {
                this.hasNewMarkers = true;

                continue;
            }

            color shade = this.getGroupColor(group);
            this.setCell(i, 4, this.getGroupLabel(group), shade);
            if (this.displayedCellColors[i * this.getColumnCount() + 4] == shade) {
                this.displayedNewGroup[i] = 0;
            } else {
                this.hasNewMarkers = true;
            }

            changed = true;
        }

        if (changed) {
            DrawChartRedrawBatch::request(this.chartId);
        }
    }

    /**
     * 候補一覧のパネル幅を取得する。
     *
     * @return ピクセル単位のパネル幅。
     */
    int getPanelWidth() const {
        return this.panelWidth;
    }

    /**
     * 自身の絞り込みボタンのクリックで、表示対象を切り替える。
     * 呼び出し元で候補一覧を再描画し、比較パネルの強調対象を更新する。
     *
     * @param fromObjectName クリックされたチャートオブジェクト名。
     * @return 自身の生成済みボタンを操作した場合true。
     */
    bool handleFilterClick(const string fromObjectName) {
        if (!this.created) {
            return false;
        }

        for (int i = 0; i < 6; i++) {
            if (fromObjectName != this.objectPrefix + "Filter" + IntegerToString(i)) {
                continue;
            }

            if (i == 5) {
                this.continuationMode = !this.continuationMode;
            } else if (i == 4) {
                this.gmoOnly = !this.gmoOnly;
            } else {
                this.frameFilter = i;
            }

            this.updateFilterButtons();

            return true;
        }

        return false;
    }

    /**
     * 通貨強弱とEMAが一致した候補を時間足・GMO対象で絞り込む。
     */
    bool matchesFilter(CurrencyStrengthEntryCandidate &fromCandidate) {
        return (!this.gmoOnly || this.gmoSymbolNameInfoAll.isTarget(fromCandidate.symbolName))
            && this.matchesGroup(this.getCandidateGroup(fromCandidate.frameMask));
    }

    /**
     * 全て・全足一致・H1のみ・M1のみの選択とGMO絞り込みを保存する。
     */
    int getFilterSettings() const {
        int settings = this.frameFilter;
        if (this.gmoOnly) {
            settings |= 8;
        }

        return settings;
    }

    /**
     * 初回描画前に保存済みの絞り込みを復元する。
     */
    void restoreDisplaySettings(const int fromSettings) {
        this.frameFilter = fromSettings & 7;
        if (this.frameFilter > 3) {
            this.frameFilter = 0;
        }

        this.gmoOnly = (fromSettings & 8) != 0;
    }

    /**
     * 3時間の継続率を参考表示する場合true。
     */
    bool isContinuationMode() const {
        return this.continuationMode;
    }

    /**
     * 3時間の継続率の表示設定を復元する。
     */
    void setContinuationMode(const bool fromEnabled) {
        this.continuationMode = fromEnabled;
    }

    /**
     * 継続履歴の取得状態を反映する。
     */
    void setContinuationStatus(const string fromStatus) {
        this.continuationStatus = fromStatus;
    }

    /**
     * 現在表示しているPAIRセルまたはGMO目印のクリックから通貨ペア名を取得する。
     *
     * @param fromObjectName クリックされたチャートオブジェクト名。
     * @param fromSymbolName 有効なPAIRセルまたはGMO目印の場合に返す通貨ペア名。
     * @return ペア選択が有効で、表示中のPAIRセルまたはGMO目印の場合true。
     */
    bool getClickedSymbol(const string fromObjectName, string &fromSymbolName) const {
        fromSymbolName = "";
        if (!this.pairSelectionEnabled || !this.created) {
            return false;
        }

        for (int i = 0; i < ArraySize(this.displayedSymbols); i++) {
            string pairObjectName = this.getCellObjectName(i, 0);
            string gmoObjectName = this.getGmoObjectName(i);
            if (this.displayedSymbols[i] == ""
                    || (fromObjectName != pairObjectName
                        && fromObjectName != gmoObjectName)) {
                continue;
            }

            if (ObjectFind(this.chartId, pairObjectName) < 0
                    || ObjectGetString(this.chartId, pairObjectName, OBJPROP_TEXT)
                        != this.displayedSymbols[i]) {
                return false;
            }

            if (fromObjectName == gmoObjectName
                    && (!this.displayedGmo[i]
                        || ObjectFind(this.chartId, gmoObjectName) < 0
                        || ObjectGetString(this.chartId, gmoObjectName, OBJPROP_TEXT)
                            != "[G]")) {
                return false;
            }

            fromSymbolName = this.displayedSymbols[i];

            return true;
        }

        return false;
    }

    /**
     * 自身の候補強調ボタンのクリックか確認し、押下状態を解除する。
     * 取得待ち中もON/OFF設定を変更できる。比較パネルの有無は呼び出し元で判定する。
     *
     * @param fromObjectName クリックされたチャートオブジェクト名。
     * @return 生成済みの自身のボタンの場合true。
     */
    bool isReadyHighlightClick(const string fromObjectName) {
        if (fromObjectName != this.objectPrefix + "ReadyButton") {
            return false;
        }

        if (this.created) {
            ObjectSetInteger(this.chartId, fromObjectName, OBJPROP_STATE, false);
            DrawChartRedrawBatch::request(this.chartId);
        }

        return this.created;
    }

    /**
     * 現在表示中の有効な候補だけを取得する。
     *
     * @param fromSymbols 表示順位順の表示中の通貨ペア名を格納する配列。
     * @return 取得した通貨ペア数。連携無効や未生成の場合は0。
     */
    int getDisplayedReadySymbols(string &fromSymbols[]) const {
        ArrayResize(fromSymbols, 0);
        if (!this.created || !this.pairSelectionEnabled) {
            return 0;
        }

        int count = 0;
        for (int i = 0; i < ArraySize(this.displayedSymbols); i++) {
            string symbolName = "";
            if (!this.displayedReady[i]
                    || !this.getClickedSymbol(this.getCellObjectName(i, 0), symbolName)) {
                continue;
            }

            if (ArrayResize(fromSymbols, count + 1) != count + 1) {
                ArrayResize(fromSymbols, 0);

                return 0;
            }

            fromSymbols[count] = symbolName;
            count++;
        }

        return count;
    }

    /**
     * 候補強調のON/OFF設定をボタン表示へ反映する。取得待ちでも設定を保持する。
     * 手動選択している候補行の背景は変更しない。
     *
     * @param fromEnabled 候補強調モードが有効な場合true。
     */
    void setReadyHighlightEnabled(const bool fromEnabled) {
        if (this.readyHighlightEnabled == fromEnabled) {
            return;
        }

        this.readyHighlightEnabled = fromEnabled;
        if (this.created) {
            this.updateReadyButton();
            DrawChartRedrawBatch::request(this.chartId);
        }
    }

    /**
     * 比較パネルで選択中の通貨ペアに対応する行背景を更新する。
     *
     * @param fromSymbolName 選択中の通貨ペア名。空文字列の場合は解除する。
     */
    void setSelectedSymbol(const string fromSymbolName) {
        if (this.selectedSymbol == fromSymbolName) {
            return;
        }

        this.selectedSymbol = fromSymbolName;
        if (this.created) {
            this.updateSelectionBackground();
            DrawChartRedrawBatch::request(this.chartId);
        }
    }

    /**
     * 比較パネルの有無に合わせてPAIRクリックと操作案内を切り替える。
     *
     * @param fromEnabled ペア選択を有効にする場合true。
     */
    void setPairSelectionEnabled(const bool fromEnabled) {
        if (this.pairSelectionEnabled == fromEnabled) {
            return;
        }

        this.pairSelectionEnabled = fromEnabled;
        if (this.created) {
            this.updatePairTooltips();
            this.updateSelectionBackground();
            this.updateReadyButton();
            DrawChartRedrawBatch::request(this.chartId);
        }
    }

    /**
     * 単独配置を確認済みの呼び出し側から、保存チャート由来の旧候補一覧を除去する。
     * 現在の所有描画は残し、計算方式キーあり・なしの両形式を整理する。
     *
     * @return 旧描画の確認と削除に成功した場合true。
     */
    bool clearOtherInstances() {
        string familyPrefix = Constant::PREFIX_FIXED + "CurrencyStrengthEntry_";
        string legacyFamilyPrefix = Constant::PREFIX_FIXED + "CurrencyStrengthEntryCandidateList_";
        int total = ObjectsTotal(this.chartId, 0, -1);
        if (total < 0) {
            return false;
        }

        bool succeeded = true;
        bool changed = false;
        for (int i = total - 1; i >= 0; i--) {
            string objectName = ObjectName(this.chartId, i, 0, -1);
            if (objectName == "") {
                succeeded = false;
                continue;
            }

            if ((StringFind(objectName, familyPrefix) != 0
                    && StringFind(objectName, legacyFamilyPrefix) != 0)
                    || StringFind(objectName, this.objectPrefix) == 0) {
                continue;
            }

            if (ObjectDelete(this.chartId, objectName)) {
                changed = true;
            } else {
                succeeded = false;
            }
        }

        if (changed) {
            DrawChartRedrawBatch::request(this.chartId);
        }

        return succeeded;
    }

    /**
     * 候補一覧専用のチャートオブジェクトを削除する。
     */
    void clear() {
        this.destroyObjects();
        DrawChartRedrawBatch::request(this.chartId);
    }

private:
    /** 描画対象チャートID。 */
    long chartId;

    /** 候補一覧専用オブジェクト名プレフィックス。 */
    string objectPrefix;

    /** オブジェクト生成済みの場合true。 */
    bool created;

    /** 比較パネルへ通貨ペアの選択を通知できる場合true。 */
    bool pairSelectionEnabled;

    /** 表示行ごとの有効な通貨ペア名。空行は空文字列。 */
    string displayedSymbols[];

    /** 表示行が有効な候補の場合true。 */
    bool displayedReady[];

    /** 表示行ごとの候補方向。追跡キーの通貨ペア名と組み合わせて使う。 */
    bool displayedBuy[];

    /** 新規表示中の候補区分。通常色に戻した行は0。 */
    int displayedNewGroup[];

    /** NEW期限の確認が必要な表示行がある場合true。 */
    bool hasNewMarkers;

    /** H1・M15・M5・M1の順に全ペアの候補成立を追跡する。 */
    CurrencyStrengthEntryAndTracker trackers[4];

    /** 表示行ごとのGMO対象状態。空行や対象外はfalse。 */
    bool displayedGmo[];

    /** 消去済み行の表示状態。再生成時と行描画時に無効化する。 */
    bool clearedRows[];

    /** セルへ最後に反映した文字列。行と列を一次元で管理する。 */
    string displayedCellTexts[];

    /** セルへ最後に反映した文字色。 */
    color displayedCellColors[];

    /** セルへ最後に反映した説明文。 */
    string displayedCellTooltips[];

    /** GMO目印へ最後に反映した説明文。 */
    string displayedGmoTooltips[];

    /** 選択背景へ反映済みの行番号。-1は非選択、-2は未反映。 */
    int displayedSelectedRow;

    /** メールと共通のGMO対象判定に使用する通貨ペア定義。 */
    SymbolNameInfoAll gmoSymbolNameInfoAll;

    /** 候補強調のON設定。 */
    bool readyHighlightEnabled;

    /** 全てが0、全足一致・H1のみ・M1のみが順に1～3。 */
    int frameFilter;

    /** GMO対象ペアだけを表示する場合true。 */
    bool gmoOnly;

    /** 過去3時間の継続率を参考表示する場合true。 */
    bool continuationMode;

    /** 継続履歴の取得状態。 */
    string continuationStatus;

    /** 選択中の通貨ペア名。表示順位の圏外でも保持する。 */
    string selectedSymbol;

    /** パネル配置基準の角。 */
    ENUM_BASE_CORNER corner;

    /** チャート左端からの距離。 */
    int xDistance;

    /** チャート上端からの距離。 */
    int yDistance;

    /** 最大表示件数。 */
    int maximumCount;

    /** パネル幅。 */
    int panelWidth;

    /** タイトル背景の高さ。 */
    int headerHeight;

    /** 列ヘッダーのY位置。 */
    int columnHeaderYDistance;

    /** ヘッダー区切り線のY位置。 */
    int separatorYDistance;

    /** データ先頭行のY位置。 */
    int firstRowYDistance;

    /** 1行の高さ。 */
    int rowHeight;

    /** パネル下部余白。 */
    int bottomPadding;

    /** 表示フォント名。 */
    string fontName;

    /** タイトル文字サイズ。 */
    int titleFontSize;

    /** 本文文字サイズ。 */
    int bodyFontSize;

    /** パネル背景色。 */
    color panelBackgroundColor;

    /** タイトル背景色。 */
    color headerBackgroundColor;

    /** 枠線色。 */
    color borderColor;

    /** タイトル文字色。 */
    color titleColor;

    /** 列ヘッダー文字色。 */
    color headerColor;

    /** 通常文字色。 */
    color normalColor;

    /** 補助文字色。 */
    color mutedColor;

    /** BUY候補文字色。 */
    color buyColor;

    /** SELL候補文字色。 */
    color sellColor;

    /** 注意表示文字色。 */
    color warningColor;

    /** 選択行の背景色。BUY・SELLの文字色は変更しない。 */
    color selectionBackgroundColor;

    /**
     * 候補一覧パネルを生成する。
     *
     * @return 生成に成功した場合true。
     */
    bool create() {
        this.destroyObjects();
        int cellCount = this.maximumCount * this.getColumnCount();
        if (ArrayResize(this.displayedSymbols, this.maximumCount) != this.maximumCount
                || ArrayResize(this.displayedReady, this.maximumCount) != this.maximumCount
                || ArrayResize(this.displayedBuy, this.maximumCount) != this.maximumCount
                || ArrayResize(this.displayedNewGroup, this.maximumCount) != this.maximumCount
                || ArrayResize(this.displayedGmo, this.maximumCount) != this.maximumCount
                || ArrayResize(this.clearedRows, this.maximumCount) != this.maximumCount
                || ArrayResize(this.displayedGmoTooltips, this.maximumCount) != this.maximumCount
                || ArrayResize(this.displayedCellTexts, cellCount) != cellCount
                || ArrayResize(this.displayedCellColors, cellCount) != cellCount
                || ArrayResize(this.displayedCellTooltips, cellCount) != cellCount) {
            this.destroyObjects();

            return false;
        }

        this.clearDisplayedSymbols();
        ArrayInitialize(this.clearedRows, false);
        ArrayInitialize(this.displayedCellColors, clrNONE);
        for (int i = 0; i < cellCount; i++) {
            this.displayedCellTexts[i] = "";
            this.displayedCellTooltips[i] = "";
        }

        for (int i = 0; i < this.maximumCount; i++) {
            this.displayedGmoTooltips[i] = "";
        }

        int footerSeparatorYDistance = this.firstRowYDistance
            + this.maximumCount * this.rowHeight + 4;
        int footerYDistance = footerSeparatorYDistance + 12;
        int panelHeight = footerYDistance + 3 * 19
            + this.bottomPadding;

        if (!this.createRectangle(
            this.objectPrefix + "Panel",
            this.xDistance,
            this.yDistance,
            this.panelWidth,
            panelHeight,
            this.panelBackgroundColor,
            this.borderColor,
            0
        )) {
            this.destroyObjects();

            return false;
        }

        if (!this.createRectangle(
            this.objectPrefix + "TitleBackground",
            this.xDistance + 1,
            this.yDistance + 1,
            this.panelWidth - 2,
            this.headerHeight,
            this.headerBackgroundColor,
            this.headerBackgroundColor,
            1
        )) {
            this.destroyObjects();

            return false;
        }

        if (!this.createLabel(
            this.objectPrefix + "Title",
            14,
            5,
            this.titleFontSize,
            this.titleColor,
            "売買候補一覧   EMA200 H4・H1一致"
        )) {
            this.destroyObjects();

            return false;
        }

        if (!this.createButton("ReadyButton", 320, 3, 166)) {
            this.destroyObjects();

            return false;
        }

        for (int i = 0; i < 6; i++) {
            if (!this.createButton("Filter" + IntegerToString(i), 14 + i * 79, 32, 75)) {
                this.destroyObjects();

                return false;
            }
        }

        if (!this.createLabel(this.objectPrefix + "Summary", 14, 59, this.bodyFontSize,
                this.headerColor, "集計待ち")) {
            this.destroyObjects();

            return false;
        }

        for (int i = 0; i < this.getColumnCount(); i++) {
            if (!this.createLabel(
                this.getHeaderObjectName(i),
                this.getColumnLeftOffset(i),
                this.columnHeaderYDistance,
                this.bodyFontSize,
                this.headerColor,
                this.getHeaderText(i)
            )) {
                this.destroyObjects();

                return false;
            }

            if (i == 4) {
                ObjectSetString(this.chartId, this.getHeaderObjectName(i), OBJPROP_TOOLTIP,
                    "全足はH1・M15・M5・M1。候補にカーソルを合わせると判定の内訳を表示します。");
            }
        }

        if (!this.createRectangle(
            this.objectPrefix + "HeaderSeparator",
            this.xDistance + 12,
            this.yDistance + this.separatorYDistance,
            this.panelWidth - 24,
            1,
            this.borderColor,
            this.borderColor,
            1
        )) {
            this.destroyObjects();

            return false;
        }

        // 行ラベルより先に生成して、背景で文字やPAIRクリックを覆わない。
        string selectionObjectName = this.objectPrefix + "Selection";
        if (!this.createRectangle(
            selectionObjectName,
            this.xDistance + 10,
            this.yDistance + this.firstRowYDistance - 1,
            this.panelWidth - 20,
            this.rowHeight,
            this.panelBackgroundColor,
            this.panelBackgroundColor,
            1
        )) {
            this.destroyObjects();

            return false;
        }

        // 表示時間足を切り替えると前面へ移るため、常時表示して未選択時はパネル色にする。
        ObjectSetInteger(this.chartId, selectionObjectName, OBJPROP_TIMEFRAMES, OBJ_ALL_PERIODS);
        ObjectSetString(this.chartId, selectionObjectName, OBJPROP_TOOLTIP, "\n");

        for (int i = 0; i < this.maximumCount; i++) {
            int rowYDistance = this.firstRowYDistance + i * this.rowHeight;

            for (int j = 0; j < this.getColumnCount(); j++) {
                if (!this.createLabel(
                    this.getCellObjectName(i, j),
                    this.getColumnLeftOffset(j),
                    rowYDistance,
                    this.bodyFontSize,
                    this.normalColor,
                    ""
                )) {
                    this.destroyObjects();

                    return false;
                }
            }

            if (!this.createLabel(
                this.getGmoObjectName(i),
                this.getColumnLeftOffset(0) + 66,
                rowYDistance,
                this.bodyFontSize,
                this.headerColor,
                " "
            )) {
                this.destroyObjects();

                return false;
            }
        }

        if (!this.createRectangle(
            this.objectPrefix + "FooterSeparator",
            this.xDistance + 12,
            this.yDistance + footerSeparatorYDistance,
            this.panelWidth - 24,
            1,
            this.borderColor,
            this.borderColor,
            1
        )) {
            this.destroyObjects();

            return false;
        }

        if (!this.createLabel(
            this.objectPrefix + "GroupCounts",
            14,
            footerYDistance,
            this.bodyFontSize,
            this.normalColor,
            " "
        ) || !this.createLabel(
            this.objectPrefix + "ReadyHint",
            14,
            footerYDistance + 19,
            this.bodyFontSize,
            this.mutedColor,
            "全足＝H1・M15・M5・M1    金色＝新規60秒    [G]＝GMO"
        ) || !this.createLabel(
            this.objectPrefix + "WatchHint",
            14,
            footerYDistance + 2 * 19,
            this.bodyFontSize,
            this.mutedColor,
            "候補にマウスを合わせて内訳を確認。エントリーはZigZagElliotで"
        )) {
            this.destroyObjects();

            return false;
        }

        this.created = true;
        this.updateReadyButton();
        this.updateFilterButtons();

        return true;
    }

    /**
     * 操作ボタンを指定位置に生成する。
     */
    bool createButton(const string fromName, const int fromLeft, const int fromTop, const int fromWidth) {
        string objectName = this.objectPrefix + fromName;
        if (!ObjectCreate(this.chartId, objectName, OBJ_BUTTON, 0, 0, 0)) {
            return false;
        }

        ObjectSetInteger(this.chartId, objectName, OBJPROP_CORNER, this.corner);
        ObjectSetInteger(this.chartId, objectName, OBJPROP_XDISTANCE,
            this.xDistance + fromLeft);
        ObjectSetInteger(this.chartId, objectName, OBJPROP_YDISTANCE, this.yDistance + fromTop);
        ObjectSetInteger(this.chartId, objectName, OBJPROP_XSIZE, fromWidth);
        ObjectSetInteger(this.chartId, objectName, OBJPROP_YSIZE, 20);
        ObjectSetInteger(this.chartId, objectName, OBJPROP_FONTSIZE, this.bodyFontSize);
        ObjectSetInteger(this.chartId, objectName, OBJPROP_BORDER_COLOR, this.borderColor);
        ObjectSetInteger(this.chartId, objectName, OBJPROP_BACK, false);
        ObjectSetInteger(this.chartId, objectName, OBJPROP_SELECTABLE, false);
        ObjectSetInteger(this.chartId, objectName, OBJPROP_SELECTED, false);
        ObjectSetInteger(this.chartId, objectName, OBJPROP_HIDDEN, true);
        ObjectSetInteger(this.chartId, objectName, OBJPROP_ZORDER, 3);
        ObjectSetInteger(this.chartId, objectName, OBJPROP_STATE, false);
        ObjectSetString(this.chartId, objectName, OBJPROP_FONT, this.fontName);

        return true;
    }

    /**
     * 候補区分は単一選択、GMO絞り込み・3時間の参考表示は個別に切り替える。
     */
    void updateFilterButtons() {
        string labels[] = {"全て", "全足一致", "H1のみ", "M1のみ", "GMO", "継続3h"};
        string hints[] = {
            "全足・H1のみ・M1のみの候補を表示します",
            "長中期と中短期の両方がEMA200方向と一致したペアを表示します",
            "長中期だけがEMA200方向と一致したペアを表示します",
            "中短期だけがEMA200方向と一致したペアを表示します",
            "GMO対象の通貨ペアだけを表示します",
            "過去3時間の方向維持率を参考表示します。候補の絞り込みには使いません。"
        };
        for (int i = 0; i < ArraySize(labels); i++) {
            string name = this.objectPrefix + "Filter" + IntegerToString(i);
            bool active = i == this.frameFilter || (i == 4 && this.gmoOnly) || (i == 5 && this.continuationMode);
            color background = C'35,35,35';
            color foreground = this.normalColor;
            if (active) {
                background = this.headerBackgroundColor;
                foreground = this.warningColor;
            }

            ObjectSetString(this.chartId, name, OBJPROP_TEXT, labels[i]);
            ObjectSetString(this.chartId, name, OBJPROP_TOOLTIP, hints[i]);
            ObjectSetInteger(this.chartId, name, OBJPROP_COLOR, foreground);
            ObjectSetInteger(this.chartId, name, OBJPROP_BGCOLOR, background);
            ObjectSetInteger(this.chartId, name, OBJPROP_STATE, false);
        }

        ObjectSetString(this.chartId, this.getHeaderObjectName(5), OBJPROP_TEXT, this.getHeaderText(5));
    }

    /**
     * 候補強調ボタンの状態表示と操作可否を更新する。
     */
    void updateReadyButton() {
        if (!this.created) {
            return;
        }

        string objectName = this.objectPrefix + "ReadyButton";
        string buttonText = "候補強調：OFF";
        string tooltip = "\n";
        color textColor = this.mutedColor;
        color backgroundColor = C'35,35,35';
        if (this.pairSelectionEnabled) {
            textColor = this.normalColor;
            tooltip = "表示中の候補ペアに含まれる通貨を比較パネルで強調します";
        }

        if (this.readyHighlightEnabled) {
            buttonText = "候補強調：ON";
            textColor = this.warningColor;
            backgroundColor = C'58,62,42';
            if (!this.pairSelectionEnabled) {
                buttonText = "候補強調：ON(待機)";
                tooltip = "ON設定を保持しています。データ復旧後に強調を再開します。クリックでOFF。";
            }
        }

        ObjectSetString(this.chartId, objectName, OBJPROP_TEXT, buttonText);
        ObjectSetString(this.chartId, objectName, OBJPROP_TOOLTIP, tooltip);
        ObjectSetInteger(this.chartId, objectName, OBJPROP_COLOR, textColor);
        ObjectSetInteger(this.chartId, objectName, OBJPROP_BGCOLOR, backgroundColor);
        ObjectSetInteger(this.chartId, objectName, OBJPROP_STATE, false);
    }

    /**
     * テスターでは再生中のサーバー時刻を使う。
     */
    ulong markerTime() {
        if (Util::isStrategyTester()) {
            return (ulong)TimeCurrent() * 1000;
        }

        return GetTickCount64();
    }

    /**
     * 取得待ち中は両方向を不明にする。再取得やフィルタ変更でNEWを作らない。
     */
    void trackCandidate(CurrencyStrengthEntryCandidate &fromCandidate, const datetime fromTime, const ulong fromNowMs) {
        ENUM_TIMEFRAMES frames[] = {PERIOD_H1, PERIOD_M15, PERIOD_M5, PERIOD_M1};
        for (int i = 0; i < 4; i++) {
            bool known = fromCandidate.hasFrameData(frames[i]);
            bool matched = (fromCandidate.frameMask & (1 << i)) != 0;
            this.trackers[i].observeResult(fromCandidate.symbolName, true, known,
                matched && fromCandidate.isBuy, fromTime, fromNowMs);
            this.trackers[i].observeResult(fromCandidate.symbolName, false, known,
                matched && !fromCandidate.isBuy, fromTime, fromNowMs);
        }
    }

    /**
     * 表示件数と、GMO絞り込み後・区分選択前の内訳を表示する。
     */
    void updateSummary(const string fromText, const string fromCounts = " ") {
        ObjectSetString(this.chartId, this.objectPrefix + "Summary", OBJPROP_TEXT, fromText);
        ObjectSetString(this.chartId, this.objectPrefix + "GroupCounts", OBJPROP_TEXT, fromCounts);
    }

    /**
     * 確定済みの時間足判定を重複しない表示区分へ変換する。
     * 下位ビットからH1・M15・M5・M1。0は表示対象外。
     */
    int getCandidateGroup(const int fromMask) {
        if (fromMask == 15) {
            return 1;
        }

        if (fromMask == 1) {
            return 2;
        }

        if (fromMask == 8) {
            return 3;
        }

        return 0;
    }

    /**
     * 候補一覧と順位比較で同じ表示区分を選択する。
     */
    bool matchesGroup(const int fromGroup) {
        return fromGroup != 0 && (this.frameFilter == 0 || this.frameFilter == fromGroup);
    }

    /**
     * 候補欄の短い表示名を取得する。
     */
    string getGroupLabel(const int fromGroup) {
        string labels[] = {" ", "全足", "H1のみ", "M1のみ"};

        return labels[fromGroup];
    }

    /**
     * 両期間が一致した候補を黄緑で区別する。
     */
    color getGroupColor(const int fromGroup) {
        if (fromGroup == 1) {
            return clrGreenYellow;
        }

        return clrWhite;
    }

    /**
     * 表示方向で新規成立から60秒以内の時間足があるかを確認する。
     */
    bool hasNewFrame(const string fromSymbol, const bool fromIsBuy, const ulong fromNowMs) {
        for (int i = 0; i < 4; i++) {
            if (this.trackers[i].isNew(fromSymbol, fromIsBuy, fromNowMs)) {
                return true;
            }
        }

        return false;
    }

    /**
     * 時間足ごとの候補判定と未取得を区別する。
     */
    string getFrameStatus(CurrencyStrengthEntryCandidate &fromCandidate,
            const ENUM_TIMEFRAMES fromFrame, const int fromIndex) {
        if (!fromCandidate.hasFrameData(fromFrame)) {
            return "未取得";
        }

        if ((fromCandidate.frameMask & (1 << fromIndex)) != 0) {
            return "一致";
        }

        return "不一致";
    }

    /**
     * 確定足EMAの方向、通貨別の順位と各時間足の判定を候補欄にまとめる。
     */
    string getCandidateTooltip(CurrencyStrengthEntryCandidate &fromCandidate, const string fromSide,
            const string fromLongRanks, const string fromShortRanks) {
        return fromCandidate.symbolName + "   EMA200  H4 " + fromSide + " / H1 " + fromSide
            + "\n" + fromLongRanks + "\n" + fromShortRanks
            + "\nH1  " + this.getFrameStatus(fromCandidate, PERIOD_H1, 0)
            + "    M15 " + this.getFrameStatus(fromCandidate, PERIOD_M15, 1)
            + "\nM5  " + this.getFrameStatus(fromCandidate, PERIOD_M5, 2)
            + "    M1  " + this.getFrameStatus(fromCandidate, PERIOD_M1, 3);
    }

    /**
     * 共通の売買方向・順位差と候補区分を1行で表示する。
     */
    void drawRow(
        const int fromRowIndex,
        CurrencyStrengthEntryCandidate &fromCandidate,
        const int fromGroup,
        const ulong fromNowMs
    ) {
        this.clearedRows[fromRowIndex] = false;
        this.displayedSymbols[fromRowIndex] = fromCandidate.symbolName;
        this.displayedReady[fromRowIndex] = true;
        this.displayedBuy[fromRowIndex] = fromCandidate.isBuy;
        this.displayedGmo[fromRowIndex] =
            this.gmoSymbolNameInfoAll.isTarget(fromCandidate.symbolName);

        string gmoText = " ";
        if (this.displayedGmo[fromRowIndex]) {
            gmoText = "[G]";
        }

        ObjectSetString(this.chartId, this.getGmoObjectName(fromRowIndex),
            OBJPROP_TEXT, gmoText);

        color directionColor = this.sellColor;
        string sideText = "SELL";
        if (fromCandidate.isBuy) {
            directionColor = this.buyColor;
            sideText = "BUY";
        }

        this.setCell(fromRowIndex, 0, fromCandidate.symbolName, directionColor);
        this.setCell(fromRowIndex, 1, sideText, directionColor);
        this.setCellTooltip(fromRowIndex, 1, this.getH4EmaTooltip(fromCandidate)
            + "\n" + this.getEmaTooltip(fromCandidate));

        string longRanks = this.drawRank(fromRowIndex, 2, fromCandidate.baseLongMediumRank,
            fromCandidate.quoteLongMediumRank);
        string shortRanks = this.drawRank(fromRowIndex, 3, fromCandidate.baseMediumShortRank,
            fromCandidate.quoteMediumShortRank);

        this.displayedNewGroup[fromRowIndex] = 0;
        color shade = this.getGroupColor(fromGroup);
        if (this.hasNewFrame(fromCandidate.symbolName, fromCandidate.isBuy, fromNowMs)) {
            this.displayedNewGroup[fromRowIndex] = fromGroup;
            this.hasNewMarkers = true;
            shade = this.warningColor;
        }

        this.setCell(fromRowIndex, 4, this.getGroupLabel(fromGroup), shade);
        this.setCellTooltip(fromRowIndex, 4,
            this.getCandidateTooltip(fromCandidate, sideText, longRanks, shortRanks));

        string percent = " ";
        string detail = "\n";
        if (this.continuationMode) {
            percent = "―";
            detail = "過去3時間の順位履歴を取得できません";
            if (fromCandidate.continuation.available && fromCandidate.continuation.validCount > 0) {
                percent = StringFormat("%.0f%%", 100.0 * fromCandidate.continuation.matchedCount
                    / fromCandidate.continuation.validCount);
                detail = StringFormat("両期間の方向維持 %d/%d本（全36本）\n直近の継続 %d分",
                    fromCandidate.continuation.matchedCount, fromCandidate.continuation.validCount,
                    fromCandidate.continuation.consecutiveSeconds / 60);
                if (fromCandidate.continuation.supplemented) {
                    detail += "\nTESTER補完あり";
                }
            }
        }

        this.setCell(fromRowIndex, 5, percent, this.headerColor);
        this.setCellTooltip(fromRowIndex, 5, detail);
    }

    /**
     * 売買方向と一致する順位差だけを方向色にし、候補欄でも使う説明を返す。
     */
    string drawRank(const int fromRow, const int fromColumn, const int fromBase, const int fromQuote) {
        string detail = this.getHeaderText(fromColumn) + "  ";
        if (fromBase < 1 || fromBase > 8 || fromQuote < 1 || fromQuote > 8) {
            detail += "順位未取得";
            this.setCell(fromRow, fromColumn, "―", this.mutedColor);
            this.setCellTooltip(fromRow, fromColumn, detail);

            return detail;
        }

        int gap = fromQuote - fromBase;
        color shade = this.mutedColor;
        if (gap > 0 && this.displayedBuy[fromRow]) {
            shade = this.buyColor;
        } else if (gap < 0 && !this.displayedBuy[fromRow]) {
            shade = this.sellColor;
        }

        string symbolName = this.displayedSymbols[fromRow];
        string difference = this.formatDifference(gap);
        detail += StringFormat("%s %d位 / %s %d位  差 %s", StringSubstr(symbolName, 0, 3), fromBase,
            StringSubstr(symbolName, 3, 3), fromQuote, difference);
        this.setCell(fromRow, fromColumn, difference, shade);
        this.setCellTooltip(fromRow, fromColumn, detail);

        return detail;
    }

    /**
     * 指定行の表示を消去する。
     *
     * @param fromRowIndex 表示行番号。
     */
    void clearRow(const int fromRowIndex) {
        if (this.clearedRows[fromRowIndex]) {
            return;
        }

        this.displayedSymbols[fromRowIndex] = "";
        this.displayedReady[fromRowIndex] = false;
        this.displayedBuy[fromRowIndex] = false;
        this.displayedNewGroup[fromRowIndex] = 0;
        this.displayedGmo[fromRowIndex] = false;

        // 空文字はMT5の既定文字Labelになるため、空白1文字で非表示にする。
        bool isCleared = true;
        for (int i = 0; i < this.getColumnCount(); i++) {
            this.setCell(fromRowIndex, i, " ", this.mutedColor);
            this.setCellTooltip(fromRowIndex, i, "\n");
            int cellIndex = fromRowIndex * this.getColumnCount() + i;
            if (this.displayedCellTexts[cellIndex] != " "
                    || this.displayedCellColors[cellIndex] != this.mutedColor
                    || this.displayedCellTooltips[cellIndex] != "\n") {
                isCleared = false;
            }
        }

        if (!ObjectSetString(this.chartId, this.getGmoObjectName(fromRowIndex),
                OBJPROP_TEXT, " ")) {
            isCleared = false;
        }

        this.setGmoTooltip(fromRowIndex, "\n");
        this.clearedRows[fromRowIndex] = isCleared
            && this.displayedGmoTooltips[fromRowIndex] == "\n";
    }

    /**
     * 描画失敗や再生成に備えて、クリック可能な表示行の記録を消す。
     */
    void clearDisplayedSymbols() {
        for (int i = 0; i < ArraySize(this.displayedSymbols); i++) {
            this.displayedSymbols[i] = "";
        }

        ArrayInitialize(this.displayedReady, false);
        ArrayInitialize(this.displayedBuy, false);
        ArrayInitialize(this.displayedNewGroup, 0);
        ArrayInitialize(this.displayedGmo, false);
        this.hasNewMarkers = false;
    }

    /**
     * 有効なPAIRセルとGMO目印に対象説明と比較パネルの操作案内を表示する。
     */
    void updatePairTooltips() {
        if (!this.created) {
            return;
        }

        for (int i = 0; i < ArraySize(this.displayedSymbols); i++) {
            string tooltip = "\n";
            string gmoTooltip = "\n";
            if (this.displayedSymbols[i] != "") {
                if (this.pairSelectionEnabled) {
                    tooltip = "クリックで比較パネルの2通貨を強調します";
                }

                if (this.displayedGmo[i]) {
                    tooltip = "[G]：GMO対象\n" + tooltip;
                    gmoTooltip = tooltip;
                }
            }

            this.setCellTooltip(i, 0, tooltip);
            this.setGmoTooltip(i, gmoTooltip);
        }
    }

    /**
     * 選択中ペアの表示位置へ背景を移動し、圏外や解除時にはパネル色に戻す。
     */
    void updateSelectionBackground() {
        if (!this.created) {
            return;
        }

        string objectName = this.objectPrefix + "Selection";
        int selectedRow = -1;
        if (this.pairSelectionEnabled && this.selectedSymbol != "") {
            for (int i = 0; i < ArraySize(this.displayedSymbols); i++) {
                if (this.displayedSymbols[i] == this.selectedSymbol) {
                    selectedRow = i;
                    break;
                }
            }
        }

        if (selectedRow == this.displayedSelectedRow) {
            return;
        }

        color backgroundColor = this.panelBackgroundColor;
        if (selectedRow >= 0) {
            if (!ObjectSetInteger(this.chartId, objectName, OBJPROP_YDISTANCE,
                    this.yDistance + this.firstRowYDistance + selectedRow * this.rowHeight - 1)) {
                return;
            }

            backgroundColor = this.selectionBackgroundColor;
        }

        if (ObjectSetInteger(this.chartId, objectName, OBJPROP_BGCOLOR, backgroundColor)
                && ObjectSetInteger(this.chartId, objectName, OBJPROP_COLOR, backgroundColor)) {
            this.displayedSelectedRow = selectedRow;
        }
    }

    /**
     * 順位差を符号付き表示用文字列へ変換する。
     *
     * @param fromDifference 順位差。
     * @return 符号付き順位差。
     */
    string formatDifference(const int fromDifference) {
        if (fromDifference > 0) {
            return "+" + IntegerToString(fromDifference);
        }

        return IntegerToString(fromDifference);
    }

    /**
     * サーバー日時を秒までの共通表示形式へ整形し、末尾へSRVを付ける。
     *
     * @param fromTime サーバー日時。0以下は未取得。
     * @return 日時とSRV、または未取得の表示。
     */
    string formatServerDateTime(const datetime fromTime) {
        if (fromTime <= 0) {
            return "—（取得待ち）";
        }

        return TimeUtil::formatYyyymmddhhmiss(fromTime) + " SRV";
    }

    /**
     * H1 EMA200の共通判定に使った確定足と値を操作案内へまとめる。
     *
     * @param fromCandidate 表示対象候補。
     * @return 判定時刻、EMA値、終値との差、傾きを含む操作案内。
     */
    string getEmaTooltip(CurrencyStrengthEntryCandidate &fromCandidate) {
        if (!fromCandidate.h1EmaAvailable) {
            return "H1確定足：—（取得待ち）\nH1 EMA200：取得待ち"
                + "\n確定足の共通判定を取得できていません";
        }

        string tooltip = "H1確定足：" + this.formatServerDateTime(fromCandidate.h1EmaBarTime)
            + "\nEMA200：" + DoubleToString(fromCandidate.h1EmaValue, fromCandidate.h1EmaDigits)
            + StringFormat("  終値差 %+.1fp  傾き %+.1fp", fromCandidate.h1EmaCloseDiffPips,
                fromCandidate.h1EmaSlopePips);

        return tooltip;
    }

    /**
     * H4 EMA200の共通判定に使った確定足と値を操作案内へまとめる。
     *
     * @param fromCandidate 表示対象候補。
     * @return 判定時刻、EMA値、終値との差、傾きを含む操作案内。
     */
    string getH4EmaTooltip(CurrencyStrengthEntryCandidate &fromCandidate) {
        if (!fromCandidate.h4EmaAvailable) {
            return "H4確定足：—（取得待ち）\nH4 EMA200：取得待ち"
                + "\n確定足の共通判定を取得できていません";
        }

        string tooltip = "H4確定足：" + this.formatServerDateTime(fromCandidate.h4EmaBarTime)
            + "\nEMA200：" + DoubleToString(fromCandidate.h4EmaValue, fromCandidate.h4EmaDigits)
            + StringFormat("  終値差 %+.1fp  傾き %+.1fp", fromCandidate.h4EmaCloseDiffPips,
                fromCandidate.h4EmaSlopePips);

        return tooltip;
    }

    /**
     * 候補一覧のセル文字列と色を更新する。
     *
     * @param fromRowIndex 表示行番号。
     * @param fromColumnIndex 列番号。
     * @param fromText 表示文字列。
     * @param fromColor 文字色。
     */
    void setCell(
        const int fromRowIndex,
        const int fromColumnIndex,
        const string fromText,
        const color fromColor
    ) {
        int cellIndex = fromRowIndex * this.getColumnCount() + fromColumnIndex;
        bool textChanged = this.displayedCellTexts[cellIndex] != fromText;
        bool colorChanged = this.displayedCellColors[cellIndex] != fromColor;
        if (!textChanged && !colorChanged) {
            return;
        }

        string objectName = this.getCellObjectName(
            fromRowIndex,
            fromColumnIndex
        );
        if (textChanged && ObjectSetString(this.chartId, objectName, OBJPROP_TEXT, fromText)) {
            this.displayedCellTexts[cellIndex] = fromText;
        }

        if (colorChanged && ObjectSetInteger(this.chartId, objectName, OBJPROP_COLOR, fromColor)) {
            this.displayedCellColors[cellIndex] = fromColor;
        }
    }

    /**
     * セルの説明文が変わった場合だけ反映する。
     *
     * @param fromRowIndex 表示行番号。
     * @param fromColumnIndex 列番号。
     * @param fromTooltip 説明文。
     */
    void setCellTooltip(const int fromRowIndex, const int fromColumnIndex, const string fromTooltip) {
        int cellIndex = fromRowIndex * this.getColumnCount() + fromColumnIndex;
        if (this.displayedCellTooltips[cellIndex] == fromTooltip) {
            return;
        }

        if (ObjectSetString(this.chartId, this.getCellObjectName(fromRowIndex, fromColumnIndex),
                OBJPROP_TOOLTIP, fromTooltip)) {
            this.displayedCellTooltips[cellIndex] = fromTooltip;
        }
    }

    /**
     * GMO目印の説明文が変わった場合だけ反映する。
     *
     * @param fromRowIndex 表示行番号。
     * @param fromTooltip 説明文。
     */
    void setGmoTooltip(const int fromRowIndex, const string fromTooltip) {
        if (this.displayedGmoTooltips[fromRowIndex] == fromTooltip) {
            return;
        }

        if (ObjectSetString(this.chartId, this.getGmoObjectName(fromRowIndex),
                OBJPROP_TOOLTIP, fromTooltip)) {
            this.displayedGmoTooltips[fromRowIndex] = fromTooltip;
        }
    }

    /**
     * 矩形ラベルを生成する。
     *
     * @param fromObjectName オブジェクト名。
     * @param fromXDistance X位置。
     * @param fromYDistance Y位置。
     * @param fromWidth 横幅。
     * @param fromHeight 高さ。
     * @param fromBackgroundColor 背景色。
     * @param fromBorderColor 枠線色。
     * @param fromZOrder Zオーダー。
     * @return 生成に成功した場合true。
     */
    bool createRectangle(
        const string fromObjectName,
        const int fromXDistance,
        const int fromYDistance,
        const int fromWidth,
        const int fromHeight,
        const color fromBackgroundColor,
        const color fromBorderColor,
        const int fromZOrder
    ) {
        if (!ObjectCreate(
            this.chartId,
            fromObjectName,
            OBJ_RECTANGLE_LABEL,
            0,
            0,
            0
        )) {
            return false;
        }

        ObjectSetInteger(this.chartId, fromObjectName, OBJPROP_CORNER, this.corner);
        ObjectSetInteger(this.chartId, fromObjectName, OBJPROP_XDISTANCE, fromXDistance);
        ObjectSetInteger(this.chartId, fromObjectName, OBJPROP_YDISTANCE, fromYDistance);
        ObjectSetInteger(this.chartId, fromObjectName, OBJPROP_XSIZE, fromWidth);
        ObjectSetInteger(this.chartId, fromObjectName, OBJPROP_YSIZE, fromHeight);
        ObjectSetInteger(
            this.chartId,
            fromObjectName,
            OBJPROP_BGCOLOR,
            fromBackgroundColor
        );
        ObjectSetInteger(this.chartId, fromObjectName, OBJPROP_BORDER_TYPE, BORDER_FLAT);
        ObjectSetInteger(this.chartId, fromObjectName, OBJPROP_COLOR, fromBorderColor);
        ObjectSetInteger(this.chartId, fromObjectName, OBJPROP_BACK, false);
        ObjectSetInteger(this.chartId, fromObjectName, OBJPROP_SELECTABLE, false);
        ObjectSetInteger(this.chartId, fromObjectName, OBJPROP_SELECTED, false);
        ObjectSetInteger(this.chartId, fromObjectName, OBJPROP_HIDDEN, true);
        ObjectSetInteger(this.chartId, fromObjectName, OBJPROP_ZORDER, fromZOrder);

        return true;
    }

    /**
     * 固定位置ラベルを生成する。
     *
     * @param fromObjectName オブジェクト名。
     * @param fromLeftOffset パネル左端からの位置。
     * @param fromTopOffset パネル上端からの位置。
     * @param fromFontSize 文字サイズ。
     * @param fromColor 文字色。
     * @param fromText 表示文字列。
     * @return 生成に成功した場合true。
     */
    bool createLabel(
        const string fromObjectName,
        const int fromLeftOffset,
        const int fromTopOffset,
        const int fromFontSize,
        const color fromColor,
        const string fromText
    ) {
        if (!ObjectCreate(this.chartId, fromObjectName, OBJ_LABEL, 0, 0, 0)) {
            return false;
        }

        ObjectSetInteger(this.chartId, fromObjectName, OBJPROP_CORNER, this.corner);
        ObjectSetInteger(
            this.chartId,
            fromObjectName,
            OBJPROP_ANCHOR,
            ANCHOR_LEFT_UPPER
        );
        ObjectSetInteger(
            this.chartId,
            fromObjectName,
            OBJPROP_XDISTANCE,
            this.xDistance + fromLeftOffset
        );
        ObjectSetInteger(
            this.chartId,
            fromObjectName,
            OBJPROP_YDISTANCE,
            this.yDistance + fromTopOffset
        );
        ObjectSetInteger(this.chartId, fromObjectName, OBJPROP_FONTSIZE, fromFontSize);
        ObjectSetInteger(this.chartId, fromObjectName, OBJPROP_COLOR, fromColor);
        ObjectSetString(this.chartId, fromObjectName, OBJPROP_FONT, this.fontName);
        ObjectSetString(this.chartId, fromObjectName, OBJPROP_TEXT, fromText);
        ObjectSetInteger(this.chartId, fromObjectName, OBJPROP_SELECTABLE, false);
        ObjectSetInteger(this.chartId, fromObjectName, OBJPROP_SELECTED, false);
        ObjectSetInteger(this.chartId, fromObjectName, OBJPROP_HIDDEN, true);
        ObjectSetInteger(this.chartId, fromObjectName, OBJPROP_ZORDER, 2);

        return true;
    }

    /**
     * 全列数を取得する。
     *
     * @return 全列数。
     */
    int getColumnCount() {
        return 6;
    }

    /**
     * 500pxに通貨ペア・売買・両期間の順位差・候補・任意の継続率を配置する。
     */
    int getColumnLeftOffset(const int fromColumnIndex) {
        int positions[] = {14, 125, 192, 269, 348, 439};

        return positions[fromColumnIndex];
    }

    /**
     * 継続率を有効にした場合のみ参考列の見出しを表示する。
     */
    string getHeaderText(const int fromColumnIndex) {
        string labels[] = {"通貨ペア", "売買", "長中期", "中短期", "候補", "3h"};
        if (fromColumnIndex == 5 && !this.continuationMode) {
            return " ";
        }

        return labels[fromColumnIndex];
    }

    /**
     * 列ヘッダーのオブジェクト名を取得する。
     *
     * @param fromColumnIndex 列番号。
     * @return オブジェクト名。
     */
    string getHeaderObjectName(const int fromColumnIndex) {
        return this.objectPrefix
            + "Header_"
            + IntegerToString(fromColumnIndex);
    }

    /**
     * セルのオブジェクト名を取得する。
     *
     * @param fromRowIndex 行番号。
     * @param fromColumnIndex 列番号。
     * @return オブジェクト名。
     */
    string getCellObjectName(
        const int fromRowIndex,
        const int fromColumnIndex
    ) const {
        return this.objectPrefix
            + "Row_" + IntegerToString(fromRowIndex)
            + "_Column_" + IntegerToString(fromColumnIndex);
    }

    /**
     * GMO目印のオブジェクト名を取得する。
     *
     * @param fromRowIndex 行番号。
     * @return オブジェクト名。
     */
    string getGmoObjectName(const int fromRowIndex) const {
        return this.objectPrefix + "Gmo_" + IntegerToString(fromRowIndex);
    }

    /**
     * 候補一覧専用オブジェクトを削除する。
     */
    void destroyObjects() {
        ObjectsDeleteAll(this.chartId, this.objectPrefix, 0, -1);
        this.created = false;
        this.readyHighlightEnabled = false;
        this.displayedSelectedRow = -2;
        this.hasNewMarkers = false;
        ArrayResize(this.displayedSymbols, 0);
        ArrayResize(this.displayedReady, 0);
        ArrayResize(this.displayedBuy, 0);
        ArrayResize(this.displayedNewGroup, 0);
        ArrayResize(this.displayedGmo, 0);
        ArrayResize(this.clearedRows, 0);
        ArrayResize(this.displayedCellTexts, 0);
        ArrayResize(this.displayedCellColors, 0);
        ArrayResize(this.displayedCellTooltips, 0);
        ArrayResize(this.displayedGmoTooltips, 0);
    }
};

#endif // MSTNG_DRAW_CURRENCY_STRENGTH_ENTRY_CANDIDATE_LIST_MQH
