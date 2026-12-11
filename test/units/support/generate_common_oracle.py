"""Regenerate test/units/fixtures/common_oracle.json.gz: Python's float repr,
round(x, 6), float(Fraction), statistics.mean and the _common.py helpers.

Run from the ingredient-parser checkout root with the venv python:
    python <gem>/test/units/support/generate_common_oracle.py <gem>/test/units/fixtures/common_oracle.json.gz
"""

import gzip
import json
import random
import struct
import sys
from fractions import Fraction
from statistics import mean

from ingredient_parser._common import (
    fraction_obj_to_str,
    intermediate_fraction_to_unicode,
    is_float,
    is_fraction,
    is_range,
)

rng = random.Random(7)


def random_float():
    kind = rng.random()
    if kind < 0.3:
        return rng.random()
    if kind < 0.5:
        return rng.uniform(-1000, 1000)
    if kind < 0.7:
        return round(rng.random(), 7) + rng.choice([5e-7, -5e-7, 0, 1e-17])
    if kind < 0.8:
        return struct.unpack("d", struct.pack("Q", rng.getrandbits(64)))[0]
    if kind < 0.9:
        return rng.choice([1, -1]) * rng.random() * 10 ** rng.randint(-25, 25)
    return rng.randint(0, 10**7) / 10**7 + 0.0000005


def bits(value):
    return struct.unpack("Q", struct.pack("d", value))[0]


floats = [random_float() for _ in range(5000)]
floats += [0.0, -0.0, 1e16, 1e15, 1e-4, 1e-5, 5e-324, 1.7976931348623157e308, 0.1, 1e22, 1.5e16, -1e-9]
floats_out = [[bits(x), repr(x), repr(round(x, 6))] for x in floats]

fractions = []
for _ in range(2000):
    frac = Fraction(rng.randint(-(10**25), 10**25), rng.randint(1, 10**25))
    fractions.append(frac)
for _ in range(2000):
    frac = Fraction(rng.randint(0, 1000), rng.choice([1, 2, 3, 4, 5, 6, 7, 8, 16, 10, 100, 1000]))
    fractions.append(frac + Fraction(rng.choice([0, 1, -1]), 10 ** rng.randint(11, 16)))
fractions_out = [
    [str(f.numerator), str(f.denominator), repr(float(f)), fraction_obj_to_str(f)] for f in fractions
]

means = []
for _ in range(2000):
    values = [rng.random() for _ in range(rng.randint(1, 6))]
    means.append([[bits(v) for v in values], repr(round(mean(values), 6))])

strings = [
    "1", "2.5", ".25", "1-2", "1x", "-5", "nan", "inf", "-inf", "-infinity", "-nan", "1e5",
    "1E-5", "1_000", "1__0", "1_", "_1", "1.", "1.e3", "٣", "٣.٥", "1 ", "1\u00a0", "1\n",
    "1e", "+1", "--1", "-.5", "-", ".", "0x1f", "1j", "١٢", "𝟙", "1.5.5", "12abc", "1,5",
    "1e+5", "1e5.5", "٣-٤", "1-2\n", "1 -2", "1 - 2", "#1$2-#3$4", "1#1$2", "#1$2", "2#1$4",
    "1.5-3#1$2", "1\u2009-2", "1-2 dozen", "1\x1c-2", "٣#١$٢", "#2$6", "1#2$6-1#4$6",
]
for _ in range(3000):
    strings.append("".join(rng.choice("0123456789.-_e+#$ x٣\u00a0j") for _ in range(rng.randint(1, 7))))
checks = [
    [s, is_float(s), is_range(s), is_fraction(s), intermediate_fraction_to_unicode(s)]
    for s in strings
]

with gzip.open(sys.argv[1], "wt", encoding="utf-8") as out:
    json.dump(
        {"floats": floats_out, "fractions": fractions_out, "means": means, "checks": checks},
        out,
        ensure_ascii=False,
    )
