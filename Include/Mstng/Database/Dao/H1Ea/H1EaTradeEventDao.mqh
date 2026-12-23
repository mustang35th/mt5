//+------------------------------------------------------------------+
//|                                            H1EaTradeEventDao.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DATABASE_DAO_H1EATRADEEVENTDAO_MQH
#define MSTNG_DATABASE_DAO_H1EATRADEEVENTDAO_MQH

#include <Mstng\Database\Dao\H1Ea\H1EaDbProfile.mqh>
#include <Mstng\Database\Dao\H1Ea\H1EaSql.mqh>
#include <Mstng\Database\Dao\H1Ea\H1EaTradeBarFields.mqh>
#include <Mstng\Database\Entity\H1Ea\H1EaTradeEventEntity.mqh>
#include <MstngEaCommon\Persistence\EaTradeEventDao.mqh>

/**
 * H1 EA TradeEventのSQL保存と読み取りを担当する。
 */
class H1EaTradeEventDao : public EaTradeEventDaoBase<H1EaDbProfile, H1EaTradeEventEntity, H1EaTradeBarFields> {
public:
    /**
     * 既存のH1スキーマと同じ順序でテーブルと索引を準備する。
     */
    static bool createTable(const int fromHandle) {
        string indexes[];

        return H1EaTradeEventDao::indexSql(indexes)
            && H1EaSql::createTableWithIndexes(fromHandle, H1EaTradeEventDao::createSql(), indexes);
    }
};

#endif
