//+------------------------------------------------------------------+
//|                                        DrawHistoryPanelStack.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DRAW_HISTORY_PANEL_STACK_MQH
#define MSTNG_DRAW_HISTORY_PANEL_STACK_MQH

/**
 * 履歴画面が所有するパネルの表示順とクリック優先順位を一括管理する。
 * 新しい要素または前面変更がある時だけ作り直し、編集中の入力欄は触らない。
 */
class DrawHistoryPanelStack {
public:
    /**
     * 表・操作欄・右側パネルの初期順を設定する。
     */
    DrawHistoryPanelStack() {
        this.chartId = 0;
        this.prefix = "";
        this.editingName = "";
        this.deferredGroup = -1;
        this.pendingRank = 7;
        for (int i = 0; i < 6; i++) {
            this.order[i] = i;
        }
    }

    /**
     * この履歴画面の接頭辞だけを操作対象にする。
     */
    void initialize(const long fromChartId, const string fromPrefix) {
        this.chartId = fromChartId;
        this.prefix = fromPrefix;
    }

    /**
     * 選択変更で同名要素を作り直した場合も、表示順を再確認する。
     */
    void invalidate() { ArrayFree(this.previousNames); }

    /**
     * クリック対象の所属を判別する。0=表、1=操作、2=期間、3=情報、4=Run一覧、5=Alert一覧。
     */
    int groupOf(const string fromName) {
        if (this.prefix == "" || StringFind(fromName, this.prefix) != 0) {
            return -2;
        }

        string name = StringSubstr(fromName, StringLen(this.prefix));
        if (StringFind(name, "Panel-") == 0) { return 0; }
        if (StringFind(name, "List-") == 0) { return 5; }
        if (StringFind(name, "Ui-Option-") == 0) { return 6; }
        if (StringFind(name, "Ui-Conditions-") == 0) { return 3; }
        if (StringFind(name, "Ui-RunList-") == 0) { return 4; }
        if (StringFind(name, "Ui-Scope") == 0 || name == "Ui-ApplyScope" || name == "Ui-RunListOpen") {
            return 2;
        }

        if (StringFind(name, "Ui-") == 0) { return 1; }

        return -1;
    }

    /**
     * パネルを最前面へ移動する。既に最前面なら再生成を要求しない。
     */
    void activate(const int fromGroup) {
        if (fromGroup < 0 || fromGroup >= 6 || this.order[5] == fromGroup) {
            return;
        }

        int position = this.rank(fromGroup);
        this.pendingRank = (int)MathMin(this.pendingRank, position);
        for (int i = position; i < 5; i++) {
            this.order[i] = this.order[i + 1];
        }

        this.order[5] = fromGroup;
    }

    /**
     * 入力欄の編集開始後は前面化を保留する。元のオブジェクト名はクリック処理中に変えない。
     */
    void onClick(const string fromName) {
        int group = this.groupOf(fromName);
        if (group < 0) {
            this.editingName = "";
            this.deferredGroup = -1;
            return;
        }

        this.editingName = "";
        this.deferredGroup = -1;
        if ((ENUM_OBJECT)ObjectGetInteger(this.chartId, fromName, OBJPROP_TYPE) == OBJ_EDIT) {
            this.editingName = fromName;
            this.deferredGroup = group;
            return;
        }
        if (group == 6) {
            group = 1;
        }

        this.activate(group);
    }

    /**
     * 入力確定後に保留していた表示順を反映可能にする。
     */
    void endEdit() {
        this.editingName = "";
        this.activate(this.deferredGroup);
        this.deferredGroup = -1;
    }

    /**
     * 新しい描画が割り込んだ位置以降のパネルだけを、クリック順に復元する。
     */
    bool apply() {
        string names[];
        this.collect(names);
        int firstRank = this.pendingRank;

        for (int i = 0; i < ArraySize(names); i++) {
            bool known = false;
            for (int j = 0; j < ArraySize(this.previousNames); j++) {
                if (names[i] == this.previousNames[j]) {
                    known = true;
                    break;
                }
            }

            if (!known) {
                firstRank = (int)MathMin(firstRank, MathMax(0, this.rank(this.groupOf(names[i]))));
            }
        }

        // ZORDERは表示順とは別なので、毎回同じグループ順から設定する。
        this.applyPriorities(names);
        if (this.editingName != "" && ObjectFind(this.chartId, this.editingName) >= 0) {
            return true;
        }

        this.editingName = "";
        for (int i = firstRank; i <= 6; i++) {
            int group = 6;
            if (i < 6) {
                group = this.order[i];
            }

            if (!this.raiseGroup(names, group)) {
                return false;
            }
        }

        ArrayCopy(this.previousNames, names);
        ArrayResize(this.previousNames, ArraySize(names));
        this.pendingRank = 7;

        return true;
    }

private:
    /** 描画先。 */
    long chartId;

