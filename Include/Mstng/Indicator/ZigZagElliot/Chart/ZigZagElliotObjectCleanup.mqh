//+------------------------------------------------------------------+
//|                                    ZigZagElliotObjectCleanup.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZIGZAG_ELLIOT_OBJECT_CLEANUP_MQH
#define MSTNG_ZIGZAG_ELLIOT_OBJECT_CLEANUP_MQH

#include <Mstng\Constant\Constant.mqh>
#include <Mstng\Draw\Alert\DrawZigZagElliotEntryLines.mqh>
#include <Mstng\Draw\Alert\ElliotAlertObjectName.mqh>
#include <Mstng\Draw\Chart\DrawChartRedrawBatch.mqh>
#include <Mstng\Draw\Observation\M5ObservationObjectName.mqh>
#include <Mstng\Draw\Panel\ElliotPanelObjectName.mqh>
#include <Mstng\Draw\Wave\DrawWaveObjectCache.mqh>
#include <Mstng\Draw\Wave\ZigZag\DrawZigZagLineCache.mqh>

/**
 * 他の表示に属するオブジェクトを巻き込まないよう回収対象を区別する。
 */
enum ZigZagElliotCleanupTarget {
    cleanupDatabaseAlert,
    cleanupElliotPanel,
    cleanupM5Observation,
    cleanupAllDisplays,
    cleanupNotOwned
};

/**
 * 1回の一覧走査で確認する対象と、表示ごとに残す現行世代の接頭辞。
 */
struct ZigZagElliotCleanupScope {
    /** 対象の表示種別または全種類。 */
    ZigZagElliotCleanupTarget target;

    /** 現在のDBアラート。 */
    string alertPrefix;

    /** 現在の波動パネル。 */
    string panelPrefix;

    /** 現在の保存観測。 */
    string observationPrefix;

    /** 稼働中にパネルの所有者が未確定ならtrue。 */
    bool waitForPanel;
};

/**
 * ZigZagElliotの起動中・終了時に残った所有オブジェクトを削除する。
 * 各Controllerの解放後に呼び、固定名・接頭辞による最終削除を一箇所にまとめる。
 */
class ZigZagElliotObjectCleanup {
public:
    /**
     * 次回の稼働中イベントで旧世代の回収を開始する。
     */
    void reset() {
        this.pending = true;
    }

    /**
     * アラート・パネル・保存観測に回収待ちが残っているかを返す。
     */
    bool isPending() const { return this.pending; }

    /**
     * 現在の所有者を残し、すべての確認が完了するまで次のイベントで再試行する。
     */
    void collect(const string fromAlertPrefix, const string fromPanelPrefix, const string fromObservationPrefix) {
        if (!this.pending) {
            return;
        }

        this.pending = !clearOrphans(true, cleanupAllDisplays, fromAlertPrefix, fromPanelPrefix, fromObservationPrefix);
    }

    /**
     * 旧世代の3種類を一括回収し、固定名のオブジェクトを従来の順序で削除する。
     */
    static void clear() {
        ZigZagElliotObjectCleanup::clearOrphans(false, cleanupAllDisplays, "", "", "");
        DrawZigZagElliotEntryLines::clear();
        ObjectsDeleteAll(0, Constant::PREFIX, 0, -1);
        ObjectsDeleteAll(0, DrawZigZagLineCache::getPrefix(), 0, -1);
        ObjectsDeleteAll(0, DrawWaveObjectCache::getPrefix(), 0, -1);

        string prefixSuffixes[] = {
            "ZigZagElliotRound", "ZigZagElliotInfo", ElliotAlertObjectName::LIVE_ARROW,
            "CurrencyStrengthPairRank", "Ema200Label", "JapanTimeAxis",
            "ZigZagElliotProcessingTime", ElliotAlertObjectName::LIVE_TEXT
        };
        for (int i = 0; i < ArraySize(prefixSuffixes); i++) {
            ObjectsDeleteAll(0, Constant::PREFIX_FIXED + prefixSuffixes[i], 0, -1);
        }

        string buttonSuffixes[] = {
            "ElliotInfoButton", "ElliotInfoModeButton", "ElliotVerticalFitButton"
        };
        for (int i = 0; i < ArraySize(buttonSuffixes); i++) {
            ObjectDelete(0, Constant::PREFIX_FIXED + buttonSuffixes[i]);
        }

        DrawChartRedrawBatch::request();
    }

