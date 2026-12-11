import re
import unicodedata

FRACTION_SLASH = "\u2044"
WHITESPACE = re.compile(r"\s+")
QUOTES = str.maketrans({"\u2018": "'", "\u2019": "'", "\u201c": '"', "\u201d": '"'})
BRACKETS = re.compile(r"[()\[\]{}]")
EDGE_PUNCTUATION = " .,;:!?\"'*-\u2013\u2014"
PLURAL_ENDINGS = (("ies", "y"), ("oes", "o"), ("ches", "ch"), ("shes", "sh"), ("xes", "x"), ("ses", "s"))


def _expand_vulgar_fractions(text: str) -> str:
    return "".join(
        " " + unicodedata.normalize("NFKC", char) + " "
        if "VULGAR FRACTION" in unicodedata.name(char, "")
        else char
        for char in text
    )


def sentence_key(text: str) -> str:
    """Key used to detect a sentence that also occurs in the training data.

    Vulgar fractions become ASCII fractions surrounded by spaces, then NFKC,
    fraction slash to "/", casefold, whitespace collapsed and stripped.
    """
    text = _expand_vulgar_fractions(text)
    text = unicodedata.normalize("NFKC", text).replace(FRACTION_SLASH, "/")
    return WHITESPACE.sub(" ", text.casefold()).strip()


def name_key(text: str) -> str:
    """Key used to compare a predicted name with a gold food entity.

    NFKC, casefold, curly quotes made straight, brackets replaced by spaces,
    whitespace collapsed, punctuation stripped from both ends.
    """
    text = unicodedata.normalize("NFKC", text).casefold().translate(QUOTES)
    text = BRACKETS.sub(" ", text)
    return WHITESPACE.sub(" ", text).strip(EDGE_PUNCTUATION)


def name_tokens(key: str) -> list[str]:
    return re.findall(r"\w+", key)


def singular(token: str) -> str:
    for ending, replacement in PLURAL_ENDINGS:
        if token.endswith(ending) and len(token) > len(ending) + 1:
            return token[: -len(ending)] + replacement
    if token.endswith("s") and not token.endswith("ss") and len(token) > 3:
        return token[:-1]
    return token


def singular_key(key: str) -> str:
    return " ".join(singular(token) for token in name_tokens(key))
