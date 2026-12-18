"""Tokenizer for Swift string literals. Finds literals (incl. nested in interpolations)."""
import re, sys

def scan(src):
    """Return list of (start, end, depth) for every string literal, end exclusive."""
    out = []
    def string(i, depth):
        # src[i] == '"'
        multi = src.startswith('"""', i)
        q = '"""' if multi else '"'
        j = i + len(q)
        while True:
            if src.startswith(q, j):
                j += len(q); break
            c = src[j]
            if c == '\\':
                if src[j+1] == '(':
                    j = code(j+2, depth+1, stop_paren=True)
                else:
                    j += 2
                continue
            j += 1
        out.append((i, j, depth))
        return j
    def code(i, depth, stop_paren=False):
        par = 0
        n = len(src)
        while i < n:
            c = src[i]
            if src.startswith('//', i):
                i = src.index('\n', i); continue
            if src.startswith('/*', i):
                i = src.index('*/', i) + 2; continue
            if src.startswith('#"', i):
                i = src.index('"#', i+2) + 2; continue
            if c == '"':
                i = string(i, depth); continue
            if c == '(':
                par += 1
            elif c == ')':
                if stop_paren and par == 0:
                    return i + 1
                par -= 1
            i += 1
        return i
    code(0, 0)
    return out

def key_of(lit):
    """Format key: interpolations -> %@ ; returns python string of the key (unescaped)."""
    multi = lit.startswith('"""')
    body = lit[3:-3] if multi else lit[1:-1]
    res = []; i = 0
    while i < len(body):
        if body.startswith('\\(', i):
            par = 0; j = i + 2
            while True:
                ch = body[j]
                if ch == '"':
                    # skip nested string
                    k = j + 1
                    while body[k] != '"' or body[k-1] == '\\':
                        if body.startswith('\\(', k):
                            p2 = 0; k += 2
                            while not (body[k] == ')' and p2 == 0):
                                if body[k] == '(': p2 += 1
                                elif body[k] == ')': p2 -= 1
                                k += 1
                        k += 1
                    j = k + 1; continue
                if ch == '(': par += 1
                elif ch == ')':
                    if par == 0: break
                    par -= 1
                j += 1
            res.append('%@'); i = j + 1; continue
        if body[i] == '\\':
            nxt = body[i+1]
            if nxt == 'n': res.append('\n'); i += 2; continue
            if nxt == '"': res.append('"'); i += 2; continue
            if nxt == '\\': res.append('\\'); i += 2; continue
            if nxt == '\n': i += 2; continue   # line continuation in multi-line literal
            res.append(body[i:i+2]); i += 2; continue
        res.append(body[i]); i += 1
    return ''.join(res)
