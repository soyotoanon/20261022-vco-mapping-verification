"""Add first measured peaks to the eight sweep summaries, without mixing different runs."""
import csv
import math
from collections import defaultdict
from pathlib import Path

data = Path(__file__).resolve().parents[1] / 'data'


def read(file):
    with (data / file).open(encoding='utf-8-sig', newline='') as stream:
        return list(csv.DictReader(stream))


def write(file, rows):
    with (data / file).open('w', encoding='utf-8-sig', newline='') as stream:
        writer = csv.DictWriter(stream, fieldnames=list(rows[0]))
        writer.writeheader()
        writer.writerows(rows)


def measure(runs):
    crossings, samples, peaks = [], [], []
    for trial, values in runs.items():
        values.sort()
        for i, (f, y) in enumerate(values):
            if y <= 6:
                continue
            samples.append((f, -y, trial))
            if i == 0:
                continue
            f0, y0 = values[i-1]
            if y0 <= 6:
                crossings.append((f0 * (f/f0)**((6-y0)/(y-y0)), trial))
            if i+1 < len(values) and y0 < y > values[i+1][1]:
                peaks.append((f, -y, trial))

    def point(options):
        if not options:
            return '', '', ''
        f, neg_y, run = min(options)
        return f'{f:g}', f'{-neg_y:.6f}', run

    freq, db, run = point(peaks)
    sample_freq, sample_db, sample_run = point(samples)
    crossing, via = min(crossings) if crossings else (None, '')
    return {
        '首个超6dB局部峰_kHz': freq, '首个超6dB局部峰_dB': db, '首峰轮次': run,
        '首次超过6dB的实测频率_kHz': sample_freq, '首个超限点_dB': sample_db, '首个超限点轮次': sample_run,
        '首次上穿6dB插值_kHz': f'{crossing:.4f}' if crossing else '', '上穿轮次': via
    }


def main():
    pairs = defaultdict(lambda: defaultdict(list))
    for r in read('all_pairs.csv'):
        if r['quality'] != 'ok':
            continue
        pairs[r['id'].upper()][r['trial']].append((float(r['kHz']), float(r['gain_dB'])))
    rows = read('groups.csv')
    for r in rows:
        k = r['编号']
        runs = pairs[k]
        freq, amp = max((v for run in runs.values() for v in run), key=lambda v: v[1])
        if not (math.isclose(amp, float(r['最高单次增益_dB']), abs_tol=1e-5)
                and freq == float(r['对应频率_kHz'])):
            raise ValueError(f'{k} maximum does not match source summary')
        r.update(measure(runs))
        print(k, r['首次上穿6dB插值_kHz'], r['首次超过6dB的实测频率_kHz'], r['首个超6dB局部峰_kHz'],
              r['首个超6dB局部峰_dB'], r['首峰轮次'])
    write('groups.csv', rows)


if __name__ == '__main__':
    main()