    /** 履歴画面が所有する接頭辞。 */
    string prefix;

    /** 背面から前面へのグループ順。 */
    int order[6];

    /** 直前の描画要素名。 */
    string previousNames[];

    /** 編集中のOBJ_EDIT名。 */
    string editingName;

    /** 入力確定後に前面化するグループ。 */
    int deferredGroup;

    /** クリックにより順序が変わった最も背面の順位。7は変更なし。 */
    int pendingRank;

    /**
     * グループの表示順位を返す。波動等は-1、選択メニューは常に6。
     */
    int rank(const int fromGroup) {
        if (fromGroup < 0 || fromGroup == 6) {
            return fromGroup;
        }

        for (int i = 0; i < 6; i++) {
            if (this.order[i] == fromGroup) {
                return i;
            }
        }

        return -1;
    }

    /**
     * この履歴画面の要素だけを列挙する。
     */
    void collect(string &fromNames[]) {
        ArrayFree(fromNames);
        int count = ObjectsTotal(this.chartId, 0, -1);
        for (int i = 0; i < count; i++) {
            string name = ObjectName(this.chartId, i, 0, -1);
            if (StringFind(name, this.prefix) != 0 || StringFind(name, this.prefix + "Front-") == 0) {
                continue;
            }

            if (this.groupOf(name) < 0 && ObjectGetInteger(this.chartId, name, OBJPROP_BACK) != 0) {
                continue;
            }

            int size = ArraySize(fromNames);
            ArrayResize(fromNames, size + 1, 128);
            fromNames[size] = name;
        }
    }

    /**
     * 背景、行背景、文字、ボタン、入力欄の内部順序を返す。
     */
    int level(const string fromName) {
        ENUM_OBJECT type = (ENUM_OBJECT)ObjectGetInteger(this.chartId, fromName, OBJPROP_TYPE);
        if (type == OBJ_EDIT) { return 40; }
        if (type == OBJ_LABEL) { return 20; }
        if (StringFind(fromName, "Background") >= 0) {
            if (StringFind(fromName, "Row") >= 0 || StringFind(fromName, "HeaderBackground") >= 0) {
                return 10;
            }

            return 0;
        }

        if (type == OBJ_BUTTON) { return 30; }

        return 10;
    }

    /**
     * 見た目とクリック対象の前後関係を一致させる。
     */
    void applyPriorities(const string &fromNames[]) {
        for (int i = 0; i < ArraySize(fromNames); i++) {
            int group = this.groupOf(fromNames[i]);
            if (group >= 0) {
                ObjectSetInteger(this.chartId, fromNames[i], OBJPROP_ZORDER,
                    1000 + this.rank(group) * 100 + this.level(fromNames[i]));
            }
        }
    }

    /**
     * 背景から順に非表示の複製を作り、完成後に元の名前へ置換する。
     */
    bool raiseGroup(const string &fromNames[], const int fromGroup) {
        string sources[];
        string copies[];
        for (int priority = 0; priority <= 40; priority += 10) {
            for (int i = 0; i < ArraySize(fromNames); i++) {
                if (this.groupOf(fromNames[i]) != fromGroup || this.level(fromNames[i]) != priority) {
                    continue;
                }

                int size = ArraySize(sources);
                string copy = this.prefix + "Front-" + IntegerToString(size);
                if (!this.copyObject(fromNames[i], copy)) {
                    ObjectsDeleteAll(this.chartId, this.prefix + "Front-");
                    return false;
                }

                ArrayResize(sources, size + 1);
                ArrayResize(copies, size + 1);
                sources[size] = fromNames[i];
                copies[size] = copy;
            }
        }

        for (int i = 0; i < ArraySize(sources); i++) {
            long periods = ObjectGetInteger(this.chartId, sources[i], OBJPROP_TIMEFRAMES);
            if (!ObjectDelete(this.chartId, sources[i])
                    || !ObjectSetString(this.chartId, copies[i], OBJPROP_NAME, sources[i])
                    || !ObjectSetInteger(this.chartId, sources[i], OBJPROP_TIMEFRAMES, periods)) {
                ObjectsDeleteAll(this.chartId, this.prefix + "Front-");
                return false;
            }
        }

        return true;
    }

