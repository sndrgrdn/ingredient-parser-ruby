"""Regenerate test/units/fixtures/pint_oracle.json.gz from pint, the oracle for
IngredientParser::Units.

Run from the ingredient-parser checkout root with the venv python:
    python <gem>/test/units/support/generate_oracle.py <gem>/test/units/fixtures/pint_oracle.json.gz
"""

import gzip
import json
import random
import sqlite3
import sys
from fractions import Fraction

import pint

from ingredient_parser import UREG
from ingredient_parser.en._constants import UNITS
from ingredient_parser.en._utils import (
    MISINTERPRETED_UNITS,
    UNIT_REPLACEMENTS,
    VOLUMETRIC_UNITS_W_ALTERNATIVES,
    convert_to_pint_unit,
)

ERRORS = {
    "UndefinedUnitError": "UndefinedUnitError",
    "DefinitionSyntaxError": "DefinitionSyntaxError",
    "AssertionError": "DefinitionSyntaxError",
    "TokenError": "TokenError",
    "OffsetUnitCalculusError": "OffsetUnitCalculusError",
    "DimensionalityError": "DimensionalityError",
    "ValueError": "ArgumentError",
    "ZeroDivisionError": "ZeroDivisionError",
    "TypeError": "TypeError",
}


def error_name(exc):
    return "!" + ERRORS.get(type(exc).__name__, type(exc).__name__)


def magnitude(value):
    if isinstance(value, Fraction):
        return f"F:{value.numerator}/{value.denominator}"
    if isinstance(value, bool):
        raise TypeError(value)
    if isinstance(value, int):
        return f"i:{value}"
    if isinstance(value, float):
        return f"f:{value!r}"
    raise TypeError(type(value))


def parse(text):
    try:
        return str(UREG(text).units)
    except Exception as exc:  # noqa: BLE001
        return error_name(exc)


def registry_input(unit):
    """The string convert_to_pint_unit hands to UREG for a parser unit."""
    for regex, replacement in UNIT_REPLACEMENTS:
        unit = regex.sub(replacement, unit)
    return unit.lower()


rng = random.Random(20260101)

con = sqlite3.connect("train/data/training.sqlite3")
sentences = [row[0] for row in con.execute("select sentence from en")]
tokens = sorted({token.lower() for sentence in sentences for token in sentence.split()})

unit_keys = list(UREG._units.keys())
prefixes = [key for key in UREG._prefixes.keys() if key]
parser_units = sorted({unit for group in UNITS.values() for unit in group} | set(UNITS))

inputs = set()
inputs.update(unit_keys)
inputs.update(key + "s" for key in unit_keys)
inputs.update(key.lower() for key in unit_keys)
inputs.update(tokens)
inputs.update(registry_input(token) for token in tokens)
inputs.update(registry_input(unit) for unit in parser_units)
for system_units in VOLUMETRIC_UNITS_W_ALTERNATIVES.values():
    inputs.update(system_units.values())
for _ in range(3000):
    inputs.add(rng.choice(prefixes) + rng.choice(unit_keys) + rng.choice(["", "s"]))

pieces = (
    rng.sample(unit_keys, 200)
    + rng.sample(tokens, 400)
    + ["1", "2", "0.5", "1/2", "3e2", ".5", "1_0", "07", "0x1f", "1j", "nan", "inf"]
    + ["per", "squared", "cubed", "cubic", "square", "sq", "dimensionless"]
)
operators = [" ", " ", " ", "*", "/", "**", "^", "+", "-", " per ", "(", ")", ",", ".", "%", "×", "·", "²", "°", "#", "$", "\\", "'", "[", "]", "?", "!", "//"]
for _ in range(8000):
    parts = [rng.choice(pieces)]
    for _ in range(rng.randint(0, 3)):
        parts.append(rng.choice(operators))
        parts.append(rng.choice(pieces))
    inputs.add("".join(parts))

expressions = {text: parse(text) for text in sorted(inputs) if "\0" not in text}

unit_strings = sorted(
    {
        str(result)
        for unit in parser_units
        for system in ["us_customary", "imperial", "metric", "australian", "japanese"]
        if isinstance(result := convert_to_pint_unit(unit, system), pint.Unit)
    }
)
targets = ["g", "kg", "mg", "oz", "lb", "ml", "l", "cup", "tablespoon", "teaspoon", "fluid_ounce", "imperial_cup", "metric_cup", "jp_cup", "aus_tablespoon", "pint", "gallon", "inch", "cm", "count", "degF", "kelvin"]
magnitudes = [Fraction(1), Fraction(3, 2), Fraction(1, 3), Fraction(5, 8), Fraction(250), Fraction(7, 1000)]
densities = {"default": None, "half": "0.5 g/ml", "fraction": Fraction(9, 10)}

conversions = []
for unit in unit_strings:
    for target in targets:
        for value in magnitudes:
            quantity = value * UREG(unit).units
            row = {"unit": unit, "target": target, "value": magnitude(value)}
            try:
                converted = quantity.to(target)
                row["plain"] = [magnitude(converted.magnitude), str(converted.units), f"{converted.units:P}"]
            except Exception as exc:  # noqa: BLE001
                row["plain"] = error_name(exc)
            for name, density in densities.items():
                if density is None:
                    p = 1000 * UREG("kg/m^3")
                elif isinstance(density, str):
                    p = UREG(density)
                else:
                    p = density * UREG("g/ml").units
                try:
                    with UREG.context("density", p=p):
                        converted = quantity.to(target)
                    row[name] = [magnitude(converted.magnitude), str(converted.units)]
                except Exception as exc:  # noqa: BLE001
                    row[name] = error_name(exc)
            conversions.append(row)

sums = []
for _ in range(2000):
    left, right = rng.choice(unit_strings), rng.choice(unit_strings)
    a, b = rng.choice(magnitudes), rng.choice(magnitudes)
    row = {"left": [magnitude(a), left], "right": [magnitude(b), right]}
    for op_name, op in (("add", lambda x, y: x + y), ("sub", lambda x, y: x - y)):
        try:
            result = op(a * UREG(left).units, b * UREG(right).units)
            row[op_name] = [magnitude(result.magnitude), str(result.units)]
        except Exception as exc:  # noqa: BLE001
            row[op_name] = error_name(exc)
    sums.append(row)

with gzip.open(sys.argv[1], "wt", encoding="utf-8") as out:
    json.dump(
        {
            "pint_version": pint.__version__,
            "expressions": expressions,
            "conversions": conversions,
            "sums": sums,
            "misinterpreted_units": MISINTERPRETED_UNITS,
        },
        out,
        ensure_ascii=False,
        sort_keys=True,
    )
