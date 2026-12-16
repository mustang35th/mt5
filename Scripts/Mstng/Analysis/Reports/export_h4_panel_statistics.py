"""Embed verified H4 EXCLUDE statistics for the shared panel and mail display.

The catalog contains parent continuous completions and subwave shapes, including
parent-number groups. Runtime display never opens the large research databases.
"""
from pathlib import Path
import json

import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "WaveHistory"))

from aggregate_elliot_frame_wave_history import stored_statistics
from elliot_frame_wave_database import connect_database
from report_h4_28pair_pips import load_pair, display
from report_elliot_28pair_pips import SYMBOLS

ROOT = Path(__file__).resolve().parents[4]
TARGET = ROOT/'Include/Mstng/Analysis/ElliotH4WaveStatisticsData.mqh'


def build(root=ROOT):
    lines = [
        '//+------------------------------------------------------------------+',
        f'//|{TARGET.name:>65} |',
        '//|                                  Copyright 2026, MetaQuotes Ltd. |',
        '//|                                             https://www.mql5.com |',
        '//+------------------------------------------------------------------+',
        '',
        '#ifndef MSTNG_ANALYSIS_ELLIOT_H4_WAVE_STATISTICS_DATA_MQH',
        '#define MSTNG_ANALYSIS_ELLIOT_H4_WAVE_STATISTICS_DATA_MQH','',
        '/**',' * 全28ペア・共通64か月のH4参考統計。生成ファイルのため手修正しない。',
        ' * export_h4_panel_statistics.pyで再生成する。親波は連続完了、副次波は形状。',
        ' * EXCLUDE、通常pips、2021-06-01以上〜2026-10-01未満、最終時点の分類。',' */',
        'class ElliotH4WaveStatisticsData {','public:',
        '    /**','     * 参考統計の期間を返す。','     */',
        '    static string getPeriodText() { return "2021/06～2026/09"; }','',
        '    /**','     * 採用条件と少数標本の扱いを返す。','     */',
        '    static string getQuality() { return "EXCLUDE（欠測影響を追加除外） / 親波は連続完了・副次波は形状。少数標本は参考値。"; }','',
        '    /**','     * H1と共通形式の23行を返す。親番号-1は合算、0は複数親番号等の別枠。','     */',
        '    static string getRows(const string fromSymbol) {']
    manifest = []
    for symbol in SYMBOLS:
        _,source = load_pair(root,symbol,'EXCLUDE')
        connection = connect_database(source['database'],readonly=True)
        encoded = []
        try:
            for kind,sample,parents,waves in (
                ('P','PARENT_CONTINUOUS',(-1,),('1','3','5')),
                ('S','SUBWAVE_SHAPE',(-1,0,1,3,5),('i','iii','v','CHANGED'))):
                ref = next(row for row in source['aggregations'] if row['sample_type']==sample)
                stats = stored_statistics(connection,ref['aggregation_id'])
                for parent in parents:
                    for wave in waves:
                        group = dict(kind='label',label=wave) if parent==-1 else dict(kind='parent_label',parent_number=parent,label=wave)
                        row = next(row for row in stats if row['group']==group)
                        values = ['' if row[field] is None else display(row[field]) for field in ('median','mean','p75','p90')]
                        encoded.append('|'.join([kind,str(parent),wave,str(row['sample_count']),*values]))
            assert len(encoded)==23 and len({row.rsplit('|',5)[0] for row in encoded})==23
            lines.extend([f'        if (fromSymbol == "{symbol}") {{','            return "'+';'.join(encoded)+'";','        }',''])
            manifest.append(source)
        finally:
            connection.close()
    lines.extend(['        return "";','    }','};','','#endif // MSTNG_ANALYSIS_ELLIOT_H4_WAVE_STATISTICS_DATA_MQH',''])
    return '\n'.join(lines),manifest


if __name__=='__main__':
    content,manifest = build()
    TARGET.write_text(content,encoding='utf-8-sig',newline='')
    destination = ROOT/'output/h4-panel-statistics-20261212'
    destination.mkdir(parents=True,exist_ok=True)
    (destination/'sources.json').write_text(json.dumps(manifest,ensure_ascii=False,indent=2),encoding='utf-8')
    print('Generated H4 catalog: 28 pairs x 23 rows')