    /**
     * 単独稼働時または全インスタンス終了後に、管理外の旧パネルを回収する。
     * 一覧取得失敗・複数稼働時は他インスタンスを保護し、現在の全描画世代も残す。
     *
     * @param fromActiveInstance 表示イベントから呼ぶ場合true。
     * @param fromKeepPrefix 現在のパネルの所有接頭辞。
     * @return 回収完了または他インスタンス保護の場合true。確認・削除失敗はfalse。
     */
    static bool clearOrphanedPanels(const bool fromActiveInstance, const string fromKeepPrefix = "") {
        if (fromActiveInstance && StringLen(fromKeepPrefix) == 0) {
            return false;
        }

        return clearOrphans(fromActiveInstance, cleanupElliotPanel, "", fromKeepPrefix, "");
    }

    /**
     * DB表示が無効な場合も、単独稼働を確認した上で旧世代のアラートを回収する。
     */
    static bool clearOrphanedAlerts(const bool fromActiveInstance, const string fromKeepPrefix = "") {
        return clearOrphans(fromActiveInstance, cleanupDatabaseAlert, fromKeepPrefix, "", "");
    }

    /**
     * MT5のチャート復元で残った旧世代の保存観測を回収する。表示無効時は保護する世代がない。
     */
    static bool clearOrphanedObservations(const bool fromActiveInstance, const string fromKeepPrefix = "") {
        return clearOrphans(fromActiveInstance, cleanupM5Observation, "", "", fromKeepPrefix);
    }

private:
    /** 稼働中の旧アラート・旧パネル・旧保存観測の回収待ち。 */
    bool pending;

    /**
     * 他インスタンスと現在の描画を保護し、対象の名前と型が一致した場合だけ削除する。
     * @param fromTarget 回収対象の表示種別。
     */
    static bool clearOrphans(const bool fromActiveInstance, const ZigZagElliotCleanupTarget fromTarget,
            const string fromAlertPrefix, const string fromPanelPrefix, const string fromObservationPrefix) {
        if (fromActiveInstance && ChartWindowFind() != 0) {
            return false;
        }

        int instanceCount = countInstances();
        if (instanceCount < 0 || (fromActiveInstance && instanceCount == 0)) {
            return false;
        }

        // パネルの接頭辞が未確定でも、無効な表示を含む残りの2種類は回収できる。
        ZigZagElliotCleanupScope scope;
        scope.target = fromTarget;
        scope.alertPrefix = fromAlertPrefix;
        scope.panelPrefix = fromPanelPrefix;
        scope.observationPrefix = fromObservationPrefix;
        scope.waitForPanel = fromActiveInstance && fromPanelPrefix == ""
            && (fromTarget == cleanupAllDisplays || fromTarget == cleanupElliotPanel);
        if (instanceCount > 1 || (!fromActiveInstance && instanceCount > 0)) {
            return !scope.waitForPanel;
        }

        return removeOrphans(scope) && !scope.waitForPanel;
    }

    /**
     * メインチャートに残る通常版の数を返す。確認できなければ負数で再試行を促す。
     */
    static int countInstances() {
        ResetLastError();
        int indicatorCount = ChartIndicatorsTotal(0, 0);
        if (GetLastError() != 0 || indicatorCount < 0) {
            return -1;
        }

        int instanceCount = 0;
        for (int i = 0; i < indicatorCount; i++) {
            ResetLastError();
            string indicatorName = ChartIndicatorName(0, 0, i);
            if (GetLastError() != 0 || indicatorName == "") {
                return -1;
            }

            if (indicatorName == "ZigZagElliot" || StringFind(indicatorName, "ZigZagElliot(") == 0) {
                instanceCount++;
            }
        }

        return instanceCount;
    }

    /**
     * 現行の接頭辞を種別ごとに保護し、名前が該当する場合だけ型確認へ進める。
     */
    static ZigZagElliotCleanupTarget resolveTarget(const string fromName, const ZigZagElliotCleanupScope &fromScope) {
        bool allDisplays = fromScope.target == cleanupAllDisplays;
        if ((allDisplays || fromScope.target == cleanupDatabaseAlert)
                && matchesOrphanName(fromName, fromScope.alertPrefix, cleanupDatabaseAlert)) {
            return cleanupDatabaseAlert;
        }

        if (!fromScope.waitForPanel && (allDisplays || fromScope.target == cleanupElliotPanel)
                && matchesOrphanName(fromName, fromScope.panelPrefix, cleanupElliotPanel)) {
            return cleanupElliotPanel;
        }

        if ((allDisplays || fromScope.target == cleanupM5Observation)
                && matchesOrphanName(fromName, fromScope.observationPrefix, cleanupM5Observation)) {
            return cleanupM5Observation;
        }

        return cleanupNotOwned;
    }