    /**
     * 履歴パネルが使用する4種類だけを複製する。入力値・ツールチップ・有効色も保持する。
     */
    bool copyObject(const string fromSource, const string fromTarget) {
        ENUM_OBJECT type = (ENUM_OBJECT)ObjectGetInteger(this.chartId, fromSource, OBJPROP_TYPE);
        if (type != OBJ_LABEL && type != OBJ_BUTTON && type != OBJ_EDIT && type != OBJ_RECTANGLE_LABEL) {
            return false;
        }

        if (!ObjectCreate(this.chartId, fromTarget, type, 0, 0, 0)
                || !ObjectSetInteger(this.chartId, fromTarget, OBJPROP_TIMEFRAMES, OBJ_NO_PERIODS)) {
            return false;
        }

        ENUM_OBJECT_PROPERTY_INTEGER common[] = {OBJPROP_CORNER, OBJPROP_XDISTANCE, OBJPROP_YDISTANCE,
            OBJPROP_COLOR, OBJPROP_BACK, OBJPROP_SELECTABLE, OBJPROP_HIDDEN, OBJPROP_ZORDER};
        for (int i = 0; i < ArraySize(common); i++) {
            if (!ObjectSetInteger(this.chartId, fromTarget, common[i], ObjectGetInteger(this.chartId, fromSource, common[i]))) {
                return false;
            }
        }

        if (!ObjectSetString(this.chartId, fromTarget, OBJPROP_TOOLTIP, ObjectGetString(this.chartId, fromSource, OBJPROP_TOOLTIP))) {
            return false;
        }

        if (type == OBJ_LABEL) {
            if (!ObjectSetInteger(this.chartId, fromTarget, OBJPROP_ANCHOR, ObjectGetInteger(this.chartId, fromSource, OBJPROP_ANCHOR))
                    || !ObjectSetDouble(this.chartId, fromTarget, OBJPROP_ANGLE, ObjectGetDouble(this.chartId, fromSource, OBJPROP_ANGLE))) {
                return false;
            }
        } else {
            ENUM_OBJECT_PROPERTY_INTEGER sized[] = {OBJPROP_XSIZE, OBJPROP_YSIZE, OBJPROP_BGCOLOR};
            for (int i = 0; i < ArraySize(sized); i++) {
                if (!ObjectSetInteger(this.chartId, fromTarget, sized[i], ObjectGetInteger(this.chartId, fromSource, sized[i]))) {
                    return false;
                }
            }

            ENUM_OBJECT_PROPERTY_INTEGER border = OBJPROP_BORDER_COLOR;
            if (type == OBJ_RECTANGLE_LABEL) {
                border = OBJPROP_BORDER_TYPE;
            }
            if (!ObjectSetInteger(this.chartId, fromTarget, border, ObjectGetInteger(this.chartId, fromSource, border))) {
                return false;
            }
        }

        if (type == OBJ_RECTANGLE_LABEL) {
            return true;
        }

        if (type == OBJ_BUTTON && !ObjectSetInteger(this.chartId, fromTarget, OBJPROP_STATE,
                ObjectGetInteger(this.chartId, fromSource, OBJPROP_STATE))) {
            return false;
        }

        if (type == OBJ_EDIT && (!ObjectSetInteger(this.chartId, fromTarget, OBJPROP_READONLY,
                    ObjectGetInteger(this.chartId, fromSource, OBJPROP_READONLY))
                || !ObjectSetInteger(this.chartId, fromTarget, OBJPROP_ALIGN,
                    ObjectGetInteger(this.chartId, fromSource, OBJPROP_ALIGN)))) {
            return false;
        }

        return ObjectSetInteger(this.chartId, fromTarget, OBJPROP_FONTSIZE, ObjectGetInteger(this.chartId, fromSource, OBJPROP_FONTSIZE))
            && ObjectSetString(this.chartId, fromTarget, OBJPROP_FONT, ObjectGetString(this.chartId, fromSource, OBJPROP_FONT))
            && ObjectSetString(this.chartId, fromTarget, OBJPROP_TEXT, ObjectGetString(this.chartId, fromSource, OBJPROP_TEXT));
    }
};

#endif
