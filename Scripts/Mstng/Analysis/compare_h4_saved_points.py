"""Compare verified native-pip H4 studies without pooling different symbols.

Require equal observation periods, analysis settings and tracking dependencies.
The extraction entry-point hash is retained separately because the first USDJPY
study predates the multi-symbol input guard. No adoption or price rule changed.
"""
import argparse
import hashlib
import json
from pathlib import Path

from study_h4_from_saved_points import file_hash
from verify_elliot_asof_probe import require


def compatible_extractors():
    """Recognize exactly the current source and its prior USDJPY-only input guard."""
    source = Path(__file__).with_name('study_h4_from_saved_points.py').read_bytes()
    text = source.decode('utf-8')
    start = text.index('def validate_source_collection(')
    end = text.index('def study(', start)
    previous = (text[:start] + text[end:]).replace('        validate_source_collection(collection)',
               "        require(collection['symbol_name'] == 'USDJPY', 'first pilot is USDJPY only')")
    return dict(current=hashlib.sha256(source).hexdigest(),
                previous_usdjpy_input_guard=hashlib.sha256(previous.encode('utf-8')).hexdigest())


def compare(directories, destination):
    require(not destination.exists(), 'choose a new comparison output')
    reference = None
    pairs = {}
    extractors = compatible_extractors()
    for directory in directories:
        verification = json.loads((directory/'verification.json').read_text(encoding='utf-8'))
        require(verification['status'] == 'OK' and verification['source_database_unchanged'], 'unverified study')
        for name, digest in verification['output_hashes'].items():
            require(file_hash(directory/name) == digest, f'output hash mismatch: {directory/name}')
        result = json.loads((directory/'result.json').read_text(encoding='utf-8'))
        extractor = result['implementation']['study_h4_from_saved_points.py']
        require(extractor in extractors.values(), 'unverified extraction implementation')
        if extractor != extractors['current']:
            require(result['symbol'] == 'USDJPY', 'legacy extractor only accepted USDJPY')
        annual = json.loads((directory/'annual-summary.json').read_text(encoding='utf-8'))
        require(annual['source_result_sha256'] == verification['output_hashes']['result.json'], 'annual source mismatch')
        require(annual['implementation_sha256'] == file_hash(Path(__file__).with_name('report_h4_saved_points.py')), 'annual implementation mismatch')
        cohort = {key:value for key,value in result['source_cohort'].items() if key != 'symbol'}
        contract = dict(cohort=cohort, period_start=result['period_start'], period_end_exclusive=result['period_end_exclusive'],
                        policy=result['policy'], timeframe=result['scope']['timeframe'],
                        observation_timeframe=result['scope']['observation_timeframe'],
                        completion_cutoff=result['scope']['completion_cutoff'],
                        subwave_policy=result['subwaves']['policy'],
                        dependencies={key:value for key,value in result['implementation'].items()
                                      if key != 'study_h4_from_saved_points.py'})
        if reference is None:
            reference = contract
        require(contract == reference, 'incompatible study period, rules or analysis settings')
        symbol = result['symbol']
        require(symbol not in pairs, 'duplicate symbol')
        require(symbol == result['source_cohort']['symbol'], 'study symbol mismatch')
        pairs[symbol] = dict(source_directory=str(directory), source_database_sha256=result['source_database_sha256'],
            source_result_sha256=verification['output_hashes']['result.json'],
            extractor_sha256=result['implementation']['study_h4_from_saved_points.py'],
            annual_summary_sha256=file_hash(directory/'annual-summary.json'),
            quality=result['quality'], export_verification=result['export_verification'],
            parents=result['parents']['by_wave'], parent_exclusions=result['parents']['exclusion_counts'],
            subwave_shapes=result['subwaves']['shape_summary'], subwave_tracking=result['subwaves']['tracking_summary'],
            annual=annual)
    require(len(pairs) >= 2, 'at least two symbols required')
    output = dict(status='OK', contract=reference, pairs=pairs, compatible_extractors=extractors,
                  units='NATIVE_PIPS_PER_SYMBOL_NOT_JPY_CONVERTED',
                  note='Per-symbol descriptive samples only; no pooled percentile or trading threshold.',
                  implementation_sha256=file_hash(Path(__file__)))
    destination.parent.mkdir(parents=True, exist_ok=True)
    destination.write_text(json.dumps(output, ensure_ascii=False, indent=2), encoding='utf-8')
    print(json.dumps({symbol:row['parents'] for symbol,row in pairs.items()}, indent=2))
    return output


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('directories', nargs='+', type=Path)
    parser.add_argument('--destination', type=Path, required=True)
    args = parser.parse_args()
    compare(args.directories, args.destination)
