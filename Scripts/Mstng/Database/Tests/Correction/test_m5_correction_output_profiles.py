"""Exercise the actual output validators with complete correction fixtures.

The existing MQL predicate translator executes the production guards, so this
checks acceptance across snapshot, mail and tooltip paths without sending mail.
"""
import re
import unittest
from types import SimpleNamespace as Record
import sys
from pathlib import Path

if not __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from Correction.test_h1_alert_correction_storage import CONSTANTS, FRAMES, method, source, translate_check


def validator(relative, name, arguments):
    body = method(source(relative), name)
    body = re.sub(r'\bElliot\s*\*\s*(\w+)\s*=', r'\1 =', body)
    body = body.replace('NULL', 'None').replace('Constant::getBuySell', 'getSide').replace('""', 'emptyText')
    body = body.replace('ElliotCorrectionOutput::matches', 'matches')
    result = translate_check(body, arguments)
    if 'matches(' in body:
        common = 'Elliot/Decision/ElliotCorrectionOutput.mqh'
        matches = validator(common, 'matches', 'fromOriginal, fromJudgment, fromFirst, fromText, fromSnapshot')
        matches.__globals__.update(
            validFrame=validator(common, 'validFrame', 'fromFrame, fromExpected, fromSymbol'),
            matchesDirection=validator(common, 'matchesDirection',
                'fromCurrent, fromFrame, fromTarget, fromBuy, fromOriginalBuy, fromJudgmentBuy'))
        result.__globals__['matches'] = matches
    result.__globals__.update(PERIOD_CURRENT=0, emptyText='', getSide=lambda buy: 'BUY' if buy else 'SELL')
    return result


def analysis(current, correction, buy, corrected):
    count = {CONSTANTS['PERIOD_H1']: 5, CONSTANTS['PERIOD_M15']: 6,
             CONSTANTS['PERIOD_M1']: 8}.get(current, 7)
    frames = {}
    for timeframe in FRAMES[:count]:
        direction = buy if corrected or timeframe != correction else not buy
        point = Record(elliotLabel='3')
        frames[timeframe] = Record(
            marketContext=Record(timeFrame=timeframe, symbolName='USDJPY'),
            isBuy=direction, buySellLabel='BUY' if direction else 'SELL',
            currentOhlcBarTime=100, previousOhlcBarTime=90,
            getLatestWave=lambda: object(), getLatestPoint=lambda point=point: point)
    return Record(
        marketContext=Record(timeFrame=current, symbolName='USDJPY'),
        secondCorrectionTimeFrame=0, isAnalysisSucceeded=True, elliotCurrent=frames[current],
        elliotList=Record(Total=lambda: count), getElliot=frames.get,
        tradeTimeInfo=Record(serverTime=100, jstTime=100), todayRate=Record(bid=150, ask=150.003))


class CorrectionOutputProfileTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.snapshot = staticmethod(validator('ExpertAdvisor/Snapshot/Mtf3In3AlertSnapshotBuilder.mqh',
            'isJudgmentSnapshotValid', 'fromOriginal, fromJudgment, fromResult, fromCorrectionTimeFrame, fromJudgmentAlertText'))
        cls.mail = staticmethod(validator('Mail/Mail.mqh', 'isCorrectionMailValid',
            'fromSource, fromJudgment, fromCorrectionTimeFrame, fromAlertText'))
        tooltip = method(source('Draw/Alert/DrawZigZagElliotLiveAlertTooltip.mqh'), 'applyCorrection')
        end = tooltip.index('Elliot *original')
        cls.tooltip = staticmethod(translate_check(tooltip[:end] + 'return true;',
                                                  'fromMarker, fromCorrectionTimeFrame'))

    def test_storage_and_reader_profiles_match_for_all_frames(self):
        body = method(source('Database/Service/ZigZagElliotAlertPersistenceService.mqh'),
                      'isCorrectionSnapshotValid')
        start = body.index('bool isCorrectionTimeFrameValid')
        end = body.index('if (fromCorrection.correctionStatus != "APPLIED"', start)
        save = translate_check(body[start:end] + 'return isCorrectionTimeFrameValid;', 'fromAlert, fromCorrection')
        load = translate_check(method(source('Database/Query/AlertCorrectionValidator.mqh'), 'isCorrectionTimeFrameValid'),
                               'fromCurrentTimeFrame, fromCorrectionTimeFrame')
        for current in [0] + FRAMES:
            for correction in [0] + FRAMES:
                allowed = {1: FRAMES[2:6], 5: FRAMES[2:6], 15: FRAMES[2:5],
                           CONSTANTS['PERIOD_H1']: FRAMES[2:4]}.get(current, [])
                with self.subTest(current=current, correction=correction):
                    self.assertEqual(correction in allowed, load(current, correction))
                    self.assertEqual(correction in allowed, save(Record(timeFrame=current),
                                                                Record(correctionTimeFrame=correction)))

    def test_live_tooltip_corrected_wave_rows(self):
        tooltip = source('Draw/Alert/DrawZigZagElliotLiveAlertTooltip.mqh')

        def extract(name, arguments):
            body = re.sub(r'\b(?:Elliot|Wave|ZigZagPoint)\s*\*|\bstring\s+', '', method(tooltip, name))
            # Preserve displayed text before the predicate translator masks string literals.
            literals = {}
            for literal in re.findall(r'"[^"]*"', body):
                key = f'text{len(literals)}'
                literals[key] = literal[1:-1]
                body = body.replace(literal, key)
            body = body.replace('AlertCorrectionTimeFrame::label', 'label')
            result = translate_check(body.replace('NULL', 'None'), arguments)
            labels = {value: key[7:] for key, value in CONSTANTS.items()}
            result.__globals__['label'] = lambda a, b: labels[a] + ("+" + labels[b] if b else "")
            result.__globals__.update(literals)
            return result

        fill = extract('fillWaves', 'fromJudgment, fromMarker')
        fill.__globals__['fillWave'] = extract('fillWave', 'fromElliot, fromTimeFrame, fromWave')
        apply = extract('applyCorrection', 'fromSource, fromJudgment, fromCorrectionTimeFrame, fromMarker')
        apply.__globals__['direction'] = extract('direction', 'fromIsBuy')
        correction = CONSTANTS['PERIOD_H4']
        for current, count in [(5, 7), (15, 6), (CONSTANTS['PERIOD_H1'], 5)]:
            with self.subTest(current=current):
                original = analysis(current, correction, True, False)
                selected = analysis(current, correction, True, True)
                for frame in FRAMES[:count]:
                    elliot = selected.getElliot(frame)
                    elliot.oscillator = Record(ema200=Record(isBuy=False, isSell=True))
                    elliot.getLatestWave = lambda: Record(isConfirmed=True)
                    elliot.getLatestPoint = lambda: Record(elliotLabel='3', orgElliotLabel='1',
                                                           subElliotIndex=3, subElliotLabel='iii')
                rows = [Record(clear=lambda: None, direction='', emaDirection='') for _ in range(7)]
                marker = Record(timeFrame=current, waves=rows)
                self.assertTrue(apply(original, selected, correction, marker))
                self.assertEqual((marker.correctionStatus, marker.correctionText), ('APPLIED', 'H4 SELL→BUY'))
                fill(selected, marker)
                self.assertEqual([row.direction for row in rows], ['B'] * count + [''] * (7 - count))
                self.assertEqual([row.emaDirection for row in rows], [''] + ['S'] * (count - 1) + [''] * (7 - count))
                for row in rows[:count]:
                    self.assertEqual((row.state, row.wave, row.originalWave, row.subWave), ('確', '3', '1', 'iii'))

    def outputs(self, current, correction, buy, mutate=None):
        original = analysis(current, correction, buy, False)
        selected = analysis(current, correction, buy, True)
        if mutate:
            mutate(original, selected)
        result = Record(isAlert=True, isBuy=buy, currentElliotLabel='3')
        return (self.snapshot(original, selected, result, correction, 'entry'),
                self.mail(original, selected, correction, 'entry'))

    def test_each_output_accepts_only_supported_single_corrections(self):
        profiles = {5: ('PERIOD_D1', 'PERIOD_H4', 'PERIOD_H1', 'PERIOD_M15'),
                    15: ('PERIOD_D1', 'PERIOD_H4', 'PERIOD_H1'),
                    CONSTANTS['PERIOD_H1']: ('PERIOD_D1', 'PERIOD_H4')}
        for current, names in profiles.items():
            allowed = {CONSTANTS[name] for name in names}
            for correction in FRAMES[:7]:
                for buy in (False, True):
                    with self.subTest(current=current, correction=correction, buy=buy):
                        expected = correction in allowed
                        self.assertEqual((expected, expected), self.outputs(current, correction, buy))
                        self.assertEqual(expected, self.tooltip(Record(timeFrame=current), correction))

    def test_pair_requires_matching_text_and_analysis_for_both_outputs(self):
        labels = {value: key[7:] for key, value in CONSTANTS.items()}
        for current in (1, 5, 15, CONSTANTS["PERIOD_H1"]):
            for first in FRAMES[2:5]:
                for second in FRAMES[3:6]:
                    if not first > second > current:
                        continue
                    for buy in (True, False):
                        original = analysis(current, first, buy, False)
                        selected = analysis(current, first, buy, True)
                        selected.secondCorrectionTimeFrame = second
                        result = Record(isAlert=True, isBuy=buy, currentElliotLabel="3")
                        text = f"entry [{labels[first]}+{labels[second]}補正]"
                        self.assertFalse(self.snapshot(original, selected, result, first, text))
                        self.assertFalse(self.mail(original, selected, first, text))
                        row = original.getElliot(second)
                        row.isBuy, row.buySellLabel = not buy, original.getElliot(first).buySellLabel
                        self.assertTrue(self.snapshot(original, selected, result, first, text))
                        self.assertEqual(current != 1, self.mail(original, selected, first, text))
                        self.assertFalse(self.snapshot(original, selected, result, first, "entry"))
                        self.assertFalse(self.mail(original, selected, first, "entry"))

    def test_m5_d1_rejects_second_opposing_leg(self):
        for other in ('PERIOD_H4', 'PERIOD_H1', 'PERIOD_M15'):
            for buy in (False, True):
                def mutate(original, selected):
                    for item in (original, selected):
                        frame = item.getElliot(CONSTANTS[other])
                        frame.isBuy = not buy
                        frame.buySellLabel = 'SELL' if buy else 'BUY'
                with self.subTest(other=other, buy=buy):
                    self.assertEqual((False, False), self.outputs(5, CONSTANTS['PERIOD_D1'], buy, mutate))

    def test_m5_d1_rejects_different_snapshot_time(self):
        def mutate(original, selected):
            selected.tradeTimeInfo.serverTime += 1
        self.assertEqual((False, False), self.outputs(5, CONSTANTS['PERIOD_D1'], True, mutate))

    def test_snapshot_only_guards(self):
        for mutate in (lambda a, b: setattr(b.todayRate, 'bid', 151),
                       lambda a, b: setattr(b.todayRate, 'ask', 152),
                       lambda a, b: setattr(b.getElliot(15), 'currentOhlcBarTime', 101),
                       lambda a, b: setattr(b.getElliot(15), 'previousOhlcBarTime', 89)):
            self.assertEqual((False, True), self.outputs(5, CONSTANTS['PERIOD_H4'], True, mutate))

    def test_m5_non_target_d1_may_remain_opposite(self):
        def mutate(original, selected):
            for item in (original, selected):
                frame = item.getElliot(CONSTANTS['PERIOD_D1'])
                frame.isBuy, frame.buySellLabel = False, 'SELL'
        self.assertEqual((True, True), self.outputs(5, CONSTANTS['PERIOD_H4'], True, mutate))

    def test_m1_snapshot_accepts_single_upper_correction(self):
        for correction in FRAMES:
            for buy in (False, True):
                with self.subTest(correction=correction, buy=buy):
                    original = analysis(1, correction, buy, False)
                    selected = analysis(1, correction, buy, True)
                    result = Record(isAlert=True, isBuy=buy, currentElliotLabel='3')
                    expected = correction in [CONSTANTS[name] for name in
                        ('PERIOD_D1', 'PERIOD_H4', 'PERIOD_H1', 'PERIOD_M15')]
                    self.assertEqual(expected, self.snapshot(
                        original, selected, result, correction, 'entry'))

    def test_m1_d1_snapshot_rejects_other_opposing_leg(self):
        for other in ('PERIOD_H4', 'PERIOD_H1', 'PERIOD_M15', 'PERIOD_M5', 'PERIOD_M1'):
            for buy in (False, True):
                original = analysis(1, CONSTANTS['PERIOD_D1'], buy, False)
                selected = analysis(1, CONSTANTS['PERIOD_D1'], buy, True)
                for item in (original, selected):
                    frame = item.getElliot(CONSTANTS[other])
                    frame.isBuy = not buy
                    frame.buySellLabel = 'SELL' if buy else 'BUY'
                result = Record(isAlert=True, isBuy=buy, currentElliotLabel='3')
                self.assertFalse(self.snapshot(original, selected, result,
                    CONSTANTS['PERIOD_D1'], 'entry'))


if __name__ == '__main__':
    unittest.main()
