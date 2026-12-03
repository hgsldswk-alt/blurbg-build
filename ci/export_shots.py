'''Export named PNGs from XCTest. Works without an App Store metadata directory.'''
import argparse
import json
from pathlib import Path
import re
import shutil
import subprocess
import tempfile

LANGUAGES = ('en', 'zh-Hans', 'zh-Hant', 'ja')
SCREENS = ('01-home', '02-editor', '03-mono', '04-silhouette', '05-done')
EXPECTED = {f'store-{language}-{scene}' for language in LANGUAGES for scene in SCREENS} | {'paid-01-paywall'}
SAMPLES = tuple(f'P{index}' for index in range(1, 7))
MODES = ('blur', 'mono', 'silhouette', 'heart', 'star')
EFFECTS = {f'effect-{sample}-{mode}' for sample in SAMPLES for mode in MODES}
SHOT = re.compile(r'(?:store-[a-zA-Z-]+-\d\d-[a-z0-9-]+|paid-01-paywall|effect-P[1-6]-(?:blur|mono|silhouette|heart|star))(?=[_.\s]|$)')
PNG = b'\x89PNG\r\n\x1a\n'


def export_manifest(source: Path, destination: Path, *, effects: bool = False,
                    require_store: bool = False) -> set:
    manifest = json.loads((source / 'manifest.json').read_text(encoding='utf-8'))
    wanted = EFFECTS if effects else EXPECTED
    files = {}
    for test in manifest:
        for attachment in test.get('attachments', []):
            match = SHOT.search(attachment.get('suggestedHumanReadableName', ''))
            if not match or match.group() not in wanted:
                continue
            name = match.group()
            if name in files:
                continue
            file = source / attachment['exportedFileName']
            if file.resolve().parent != source.resolve():
                raise ValueError(f'Invalid attachment path: {file.name}')
            with file.open('rb') as stream:
                if stream.read(8) != PNG:
                    raise ValueError(f'Expected PNG in attachment: {name}')
            files[name] = file
    missing = wanted - files.keys()
    if require_store and missing:
        raise ValueError('Missing XCTest attachments: ' + ', '.join(sorted(missing)))
    if effects and missing:
        # 11-30：模拟器 Vision 认不出的样本被单测跳过，效果图以 效果云测（Mac 真 Vision）为准，这里只提示
        print('Skipped effect boards: ' + ', '.join(sorted(missing)))
    target = destination / 'effect' if effects else destination
    target.mkdir(parents=True, exist_ok=True)
    for name, file in files.items():
        shutil.copy2(file, target / (name + '.png'))
    return set(files)


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('xcresult', type=Path)
    parser.add_argument('destination', type=Path)
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument('--effects', action='store_true')
    mode.add_argument('--require-store', action='store_true')
    args = parser.parse_args()
    source = Path(args.xcresult)
    if (source / 'manifest.json').is_file():
        names = export_manifest(source, args.destination, effects=args.effects, require_store=args.require_store)
    else:
        with tempfile.TemporaryDirectory() as directory:
            subprocess.run(['xcrun', 'xcresulttool', 'export', 'attachments', '--path', str(source),
                            '--output-path', directory], check=True)
            names = export_manifest(Path(directory), args.destination, effects=args.effects,
                                    require_store=args.require_store)
    print(f'Exported {len(names)} named PNG attachments')


if __name__ == '__main__':
    main()
