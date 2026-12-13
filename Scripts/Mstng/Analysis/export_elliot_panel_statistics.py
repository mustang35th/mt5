"""Generate the small, embedded H1 panel catalog from the verified 28-pair report.

The indicator parses only its displayed symbol once and needs no research DB or
tester file deployment. Regenerate and recompile when the reference period changes.
"""
import csv
import hashlib
import json
from pathlib import Path

ROOT=Path(__file__).resolve().parents[3]
SOURCE=ROOT/'Docs/Analysis/H1WavePips28Pairs20210601To20260930'
TARGET=ROOT/'Include/Mstng/Analysis/ElliotWaveStatisticsData.mqh'


def build(source=SOURCE):
    verification=json.loads((source/'verification.json').read_text(encoding='utf-8'))
    if verification['status']!='VERIFIED' or len(set(verification['symbols']))!=28:
        raise ValueError('Verified 28-pair report required')
    for name,digest in verification['outputs_sha256'].items():
        if hashlib.sha256((source/name).read_bytes()).hexdigest()!=digest:
            raise ValueError('Report hash differs: '+name)
    def read(name):
        with (source/name).open(encoding='utf-8-sig',newline='') as stream:
            return list(csv.DictReader(stream))
    rows=read('details.csv')+[row for row in read('subwaves-by-parent.csv') if row['period']=='COMMON']
    quality={row['symbol']:row for row in read('quality.csv')}
    lines=[
        '//+------------------------------------------------------------------+',
        f'//|{TARGET.name:>65} |',
        '//|                                  Copyright 2026, MetaQuotes Ltd. |',
        '//|                                             https://www.mql5.com |',
        '//+------------------------------------------------------------------+',
        '',
        '#ifndef MSTNG_ANALYSIS_ELLIOT_WAVE_STATISTICS_DATA_MQH',
        '#define MSTNG_ANALYSIS_ELLIOT_WAVE_STATISTICS_DATA_MQH','',
        '/**',' * 検証済み28ペアのH1値幅統計。生成ファイルのため手修正しない。',
        ' * export_elliot_panel_statistics.pyで再生成し、使用するインジケーターを再コンパイルする。',
        ' * 2021-06-01以上〜2026-10-01未満。元通貨ペアのpips、全期間終了時点の分類。',
        ' */','class ElliotWaveStatisticsData {','public:',
        '    /**','     * 全期間参考統計の対象期間を返す。','     */',
        '    static string getPeriodText() { return "2021/06～2026/09"; }','',
        '    /**','     * 親波の採用ルールと副次波の欠測影響件数を返す。','     */',
        '    static string getQuality(const string fromSymbol) {']
    for symbol in verification['symbols']:
        q=quality[symbol]
        version='V3'
        if q['parent_policy'].endswith('_V2'):
            version='V2'
        text=f'親波{version} / 副次波V3。副次波の主集計は欠測影響{q["subwave_gap_affected"]}件を含む。'
        lines.extend([f'        if (fromSymbol == "{symbol}") {{',f'            return "{text}";','        }',''])
    lines.extend(['','        return "";','    }','',
        '    /**','     * 種別・親番号・波番号・件数・中央値・平均・P75・P90の23行を返す。',
        '     * 行区切りはセミコロン、列区切りは縦棒。親番号-1は合算。','     */',
        '    static string getRows(const string fromSymbol) {'])
    for symbol in verification['symbols']:
        selected=[row for row in rows if row['symbol']==symbol]
        if len(selected)!=23:
            raise ValueError('Unexpected number of rows: '+symbol)
        keys=set()
        encoded=[]
        for row in selected:
            number=row['parent_number']
            if number in ('','ALL'):
                number='-1'
            kind='P' if row['kind']=='PARENT' else 'S'
            key=(kind,number,row['wave'])
            if key in keys or row['unit']!='NATIVE_PIPS' or row['period']!='COMMON':
                raise ValueError('Invalid/duplicate catalog row')
            keys.add(key)
            encoded.append('|'.join([kind,number,row['wave'],row['count'],*[row[k] for k in ('median','mean','p75','p90')]]))
        lines.extend([f'        if (fromSymbol == "{symbol}") {{', '            return "'+';'.join(encoded)+'";','        }',''])
    lines.extend(['','        return "";','    }','};','','#endif // MSTNG_ANALYSIS_ELLIOT_WAVE_STATISTICS_DATA_MQH',''])
    return '\n'.join(lines)


if __name__=='__main__':
    TARGET.write_text(build(),encoding='utf-8-sig',newline='')
    print('Generated '+str(TARGET))
