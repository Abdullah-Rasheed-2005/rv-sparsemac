"""
plot_results.py - Draw the figures of the README and docs/
==========================================================
The numbers are read from the tables in docs/, so a figure cannot disagree with
the table it belongs to. Run it again after one of these files has changed:

  budget_accuracy.png   docs/budget_pareto.md   accuracy against the budget
  run_time.png          docs/results.md         cycles per image in the three modes
  order_limit.png       docs/order_study.md     input order and kind of limit

Run from the repository root (a few seconds):
    python3 software/plot_results.py
Writes docs/images/.
"""

import re

import matplotlib
matplotlib.use('Agg')
import matplotlib.pyplot as plt

from paths import ROOT

DOCS = ROOT / 'docs'
OUT = DOCS / 'images'
BLUE, ORANGE, GREY, DARK = '#1F5FA8', '#C2571A', '#7A7A7A', '#222222'

plt.rcParams.update({
    'font.size': 11, 'axes.titlesize': 11, 'axes.labelsize': 11, 'legend.fontsize': 10,
    'xtick.labelsize': 9, 'ytick.labelsize': 9, 'axes.titlelocation': 'left',
    'axes.spines.top': False, 'axes.spines.right': False, 'legend.frameon': False,
    'axes.grid': True, 'grid.color': '#E6E6E6', 'axes.axisbelow': True,
    'figure.constrained_layout.use': True, 'savefig.dpi': 200, 'savefig.facecolor': 'white'})


def table(name, header):
    """Rows of the first table in docs/<name> whose header line starts with 'header'."""
    lines = (DOCS / name).read_text().splitlines()
    start = next(i for i, line in enumerate(lines) if line.startswith(header))
    rows = []
    for line in lines[start + 2:]:
        if not line.startswith('|'):
            break
        rows.append([cell.strip() for cell in line.strip('|').split('|')])
    return rows


def number(text):
    """'none (10,327)' -> 10327.0, '96.81%' -> 96.81"""
    return float(re.search(r'\d[\d,]*\.?\d*', text).group().replace(',', ''))


def cycle_axis(ax, ticks):
    """Logarithmic cycle axis with plain numbers."""
    ax.set_xscale('log')
    ax.set_xticks(ticks, [f'{t:,}' for t in ticks])
    ax.minorticks_off()


def plot_budget():
    """Accuracy against the guaranteed worst case, one line per pruning level."""
    data = {}
    for pruned, limit, acc, _ in table('budget_pareto.md', '| fc1 pruned | budget = '):
        data.setdefault(pruned.replace(' ', ''), []).append(
            (number(limit), number(acc), limit.startswith('none')))
    style = {'80%': (GREY, 's', '-'), '85%': (GREY, '^', '--'),
             '90%': (BLUE, 'o', '-'), '95%': (ORANGE, 'D', '-.')}
    fig, ax = plt.subplots(figsize=(6.4, 4.0))
    for name, points in data.items():
        color, marker, dash = style[name]
        width = 2.4 if name == '90%' else 1.4
        cut = sorted(p for p in points if not p[2] and p[0] >= 600)     # 400 cycles: see the table
        free = [p for p in points if p[2]][0]
        ax.plot([p[0] for p in cut], [p[1] for p in cut], dash, color=color, marker=marker,
                ms=6, lw=width, label=f'{name} pruned')
        ax.plot([cut[-1][0], free[0]], [cut[-1][1], free[1]], ':', color=color, lw=1.2)
        ax.plot(free[0], free[1], marker, mfc='white', mec=color, mew=1.6, ms=7)
    chosen = next(p for p in data['90%'] if p[0] == 1000)
    ax.annotate(f'used in hardware:\n1,000 cycles, {chosen[1]:.2f}%', chosen[:2], (1000, 97.9),
                ha='center', color=BLUE, fontsize=10,
                arrowprops=dict(arrowstyle='-', color=BLUE, shrinkB=5))
    ax.plot([], [], 'o', mfc='white', mec=DARK, mew=1.4, ms=7, label='no budget')
    cycle_axis(ax, (600, 800, 1000, 1300, 1700, 2200, 3500, 5500, 10000))
    ax.set_ylim(87.4, 99)
    ax.set_xlabel('Guaranteed worst case of layer 1 (clock cycles)')
    ax.set_ylabel('Test accuracy (%)')
    ax.set_title('Accuracy against the guaranteed worst case')
    ax.legend(loc='lower right')
    return fig


