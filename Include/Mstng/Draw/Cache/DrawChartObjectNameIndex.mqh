//+------------------------------------------------------------------+
//|                                     DrawChartObjectNameIndex.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DRAW_CHART_OBJECT_NAME_INDEX_MQH
#define MSTNG_DRAW_CHART_OBJECT_NAME_INDEX_MQH

#include <Mstng\Common\DrawWorkload.mqh>

/**
 * チャートオブジェクトの作成順を保ったまま名前順の索引を管理する。
 * 名前配列の詰め直しでは名前順を保って添字を更新し、確保失敗時は次の検索で再構築する。
 */
class DrawChartObjectNameIndex {
public:
    /**
     * 名前を二分探索する。索引の確保に失敗した場合は従来の順次検索へ戻す。
     */
    int find(const string &fromNames[], const string fromName) {
        int position = -1;

        return this.findWithPosition(fromNames, fromName, position);
    }

    /**
     * 名前を検索し、索引にない場合は直後の登録に使える挿入位置も返す。
     * 順次検索の場合は挿入位置を無効のままにする。
     */
    int findWithPosition(const string &fromNames[], const string fromName, int &fromPosition) {
        fromPosition = -1;
        int count = ArraySize(fromNames);
        if (ArraySize(this.indexes) != count) {
            this.clear();

            ulong moves = 0;
            for (int i = 0; i < count; i++) {
                int shifted = this.insertIndex(fromNames, i, -1);
                if (shifted < 0) {
                    break;
                }

                moves += (ulong)shifted;
            }

            DrawWorkload::recordIndexWork(1, moves);
        }

        if (ArraySize(this.indexes) == count) {
            int position = this.findNamePosition(fromNames, fromName);
            if (position < count && fromNames[this.indexes[position]] == fromName) {
                return this.indexes[position];
            }

            fromPosition = position;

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
    bool insert(const string &fromNames[], const int fromIndex, const int fromPosition = -1) {
        int shifted = this.insertIndex(fromNames, fromIndex, fromPosition);
        if (shifted > 0) {
            DrawWorkload::recordIndexWork(0, (ulong)shifted);
        }

        return shifted >= 0;
    }

    /**
     * 削除した要素を除き、残る添字を名前順に一度だけ転記する。
     * @param fromNewIndexes 旧作成順の添字に対応する新しい添字。削除した要素は-1。
     * @param fromCount 詰め直した後の名前数。
     */
    void compact(const int &fromNewIndexes[], const int fromCount) {
        int originalCount = ArraySize(this.indexes);
        if (fromCount == 0 || originalCount != ArraySize(fromNewIndexes)) {
            this.clear();

            return;
        }

        int count = 0;
        for (int i = 0; i < originalCount; i++) {
            int newIndex = fromNewIndexes[this.indexes[i]];
            if (newIndex >= 0) {
                this.indexes[count] = newIndex;
                count++;
            }
        }

        DrawWorkload::recordIndexWork(0, (ulong)count);
        if (count != fromCount || ArrayResize(this.indexes, count) != count) {
            this.clear();
        }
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
     * 指定した作成順の添字を名前順に挿入する。
     * @return 後ろへ転記した既存の添字数。登録失敗時は-1。
     */
    int insertIndex(const string &fromNames[], const int fromIndex, const int fromPosition) {
        int count = ArraySize(this.indexes);
        if (count != fromIndex) {
            this.clear();

            return -1;
        }

        int position = fromPosition;
        if (position < 0 || position > count) {
            position = this.findNamePosition(fromNames, fromNames[fromIndex]);
        }

        if (ArrayResize(this.indexes, count + 1, 128) != count + 1) {
            this.clear();

            return -1;
        }

        for (int i = count; i > position; i--) {
            this.indexes[i] = this.indexes[i - 1];
        }

        this.indexes[position] = fromIndex;

        return count - position;
    }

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
