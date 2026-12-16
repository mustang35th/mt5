//+------------------------------------------------------------------+
//|                            ZigZagElliotMonitorTargetRegistry.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZIGZAG_ELLIOT_MONITOR_TARGET_REGISTRY_MQH
#define MSTNG_ZIGZAG_ELLIOT_MONITOR_TARGET_REGISTRY_MQH

#include <Arrays\ArrayObj.mqh>
#include <Mstng\Constant\SymbolNameInfoAll.mqh>
#include <Mstng\Indicator\ZigZagElliotMonitor\Scan\ZigZagElliotMonitorSymbolState.mqh>
#include <Mstng\Indicator\ZigZagElliotMonitor\Scan\ZigZagElliotMonitorTarget.mqh>

/**
 * 全28通貨の状態と、選択中の通貨を参照する一覧を所有する。
 * 対象切替時は差分だけを初期化・解放し、巡回位置や進捗表示は呼出側が管理する。
 */
class ZigZagElliotMonitorTargetRegistry {
public:
    /**
     * 対象一覧が未作成の状態を設定する。
     */
    ZigZagElliotMonitorTargetRegistry() {
        this.selectedStates = NULL;
        this.targetMode = ZIGZAG_MONITOR_TARGET_ALL;
    }

    /**
     * 所有する一覧と通貨状態を解放する。
     */
    ~ZigZagElliotMonitorTargetRegistry() {
        this.destroy();
    }

    /**
     * 全28通貨の軽い状態を正規名順に作成する。選択中一覧はapplyTargetModeで設定する。
     * 非対象の銘柄を気配値へ追加しないよう、銘柄解決は評価・手動表示まで行わない。
     */
    bool buildTargets() {
        this.destroy();

        SymbolNameInfoAll symbols;
        symbols.setAll();

        string targetNames[];
        int count = 0;
        for (int i = 0; i < symbols.size(); i++) {
            SymbolNameInfo *info = symbols.getSymbolNameInfo(i);
            if (info == NULL || !info.isTarget) {
                continue;
            }

            if (ArrayResize(targetNames, count + 1) != count + 1) {
                return false;
            }

            targetNames[count] = info.symbolName;
            count++;
        }

        for (int i = 0; i < count - 1; i++) {
            for (int j = i + 1; j < count; j++) {
                if (StringCompare(targetNames[i], targetNames[j]) > 0) {
                    string swapName = targetNames[i];
                    targetNames[i] = targetNames[j];
                    targetNames[j] = swapName;
                }
            }
        }

        for (int i = 0; i < count; i++) {
            ZigZagElliotMonitorSymbolState *state = new ZigZagElliotMonitorSymbolState(
                targetNames[i], "");
            if (state == NULL) {
                return false;
            }

            if (!this.states.Add(state)) {
                delete state;

                return false;
            }
        }

        return count > 0;
    }

    /**
     * 次の非所有一覧を完成させてから対象を交換し、追加・除外された通貨だけを更新する。
     * 準備に失敗した場合は現在の選択と全通貨の状態を変更しない。
     */
    bool applyTargetMode(const ENUM_ZIGZAG_MONITOR_TARGET fromTargetMode) {
        if (!ZigZagElliotMonitorTarget::isValid(fromTargetMode)) {
            return false;
        }

        if (this.selectedStates != NULL && this.targetMode == fromTargetMode) {
            return true;
        }

        CArrayObj *nextStates = new CArrayObj();
        if (nextStates == NULL) {
            return false;
        }

        nextStates.FreeMode(false);
        for (int i = 0; i < this.states.Total(); i++) {
            ZigZagElliotMonitorSymbolState *state = this.states.At(i);
            if (state == NULL || !this.targetSelector.isSelected(state.canonicalSymbolName, fromTargetMode)) {
                continue;
            }

            if (!nextStates.Add(state)) {
                delete nextStates;

                return false;
            }
        }

        if (nextStates.Total() == 0) {
            delete nextStates;

            return false;
        }

        CArrayObj *previousStates = this.selectedStates;
        this.selectedStates = nextStates;
        for (int i = 0; i < this.states.Total(); i++) {
            ZigZagElliotMonitorSymbolState *state = this.states.At(i);
            if (state == NULL) {
                continue;
            }

            bool wasSelected = previousStates != NULL
                && this.targetSelector.isSelected(state.canonicalSymbolName, this.targetMode);
            bool selected = this.targetSelector.isSelected(state.canonicalSymbolName, fromTargetMode);
            if (wasSelected && !selected) {
                state.releaseAnalysisResources();
            } else if (!wasSelected && selected) {
                state.resetForMonitoring();
            }
        }

        this.targetMode = fromTargetMode;
        if (previousStates != NULL) {
            delete previousStates;
        }

        return true;
    }

    /**
     * 選択中の非所有一覧を借用する。切替成功またはdestroyで参照が無効になる。
     * 呼出側は一覧や通貨状態を削除しない。
     */
    CArrayObj *getSelectedStates() {
        return this.selectedStates;
    }

    /**
     * 既存28通貨とGMOフラグによる対象判定を返す。
     */
    bool isSelected(const string fromCanonicalSymbolName, const ENUM_ZIGZAG_MONITOR_TARGET fromMode) {
        return this.targetSelector.isSelected(fromCanonicalSymbolName, fromMode);
    }

    /**
     * 確認済み件数と判定対象足をリセットし、シグナル回数を保持して現在の足を再確認する。
     */
    void resetSelectedForMonitoring() {
        if (this.selectedStates == NULL) {
            return;
        }

        for (int i = 0; i < this.selectedStates.Total(); i++) {
            ZigZagElliotMonitorSymbolState *state = this.selectedStates.At(i);
            if (state == NULL) {
                continue;
            }

            state.resetForMonitoring();
        }
    }

    /**
     * 非所有の選択一覧を先に解放し、その後で全通貨の状態を解放する。
     * 借用中の通貨強弱取得先は、呼出側がこの処理の後に解放する。
     */
    void destroy() {
        if (this.selectedStates != NULL) {
            delete this.selectedStates;
            this.selectedStates = NULL;
        }

        this.states.Clear();
        this.targetMode = ZIGZAG_MONITOR_TARGET_ALL;
    }

private:
    /** 全28通貨を所有し、対象切替中もシグナル回数と直近成立を保持する。 */
    CArrayObj states;

    /** 選択中の通貨を参照する非所有一覧。一覧自体はこのクラスが所有する。 */
    CArrayObj *selectedStates;

    /** 選択中一覧に適用した対象モード。 */
    ENUM_ZIGZAG_MONITOR_TARGET targetMode;

    /** 既存28通貨とGMO対象フラグ。 */
    ZigZagElliotMonitorTarget targetSelector;
};

#endif // MSTNG_ZIGZAG_ELLIOT_MONITOR_TARGET_REGISTRY_MQH
