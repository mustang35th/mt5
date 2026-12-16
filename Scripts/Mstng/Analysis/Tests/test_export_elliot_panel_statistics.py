"""Check the embedded catalog against all verified panel rows and reject stale input."""
import csv
import json
from pathlib import Path
import re
import tempfile
import unittest
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "Reports"))

import export_elliot_panel_statistics as exporter


class CatalogTests(unittest.TestCase):
    def test_generated_catalog_matches_every_report_value(self):
        text=exporter.build()
        self.assertEqual(exporter.TARGET.read_bytes(),b'\xef\xbb\xbf'+text.encode('utf-8'))
        body=text.split('static string getRows',1)[1]
        encoded=dict(re.findall(r'fromSymbol == "([A-Z]{6})"\) \{\s*return "([^"]*)";',body))
        self.assertEqual(len(encoded),28)
        rows=[]
        for name in ('details.csv','subwaves-by-parent.csv'):
            with (exporter.SOURCE/name).open(encoding='utf-8-sig',newline='') as stream:
                rows.extend(row for row in csv.DictReader(stream) if row['period']=='COMMON')
        count=0
        for symbol,packed in encoded.items():
            parsed=[row.split('|') for row in packed.split(';')]
            self.assertEqual(len(parsed),23)
            actual={(row[0],row[1],row[2]):row[3:] for row in parsed}
            self.assertEqual(len(actual),23)
            for row in rows:
                if row['symbol']!=symbol:
                    continue
                kind='P' if row['kind']=='PARENT' else 'S'
                parent=row['parent_number']
                if parent in ('','ALL'):
                    parent='-1'
                self.assertEqual(actual[(kind,parent,row['wave'])],
                                 [row[key] for key in ('count','median','mean','p75','p90')])
                count+=1
        self.assertEqual(count,644)

    def test_changed_source_hash_is_rejected(self):
        with tempfile.TemporaryDirectory() as temporary:
            root=Path(temporary)
            verification=json.loads((exporter.SOURCE/'verification.json').read_text(encoding='utf-8'))
            verification['outputs_sha256']={'details.csv':'0'*64}
            (root/'verification.json').write_text(json.dumps(verification),encoding='utf-8')
            (root/'details.csv').write_text('changed',encoding='utf-8')
            with self.assertRaisesRegex(ValueError,'Report hash differs'):
                exporter.build(root)


if __name__=='__main__':
    unittest.main()
