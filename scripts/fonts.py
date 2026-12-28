#!/usr/bin/env python3
from io import BytesIO
from pathlib import Path
from urllib.parse import quote
from urllib.request import urlopen

from fontTools import subset
from fontTools.ttLib import TTFont
from fontTools.varLib.instancer import instantiateVariableFont


ROOT = Path(__file__).resolve().parents[1]
ASSETS = ROOT / 'app/assets'
REVISION = 'd50d12f162efc7bde4ce60f64b03949c56c9f317'
FAMILIES = {
    'Literata': 'opsz,wght',
    'Bitter': 'wght',
    'NotoSerif': 'wdth,wght',
    'AtkinsonHyperlegibleNext': 'wght',
}
UNICODES = ('0020-024F,02B0-036F,1E00-1EFF,2000-206F,2070-209F,20A0-20CF,'
            '2100-22FF,25A0-25FF,2600-266F,FB00-FB06,FEFF,FFFD')
CZECH = 'áčďéěíňóřšťúůýžÁČĎÉĚÍŇÓŘŠŤÚŮÝŽ„“‚‘–…'


def download(family, name):
    url = f'https://raw.githubusercontent.com/google/fonts/{REVISION}/ofl'
    with urlopen(f'{url}/{family.lower()}/{quote(name)}', timeout=60) as response:
        return response.read()


def make_font(family, axes, suffix):
    source = download(family, f'{family}{suffix}[{axes}].ttf')
    font = TTFont(BytesIO(source), recalcTimestamp=False)
    options = subset.Options()
    options.hinting = False
    options.name_IDs += [13, 14]
    subsetter = subset.Subsetter(options)
    subsetter.populate(unicodes=subset.parse_unicodes(UNICODES))
    subsetter.subset(font)
    limits = {axis: None for axis in axes.split(',')}
    limits['wght'] = (400, 400, 700)
    instantiateVariableFont(font, limits, inplace=True, updateFontNames=True)
    missing = set(map(ord, CZECH)) - font.getBestCmap().keys()
    if missing:
        raise ValueError(f'{family} lacks {missing}')
    target = ASSETS / 'fonts' / f'{family}{suffix}.ttf'
    font.save(target)
    print(target.name, target.stat().st_size)
    return target.stat().st_size


def main():
    for folder in ('fonts', 'licenses'):
        (ASSETS / folder).mkdir(parents=True, exist_ok=True)
    size = 0
    for family, axes in FAMILIES.items():
        text = download(family, 'OFL.txt').decode()
        (ASSETS / 'licenses' / f'{family}.txt').write_text(
            ''.join(line.rstrip() + '\n' for line in text.splitlines()), encoding='utf-8',
        )
        for suffix in ('', '-Italic'):
            size += make_font(family, axes, suffix)
    if size > 2_500_000:
        raise ValueError(f'Fonts total {size} bytes')


if __name__ == '__main__':
    main()
