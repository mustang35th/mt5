"""Prepare an isolated Include tree for ElliotWaveCoverageProbe.

Only the copied Profile's Wave limit getter is replaced. Production Includes
and binaries are never overwritten. Compile/deploy the probe separately.
"""
import argparse
import hashlib
import json
from pathlib import Path
import shutil
import subprocess


ROOT = Path(__file__).resolve().parents[4]
PROFILE = Path('Include/Mstng/Elliot/Profile/ZigZagElliotAnalysisProfile.mqh')
SOURCE = Path('Scripts/Mstng/Analysis/ElliotWaveCoverageProbe.mq5')
BEFORE = 'static int getHigherTimeFrameWaveLimit() { return 5; }'
AFTER = 'static int getHigherTimeFrameWaveLimit() { return waveCoverageLimit; }'


def prepare(destination):
    destination = destination.resolve()
    source = ROOT / SOURCE
    profile = (ROOT / PROFILE).read_text(encoding='utf-8-sig')
    if profile.count(BEFORE) != 1:
        raise ValueError('Profile changed; review the baseline before running this probe')
    if destination.exists():
        raise ValueError('Use a new output directory; existing build is preserved')
    if destination == ROOT or ROOT.is_relative_to(destination):
        raise ValueError('Build directory cannot contain the source repository')

    destination.mkdir(parents=True)
    shutil.copytree(ROOT / 'Include', destination / 'Include')
    copied = destination / PROFILE
    copied.write_bytes(profile.replace(BEFORE, AFTER).replace('\n', '\r\n').encode('utf-8-sig'))
    shutil.copy2(source, destination / source.name)
    manifest = {
        'git': subprocess.check_output(['git', 'rev-parse', 'HEAD'], cwd=ROOT, text=True).strip(),
        'source_sha256': hashlib.sha256(source.read_bytes()).hexdigest(),
        'original_profile_sha256': hashlib.sha256((ROOT / PROFILE).read_bytes()).hexdigest(),
        'profile_change': {'before': BEFORE, 'after': AFTER},
        'limits': [5, 10, 20, 50],
        'method': 'Elliot.analyze MN1 to M1; base analysis without entry-direction correction',
    }
    (destination / 'manifest.json').write_text(json.dumps(manifest, ensure_ascii=False, indent=2), encoding='utf-8')
    print(destination)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--output', type=Path, required=True)
    args = parser.parse_args()
    prepare(args.output)
