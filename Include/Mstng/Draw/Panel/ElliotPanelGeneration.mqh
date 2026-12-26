//+------------------------------------------------------------------+
//|                                        ElliotPanelGeneration.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DRAW_ELLIOT_PANEL_GENERATION_MQH
#define MSTNG_DRAW_ELLIOT_PANEL_GENERATION_MQH

#include <Mstng\Common\DrawWorkload.mqh>
#include <Mstng\Draw\Panel\ElliotPanelElements.mqh>

/**
 * パネルの描画世代を切り替え、新表示の完成までは旧表示を維持する。
 */
class ElliotPanelGeneration {
public:
    /**
     * 初回は旧世代を持たず、既存の接頭辞で描画する。
     */
    ElliotPanelGeneration() {
        this.previousObjects = NULL;
        this.previousObjectPrefix = "";
        this.frontPending = false;
    }

    /**
     * 次の描画時にパネルを前面へ移す。
     */
    void requestFront() {
        this.frontPending = true;
    }

    /**
     * 前面化要求が保留されているかを返す。
     */
    bool needsFront() {
        return this.frontPending;
    }

    /**
     * 失敗時に戻せる旧表示があるかを返す。
     */
    bool isReplacing() {
        return this.previousObjects != NULL;
    }

    /**
     * 描画対象を準備し、必要なら旧表示を保持したまま新世代へ切り替える。
     */
    bool begin(ElliotPanelElements &fromElements, const long fromChartId,
            const string fromPrefix, const bool fromReplace) {
        if (fromElements.objects == NULL) {
            fromElements.objects = new DrawChartObjectRegistry(true);
            if (fromElements.objects == NULL) {
                return false;
            }
        }

        if (fromReplace) {
            DrawChartObjectRegistry *replacement = new DrawChartObjectRegistry(true);
            if (replacement == NULL) {
                return false;
            }

            this.previousObjects = fromElements.objects;
            this.previousObjectPrefix = fromElements.objectPrefix;
            fromElements.objects = replacement;
            fromElements.objectPrefix = fromPrefix + "L1-";
            if (this.previousObjectPrefix == fromElements.objectPrefix) {
                fromElements.objectPrefix = fromPrefix + "L0-";
            }
        }

        fromElements.objects.begin(fromChartId, fromReplace);

        return true;
    }

    /**
     * 不要な要素だけを回収し、完成した新世代がある場合だけ旧世代を解放する。
     */
    bool complete(ElliotPanelElements &fromElements) {
        bool success = fromElements.drawingSucceeded;
        if (success) {
            success = fromElements.objects.finish();
        }

        if (this.previousObjects != NULL) {
            if (success) {
                success = fromElements.objects.show();
            }
            if (success) {
                this.releasePrevious();
            } else {
                fromElements.objects.clear();
                delete fromElements.objects;
                fromElements.objects = this.previousObjects;
                this.previousObjects = NULL;
                fromElements.objectPrefix = this.previousObjectPrefix;
                this.previousObjectPrefix = "";
                this.frontPending = true;
            }
        }

        if (success) {
            this.frontPending = false;
        }

        return success;
    }

    /**
     * 描画中の両世代を回収し、次回は元の接頭辞から開始する。
     * @return 所有する接頭辞の一括削除が成功した場合true。削除対象がない場合も含む。
     */
    bool clear(ElliotPanelElements &fromElements, const long fromChartId, const string fromPrefix) {
        if (fromElements.objects != NULL) {
            fromElements.objects.clear();
        }
        this.releasePrevious();
        fromElements.objectPrefix = fromPrefix;
        this.frontPending = false;

        // 個別削除の失敗や管理外になった旧世代も、自分の接頭辞に限って回収する。
        if (StringLen(fromPrefix) == 0) {
            return true;
        }

        DrawWorkload::recordCheck(panelHiddenCleanup);
        ResetLastError();
        int deleted = ObjectsDeleteAll(fromChartId, fromPrefix, 0, -1);

        return deleted >= 0 && GetLastError() == 0;
    }

private:
    /** 新世代が完成するまで保持する旧世代。 */
    DrawChartObjectRegistry *previousObjects;

    /** 新世代の作成に失敗した場合に戻す接頭辞。 */
    string previousObjectPrefix;

    /** 新しい世代で前面へ配置する場合true。 */
    bool frontPending;

    /**
     * 保持していた旧世代だけを解放する。
     */
    void releasePrevious() {
        if (this.previousObjects != NULL) {
            this.previousObjects.clear();
            delete this.previousObjects;
            this.previousObjects = NULL;
        }

        this.previousObjectPrefix = "";
    }
};

#endif
