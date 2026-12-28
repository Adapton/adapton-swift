"""Compile the pinned v8 counter probe and v9 command fixture into native tests."""
import json
from pathlib import Path
import subprocess
import sys
import tempfile

consensus = Path(sys.argv[1]).resolve()
windows = (consensus / 'standard/counts-v8.txt').read_text().strip().splitlines()
scripts = json.loads((consensus / 'experiments/standing/observer.json').read_text())['scripts']
scripts = [dict(s, mode=mode) for s in scripts for mode in ('plain', 'capture', 'span')]
setup = """let e = Engine(history: true)
let g = StandingGroup(e), h = StandingGroup(e)
let branch = e.cell("branch",true), x = e.cell("left-input",2), y = e.cell("right-input",2)
let pick = e.thunk("pick-input",0) { a in a.get(a.get(branch) ? x : y) }
let lhs = e.thunk("left-root",0) { $0.force(pick)+1 }
let rhs = e.thunk("right-root",0) { $0.force(pick)*2 }
var rows = [[Int]]()"""
parity = """let e = Engine(history: logging)
let x = e.cell("x",0)
let p = e.thunk("parity",0) { $0.get(x)%2 }
let outer = e.thunk("outer",0) { $0.force(p) }"""
names = {'left-input': 'x', 'right-input': 'y', 'branch': 'branch',
         'left-root': 'lhs', 'right-root': 'rhs'}
put = 'e.put({x},{v})'
force = 'precondition(e.force({r}) == {v})'
check = 'precondition(e.countsV8 == {row})'


def probe():
    yield parity
    for edits, answer, row in zip([[], [2], [], [], [3], [4, 3]],
                                   [0, None, 0, 0, 1, 1], windows, strict=True):
        for v in edits:
            yield put.format(x='x', v=v)
        if answer is not None:
            yield force.format(r='outer', v=answer)
        yield check.format(row='[' + ','.join(row.split()) + ']')
        yield 'e.resetStats()'


def replay(script, auto):
    yield setup
    for index, step in enumerate(script['steps']):
        op, *args = step['command']
        demands = step['demands']
        timed = op == 'stabilize' and script['mode'] == 'span'
        if timed:
            g = args[0]
            yield f'e.timed("{g}") {{'
        prefix = '    ' if timed else ''
        if op == 'put':
            key, v = args
            yield put.format(x=names[key], v=json.dumps(v))
        elif not auto or op == 'force':
            for root, v in demands:
                yield prefix + force.format(r=names[root], v=v)
        elif op == 'observe':
            g, h, root = args
            r = names[root]
            yield f'let {h} = {g}.observe({r})'
        elif op == 'release':
            h, = args
            yield f'{h}.release()'
        elif op == 'value':
            h, = args
            if step['error'] == 'released':
                yield prefix + f'precondition({h}.value() == nil)'
            else:
                v = demands[0][1]
                yield f'precondition({h}.value() == {v})'
        elif op == 'stabilize':
            g, = args
            yield prefix + f'{g}.stabilize()'
        else:
            raise ValueError(step)
        if timed:
            yield '    ()'
            yield '}'
        if demands and script['mode'] == 'capture':
            r = names[demands[-1][0]]
            yield f'_ = e.checkpoint({r})'
        yield f'rows.append(e.countsV8)'


header = r"""import Foundation
var expected: ([[Int]], Data)?
"""
source = header + 'for logging in [true,false] {\n' + '\n'.join(probe()) + '\n}\n'
source += 'do {\n' + parity.replace("Engine(history: logging)", "Engine(counting: false)") + '\n' + force.format(r="outer",v=0) + '\n' + 'precondition(e.countsV8 == Array(repeating:0,count:10))' + '\n}\n'
for script in scripts:
    for auto in (False, True):
        source += 'do {\n' + '\n'.join(replay(script, auto)) + '\nlet data = try e.history()\n'
        source += ('precondition(expected!.0 == rows && expected!.1 == data)' if auto else
                   'expected = (rows,data)') + '\n}\n'
with tempfile.TemporaryDirectory(dir='.') as tmp:
    path = Path(tmp) / 'main.swift'
    path.write_text(source)
    subprocess.run(['swiftc','Sources/Adapton/Engine.swift',path,'-o',Path(tmp)/'check'], check=True)
    subprocess.run([Path(tmp)/'check'], check=True)
