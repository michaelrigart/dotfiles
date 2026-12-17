# The words and operators of shell text, for the pre-merge gate (xreview-guard.py) and the push
# guard (git-push-guard.py) beside this file.
# Spec: docs/superpowers/specs/2026-12-15-guards-quoted-separator-design.md.
#
# The words are shlex's (posix, punctuation_chars). shlex drops the quotes and so returns the same
# text for a quoted '|' and a real one; here only a real one is an Operator.
#
# Written for /usr/bin/python3 (3.9).
import re

PUNCT = ";&|()<>\n"                    # a newline separates commands; it is not a blank
BLANKS = " \t\r"
# An unquoted substitution whose body has been taken out: $(( )), $( ), <( ), >( ) and ` `.
EMPTIED = re.compile(r"\$\(\(\)\)|[$<>]\(\)|``")


class Operator(str):
    """A run of unquoted separators. It equals its text, like any str: ask is_operator."""


def is_operator(token, *texts):
    """Is token an operator - one of texts, when any are given?"""
    return isinstance(token, Operator) and (not texts or token in texts)


class Expansion(str):
    """A word holding an unquoted substitution, its body taken out. The shell may split it into
    several words."""


class Leading(Expansion):
    """An Expansion that begins with the substitution: the shell may also drop the word."""


def split_words(text, escapes=False, whole=False):
    """text's words, quotes and escapes removed, and its Operators, in order. Inside double quotes
    a backslash is dropped before \\" and \\\\ only, as shlex does; escapes=True also drops it before
    $ and `, as the shells do. The parentheses an unquoted substitution leaves are an Operator, and
    end the word; with whole=True they stay in it, and the word is an Expansion. Raises ValueError
    on unbalanced quotes or a lone final backslash."""
    out, word, kind, quoting, i, n = [], None, str, None, 0, len(text)
    escaped = '"\\$`' if escapes else '"\\'

    def emptied(at):
        return EMPTIED.match(text, at) if whole else None

    while i < n:
        c = text[i]
        if quoting == "'":
            if c == "'":
                quoting = None
            else:
                word += c
        elif c == "\\":
            i += 1
            if i == n:
                raise ValueError("No escaped character")
            keep = quoting is not None and text[i] not in escaped
            word = (word or "") + ("\\" if keep else "") + text[i]
        elif quoting:
            if c == '"':
                quoting = None
            else:
                word += c
        elif c in "'\"":
            quoting, word = c, word or ""
        elif emptied(i):
            group = emptied(i).group()
            if kind is str:
                kind = Expansion if word else Leading
            word, i = (word or "") + group, i + len(group) - 1
        elif c in PUNCT or c in BLANKS:
            if word is not None:
                out.append(kind(word))
                word, kind = None, str
            if c in PUNCT:
                start = i
                while i < n and text[i] in PUNCT and not emptied(i):
                    i += 1
                out.append(Operator(text[start:i]))
                continue
        else:
            word = (word or "") + c
        i += 1
    if quoting:
        raise ValueError("No closing quotation")
    if word is not None:
        out.append(kind(word))
    return out
