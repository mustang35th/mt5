//+------------------------------------------------------------------+
//|                                                   H1EaRunDao.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DATABASE_DAO_H1EARUNDAO_MQH
#define MSTNG_DATABASE_DAO_H1EARUNDAO_MQH

#include <Mstng\Database\Dao\H1Ea\H1EaDbProfile.mqh>
#include <Mstng\Database\Dao\H1Ea\H1EaSql.mqh>
#include <Mstng\Database\Entity\H1Ea\H1EaRunEntity.mqh>
#include <MstngEaCommon\Persistence\EaRunDao.mqh>

/**
 * H1 EA RunのSQL保存と読み取りを担当する。
 */
class H1EaRunDao : public EaRunDao<H1EaDbProfile, H1EaRunEntity> {
public:
    /**
     * 物理schema v1・v2のRun定義を返す。
     */
    static string createLegacySql() {
        string sql = H1EaRunDao::createSql();
        StringReplace(sql, " session_uid TEXT CHECK(session_uid IS NULL OR (length(session_uid)=64 AND session_uid NOT GLOB '*[^0-9a-f]*')),", "");

        return sql;
    }

    /**
     * 既存RunをNULLのまま保持して起動ID列を追加する。
     */
    static string addSessionColumnSql() {
        return "ALTER TABLE h1_ea_runs ADD COLUMN session_uid TEXT CHECK(session_uid IS NULL OR (length(session_uid)=64 AND session_uid NOT GLOB '*[^0-9a-f]*'))";
    }

    /**
     * 既存のH1スキーマと同じ順序でテーブルと索引を準備する。
     */
    static bool createTable(const int fromHandle) {
        string indexes[];

        return H1EaRunDao::indexSql(indexes)
            && H1EaSql::createTableWithIndexes(fromHandle, H1EaRunDao::createSql(), indexes);
    }
};

#endif
