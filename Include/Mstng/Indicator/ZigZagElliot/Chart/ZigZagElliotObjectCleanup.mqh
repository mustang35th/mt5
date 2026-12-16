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
#include <Mstng\Draw\Wave\DrawWaveObjectCache.mqh>
#include <Mstng\Draw\Wave\ZigZag\DrawZigZagLineCache.mqh>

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
     * アラートまたはパネルに回収待ちが残っているかを返す。
     */
    bool isPending() const { return this.pending; }

    /**
     * 現在の所有者を残し、両方の確認が完了するまで次のイベントで再試行する。
     */
    void collect(const string fromAlertPrefix, const string fromPanelPrefix) {
        if (!this.pending) {
            return;
        }

        bool alertsCleaned = clearOrphanedAlerts(true, fromAlertPrefix);
        bool panelsCleaned = clearOrphanedPanels(true, fromPanelPrefix);
        this.pending = !alertsCleaned || !panelsCleaned;
    }

    /**
     * 初期化失敗や異常終了で残ったオブジェクトを、従来と同じ範囲・順序で削除する。
     */
    static void clear() {
        ZigZagElliotObjectCleanup::clearOrphanedAlerts(false);
        ZigZagElliotObjectCleanup::clearOrphanedPanels(false);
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

        return clearOrphans(fromActiveInstance, fromKeepPrefix, true);
    }

    /**
     * DB表示が無効な場合も、単独稼働を確認した上で旧世代のアラートを回収する。
     */
    static bool clearOrphanedAlerts(const bool fromActiveInstance, const string fromKeepPrefix = "") {
        return clearOrphans(fromActiveInstance, fromKeepPrefix, false);
    }

private:
    /** 稼働中の旧アラート・旧パネルの回収待ち。 */
    bool pending;

    /**
     * 他インスタンスと現在の描画を保護し、対象の名前と型が一致した場合だけ削除する。
     * @param fromPanel パネルを回収する場合true、DBアラートの場合false。
     */
    static bool clearOrphans(const bool fromActiveInstance, const string fromKeepPrefix, const bool fromPanel) {
        if (fromActiveInstance && ChartWindowFind() != 0) {
            return false;
        }

        ResetLastError();
        int indicatorCount = ChartIndicatorsTotal(0, 0);
        if (GetLastError() != 0 || indicatorCount < 0) {
            return false;
        }

        int instanceCount = 0;
        for (int i = 0; i < indicatorCount; i++) {
            ResetLastError();
            string indicatorName = ChartIndicatorName(0, 0, i);
            if (GetLastError() != 0 || indicatorName == "") {
                return false;
            }

            if (indicatorName == "ZigZagElliot" || StringFind(indicatorName, "ZigZagElliot(") == 0) {
                instanceCount++;
            }
        }

        if (fromActiveInstance && instanceCount == 0) {
            return false;
        }

        if (instanceCount > 1 || (!fromActiveInstance && instanceCount > 0)) {
            return true;
        }

        ResetLastError();
        int objectCount = ObjectsTotal(0, 0, -1);
        if (GetLastError() != 0 || objectCount < 0) {
            return false;
        }

        bool succeeded = true;
        bool changed = false;
        for (int i = objectCount - 1; i >= 0; i--) {
            ResetLastError();
            string name = ObjectName(0, i, 0, -1);
            if (GetLastError() != 0 || name == "") {
                succeeded = false;
                continue;
            }

            if (fromKeepPrefix != "" && StringFind(name, fromKeepPrefix) == 0) {
                continue;
            }

            if ((fromPanel && !isPanelObjectName(name))
                    || (!fromPanel && StringFind(name, ElliotAlertObjectName::DB_PREFIX) != 0)) {
                continue;
            }

            ResetLastError();
            ENUM_OBJECT objectType = (ENUM_OBJECT)ObjectGetInteger(0, name, OBJPROP_TYPE);
            if (GetLastError() != 0) {
                succeeded = false;
                continue;
            }

            if (fromPanel) {
                if (objectType != OBJ_LABEL && objectType != OBJ_RECTANGLE_LABEL && objectType != OBJ_BUTTON) {
                    continue;
                }
            } else if (!isDatabaseAlertObject(name, objectType)) {
                continue;
            }

            if (!ObjectDelete(0, name) || ObjectFind(0, name) >= 0) {
                succeeded = false;
                continue;
            }

            changed = true;
        }

        if (changed) {
            DrawChartRedrawBatch::request();
        }

        return succeeded;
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

    /**
     * 通常版のパネル名（ZzePanel-数値-要素名）だけを識別する。
     */
    static bool isPanelObjectName(const string fromName) {
        string prefix = "ZzePanel-";
        if (StringFind(fromName, prefix) != 0) {
            return false;
        }

        int start = StringLen(prefix);
        int separator = StringFind(fromName, "-", start);
        if (separator <= start || separator >= StringLen(fromName) - 1) {
            return false;
        }

        for (int i = start; i < separator; i++) {
            ushort character = StringGetCharacter(fromName, i);
            if (character < '0' || character > '9') {
                return false;
            }
        }

        return true;
    }
};

#endif