    /**
     * 現在の表示を除き、指定した表示種別の候補だけを型確認の対象にする。
     */
    static bool matchesOrphanName(const string fromName, const string fromKeepPrefix,
            const ZigZagElliotCleanupTarget fromTarget) {
        if (fromKeepPrefix != "" && StringFind(fromName, fromKeepPrefix) == 0) {
            return false;
        }

        if (fromTarget == cleanupElliotPanel) {
            return ElliotPanelObjectName::isPanelObjectName(fromName);
        }

        if (fromTarget == cleanupM5Observation) {
            return StringFind(fromName, M5ObservationObjectName::PREFIX) == 0;
        }

        return StringFind(fromName, ElliotAlertObjectName::DB_PREFIX) == 0;
    }

    /**
     * 名前に対応する種類のオブジェクトだけを削除対象にする。
     */
    static bool matchesOrphanType(const string fromName, const ENUM_OBJECT fromType,
            const ZigZagElliotCleanupTarget fromTarget) {
        if (fromTarget == cleanupElliotPanel) {
            return fromType == OBJ_LABEL || fromType == OBJ_RECTANGLE_LABEL || fromType == OBJ_BUTTON;
        }

        if (fromTarget == cleanupM5Observation) {
            return M5ObservationObjectName::matches(fromName, fromType);
        }

        return isDatabaseAlertObject(fromName, fromType);
    }

    /**
     * 末尾から削除し、取得または削除に失敗した場合は再試行を要求する。
     */
    static bool removeOrphans(const ZigZagElliotCleanupScope &fromScope) {
        ResetLastError();
        int objectCount = ObjectsTotal(0, 0, -1);
        if (GetLastError() != 0 || objectCount < 0) {
            return false;
        }

        bool succeeded = true;
        bool changed = false;
        for (int i = objectCount - 1; i >= 0; i--) {
            if (!removeOrphanAt(i, fromScope, changed)) {
                succeeded = false;
            }
        }

        if (changed) {
            DrawChartRedrawBatch::request();
        }

        return succeeded;
    }

    /**
     * 名前と型が一致した残存オブジェクトだけを削除し、削除確認後に再描画対象とする。
     * @param fromChanged 一覧内で1件でも削除できた場合にtrueを保持する。
     * @return 対象外または削除成功ならtrue。取得・削除失敗ならfalse。
     */
    static bool removeOrphanAt(const int fromIndex, const ZigZagElliotCleanupScope &fromScope,
            bool &fromChanged) {
        ResetLastError();
        string name = ObjectName(0, fromIndex, 0, -1);
        if (GetLastError() != 0 || name == "") {
            return false;
        }

        ZigZagElliotCleanupTarget target = resolveTarget(name, fromScope);
        if (target == cleanupNotOwned) {
            return true;
        }

        ResetLastError();
        ENUM_OBJECT objectType = (ENUM_OBJECT)ObjectGetInteger(0, name, OBJPROP_TYPE);
        if (GetLastError() != 0) {
            return false;
        }

        if (!matchesOrphanType(name, objectType, target)) {
            return true;
        }

        if (!ObjectDelete(0, name) || ObjectFind(0, name) >= 0) {
            return false;
        }

        fromChanged = true;

        return true;
    }

    /**
     * 生成時の世代番号・種類・オブジェクト型がDB描画の命名形式に一致するか確認する。
     */
    static bool isDatabaseAlertObject(const string fromName, const ENUM_OBJECT fromType) {
        int prefixLength = StringLen(ElliotAlertObjectName::DB_PREFIX);
        int generationEnd = StringFind(fromName, "-", prefixLength);
        if (generationEnd <= prefixLength) {
            return false;
        }

        for (int i = prefixLength; i < generationEnd; i++) {
            ushort character = StringGetCharacter(fromName, i);
            if (character < '0' || character > '9') {
                return false;
            }
        }

        string suffix = StringSubstr(fromName, generationEnd + 1);

        return (fromType == OBJ_LABEL && StringFind(suffix, ElliotAlertObjectName::MARKER) == 0
                && StringLen(suffix) > StringLen(ElliotAlertObjectName::MARKER))
            || (fromType == OBJ_TREND && StringFind(suffix, ElliotAlertObjectName::LINK) == 0
                && StringLen(suffix) > StringLen(ElliotAlertObjectName::LINK))
            || (fromType == OBJ_VLINE && StringFind(suffix, ElliotAlertObjectName::ENTRY) == 0
                && StringLen(suffix) > StringLen(ElliotAlertObjectName::ENTRY));
    }
};

#endif
