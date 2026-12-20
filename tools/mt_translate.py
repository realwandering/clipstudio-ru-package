"""Machine-translate long texts with any OpenAI-compatible endpoint (vLLM, llama.cpp, ...).

For every string the matching ru.json terms are put into the prompt, so names of menus,
tools and settings inside sentences match the UI. Output is checked (placeholders, line
breaks, file-filter patterns, Cyrillic present) and retried up to three times; it is
resumable: strings already in the output file are skipped.

    python tools/mt_translate.py todo.json -o long_ru.json \\
        --url http://127.0.0.1:8000/v1/chat/completions --model Qwen/Qwen3.6-35B-A3B-FP8

Review the result with tools/check.py before merging; models sometimes echo a glossary line.
"""
import argparse
import json
import os
import re
import threading
import urllib.request
from concurrent.futures import ThreadPoolExecutor

from common import CYRILLIC, PLACEHOLDER, REPO, load_ru

SYSTEM = (
    'You are a professional software localiser translating the drawing program Clip Studio Paint '
    'from English into Russian. Output ONLY the Russian translation of the given string, nothing else: '
    'no quotes, no comments, no notes.\n'
    'Rules: keep printf placeholders (%s, %d, %.2f, %% ...) exactly and in the same order; keep line '
    'breaks exactly where they are; keep brand names (Clip Studio, CLIP STUDIO ASSETS, Wacom, Photoshop, '
    'iPad ...) in Latin script; keep keyboard key names (Ctrl, Shift, Alt, Enter); address the user with '
    'lowercase «вы»; use natural, concise Russian as in professional software. Names of menus, commands, '
    'panels and settings in the text must use the glossary renderings, in «» quotes if the source quotes '
    'or brackets them.\n\nCore glossary:\n')


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('input', help='todo.json from extract.py, or a JSON list of strings')
    ap.add_argument('-o', '--out', required=True)
    ap.add_argument('--url', default='http://127.0.0.1:8000/v1/chat/completions')
    ap.add_argument('--model', required=True)
    ap.add_argument('--workers', type=int, default=16)
    ap.add_argument('--key', default=os.environ.get('OPENAI_API_KEY', ''), help='bearer token (default $OPENAI_API_KEY)')
    ap.add_argument('--thinking', action='store_true', help='leave the model\'s thinking mode on')
    a = ap.parse_args()

    data = json.load(open(a.input, encoding='utf-8'))
    strings = data['long'] if isinstance(data, dict) else data
    ru = load_ru()
    seed = open(os.path.join(REPO, 'translations', 'glossary.md'), encoding='utf-8').read()
    out = json.load(open(a.out, encoding='utf-8')) if os.path.exists(a.out) else {}
    lock = threading.Lock()

    terms = sorted(((k.strip(), v.strip()) for k, v in ru.items()
                    if 3 <= len(k) <= 40 and '%' not in k and '\n' not in k and re.search('[A-Za-z]{3}', k)),
                   key=lambda kv: -len(kv[0]))
    rx = [(re.compile(r'(?<![A-Za-z])' + re.escape(k) + r'(?![A-Za-z])', re.I), k, v) for k, v in terms]

    def glossary_for(s):
        found, rest = [], s
        for r, k, v in rx:
            if r.search(rest):
                found.append((k, v))
                rest = r.sub(' ', rest)
                if len(found) >= 40:
                    break
        return found

    def call(s):
        g = glossary_for(s)
        user = ''
        if g:
            user += 'Glossary for this string (English = Russian):\n' + '\n'.join(f'{k} = {v}' for k, v in g) + '\n\n'
        user += 'Translate (⏎ marks a line break that must be kept):\n' + s.replace('\r\n', '⏎\n')
        body = {'model': a.model, 'temperature': 0.2, 'max_tokens': 4096,
                'messages': [{'role': 'system', 'content': SYSTEM + seed}, {'role': 'user', 'content': user}]}
        if not a.thinking:
            body['chat_template_kwargs'] = {'enable_thinking': False}
        headers = {'Content-Type': 'application/json'}
        if a.key:
            headers['Authorization'] = 'Bearer ' + a.key
        req = urllib.request.Request(a.url, json.dumps(body).encode(), headers)
        t = json.load(urllib.request.urlopen(req, timeout=600))['choices'][0]['message']['content'].strip()
        t = re.sub(r'^<think>.*?</think>\s*', '', t, flags=re.S)
        if '\r\n' in s:
            t = t.replace('\r\n', '\n').replace('⏎\n', '\n').replace('⏎', '\n').replace('\n', '\r\n')
        else:
            t = t.replace('⏎', '')
        lead, trail = s[:len(s) - len(s.lstrip())], s[len(s.rstrip()):]
        return lead + t.strip() + trail

    def ok(s, t):
        if s.count('|') != t.count('|'):
            return False
        if '|' in s and any(x.startswith('*.') and x.strip() != y.strip() for x, y in zip(s.split('|'), t.split('|'))):
            return False
        return (PLACEHOLDER.findall(s) == PLACEHOLDER.findall(t) and s.count('\r\n') == t.count('\r\n')
                and CYRILLIC.search(t) is not None and ' = ' not in t.replace(s, ''))

    def work(s):
        if s in out:
            return
        best = None
        for _ in range(3):
            try:
                best = call(s)
            except Exception as e:  # network or server error: try again
                print('error:', repr(e)[:200], flush=True)
                continue
            if ok(s, best):
                break
        if best is None:
            return
        with lock:
            out[s] = best
            if not ok(s, best):
                print('check:', repr(s[:80]), flush=True)
            if len(out) % 50 == 0:
                json.dump(out, open(a.out + '.tmp', 'w', encoding='utf-8'), ensure_ascii=False, indent=1)
                os.replace(a.out + '.tmp', a.out)
                print('done', len(out), flush=True)

    with ThreadPoolExecutor(a.workers) as ex:
        list(ex.map(work, strings))
    json.dump(out, open(a.out, 'w', encoding='utf-8'), ensure_ascii=False, indent=1)
    print('finished', len(out))


if __name__ == '__main__':
    main()