def plot_run_time():
    """Accelerator cycles per image without a budget, with it and in constant time."""
    rows = {r[0]: [number(v) for v in r[1:]]
            for r in table('results.md', '| | No budget | Budget 1,000 |') if 'Accelerator' in r[0]}
    mean, slow, full = (next(v for k, v in rows.items() if word in k)
                        for word in ('average', 'slowest of the 100', 'all-255'))
    names = ['No budget', 'Budget 1,000', 'Budget 1,000 +\nconstant time']
    fig, ax = plt.subplots(figsize=(6.4, 2.7))
    for y, values in enumerate(zip(mean, slow, full)):
        ax.plot([min(values), max(values)], [y, y], color='#BDBDBD', lw=3, zorder=1)
    y = range(3)
    ax.plot(mean, y, 'o', color=BLUE, ms=8, label='average image')
    ax.plot(slow, y, 'D', color=ORANGE, ms=7, label='slowest of 100 test images')
    ax.plot(full, y, 's', mfc='none', mec=DARK, mew=1.6, ms=11, label='all pixels at 255')
    ax.annotate(f'{full[0]:,.0f}', (full[0], 0), (0, -22), textcoords='offset points', ha='center')
    ax.annotate(f'{full[2]:,.0f} for every image', (full[2], 2), (12, 0),
                textcoords='offset points', va='center')
    ax.set_yticks(y, names)
    ax.set_ylim(2.5, -0.5)
    ax.set_xlim(0, 6400)
    ax.set_xticks(range(0, 6001, 1000), [f'{t:,}' for t in range(0, 6001, 1000)])
    ax.grid(axis='y', visible=False)
    ax.set_xlabel('Accelerator run time (clock cycles)')
    ax.set_title('Run time per image in the three modes')
    fig.legend(*ax.get_legend_handles_labels(), loc='outside lower center', ncols=3)
    return fig


def plot_order():
    """Three input orders with a pixel limit and with a cycle limit."""
    rows = table('order_study.md', '| Limit counted in |')
    limits = (1000, 1300, 1700, 2200)
    style = {'raster': ('raster order', GREY, '^', '--'),
             'brightest first, sorted per image':
                 ('brightest first (sorts every image)', ORANGE, 'D', '-.'),
             'most useful first': ('most useful first (one fixed order)', BLUE, 'o', '-')}
    fig, axes = plt.subplots(1, 2, figsize=(6.4, 3.8), sharey=True)
    for ax, unit, title in zip(axes, ('nonzero pixels', 'cycles'),
                               ('Limit on the number of pixels', 'Limit on the clock cycles')):
        for key, (label, color, marker, dash) in style.items():
            row = next(r for r in rows if r[:3] == [unit, key, 'yes'])
            ax.plot(limits, [number(v) for v in row[3:7]], dash, color=color, marker=marker,
                    ms=9 if color == ORANGE else 6, lw=2.4 if color == BLUE else 1.6, label=label)
        cycle_axis(ax, limits)
        ax.margins(x=0.07)
        ax.set_title(title)
        ax.set_xlabel('Guaranteed worst case (cycles)')
    axes[0].set_ylabel('Test accuracy (%)')
    axes[0].set_ylim(59, 100)
    fig.legend(*axes[0].get_legend_handles_labels(), loc='outside lower center', ncols=2)
    return fig


FIGURES = {'budget_accuracy.png': plot_budget, 'run_time.png': plot_run_time,
           'order_limit.png': plot_order}

if __name__ == '__main__':
    OUT.mkdir(exist_ok=True)
    for file_name, draw in FIGURES.items():
        draw().savefig(OUT / file_name)
        print(f'written: {OUT / file_name}')
