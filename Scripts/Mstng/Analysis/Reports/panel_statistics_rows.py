"""H1・H4の波動パネルに埋め込む銘柄別統計の共通形式。"""

STAT_FIELDS = ('median', 'mean', 'p75', 'p90')
EXPECTED_KEYS = {('P', '-1', wave) for wave in ('1', '3', '5')} | {
    ('S', parent, wave) for parent in ('-1', '0', '1', '3', '5') for wave in ('i', 'iii', 'v', 'CHANGED')
}


def catalog_lines(symbol, rows):
    """時間足ごとの行順と数値表現を維持し、全23種類が揃った銘柄だけを出力する。"""
    keys = set()
    encoded = []
    for row in rows:
        key = tuple(row[:3])
        if len(row) != 8 or key in keys or key not in EXPECTED_KEYS:
            raise ValueError('Invalid/duplicate catalog row: ' + symbol)
        if any(any(char in value for char in '|;"\r\n') for value in row):
            raise ValueError('Invalid catalog field: ' + symbol)
        keys.add(key)
        encoded.append('|'.join(row))
    if keys != EXPECTED_KEYS:
        raise ValueError('Unexpected number of rows: ' + symbol)
    return [f'        if (fromSymbol == "{symbol}") {{', '            return "' + ';'.join(encoded) + '";', '        }', '']
