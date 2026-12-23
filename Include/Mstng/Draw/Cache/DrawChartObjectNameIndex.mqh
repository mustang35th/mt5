//+------------------------------------------------------------------+
//|                                     DrawChartObjectNameIndex.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DRAW_CHART_OBJECT_NAME_INDEX_MQH
#define MSTNG_DRAW_CHART_OBJECT_NAME_INDEX_MQH

/**
 * チャートオブジェクトの作成順を保ったまま名前順の索引を管理する。
 * 名前配列の削除・詰め直し後はclearで破棄し、次の検索時に再構築する。
 */
class DrawChartObjectNameIndex {
public:
    /**
     * 名前を二分探索する。索引の確保に失敗した場合は従来の順次検索へ戻す。
     */
    int find(const string &fromNames[], const string fromName) {
        int count = ArraySize(fromNames);
        if (ArraySize(this.indexes) != count) {
            this.clear();

            for (int i = 0; i < count; i++) {
                if (!this.insert(fromNames, i)) {
                    break;
                }
            }
        }

        if (ArraySize(this.indexes) == count) {
            int position = this.findNamePosition(fromNames, fromName);
            if (position < count && fromNames[this.indexes[position]] == fromName) {
                return this.indexes[position];
            }

            return -1;
        }

        for (int i = 0; i < count; i++) {
            if (fromNames[i] == fromName) {
                return i;
            }
        }

        return -1;
    }

    /**
     * 作成順を変更せず、末尾へ追加した名前を検索索引へ登録する。
     */
    bool insert(const string &fromNames[], const int fromIndex) {
        int count = ArraySize(this.indexes);
        if (count != fromIndex) {
            this.clear();

            return false;
        }

        int position = this.findNamePosition(fromNames, fromNames[fromIndex]);
        if (ArrayResize(this.indexes, count + 1, 128) != count + 1) {
            this.clear();

            return false;
        }

        for (int i = count; i > position; i--) {
            this.indexes[i] = this.indexes[i - 1];
        }

        this.indexes[position] = fromIndex;

        return true;
    }

    /**
     * 作成順と対応しなくなった索引を破棄する。
     */
    void clear() {
        ArrayFree(this.indexes);
    }

private:
    /** 名前順に並べた作成順配列の添字。 */
    int indexes[];

    /**
     * 名前順の索引内で一致位置、または挿入位置を返す。
     */
    int findNamePosition(const string &fromNames[], const string fromName) {
        int leftIndex = 0;
        int rightIndex = ArraySize(this.indexes);
        while (leftIndex < rightIndex) {
            int middleIndex = leftIndex + (rightIndex - leftIndex) / 2;
            if (StringCompare(fromNames[this.indexes[middleIndex]], fromName) < 0) {
                leftIndex = middleIndex + 1;
            } else {
                rightIndex = middleIndex;
            }
        }

        return leftIndex;
    }
};

#endif // MSTNG_DRAW_CHART_OBJECT_NAME_INDEX_MQH
