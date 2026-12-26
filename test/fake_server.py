#!/usr/bin/env python3
"""A small language server for the tests of vim-lspkit.

It speaks the Language Server Protocol on stdin/stdout and knows nothing of
any language: a line holding BAD is an error, a line holding WARN a warning,
the completion offers the words of the file, and so on. Columns are counted
in UTF-16 units, like most servers.
"""
import json
import re
import sys

docs = {}


def read():
    length = 0
    while True:
        line = sys.stdin.buffer.readline()
        if not line:
            sys.exit(0)
        line = line.strip()
        if not line:
            break
        name, _, value = line.decode('ascii').partition(':')
        if name.lower() == 'content-length':
            length = int(value)
    return json.loads(sys.stdin.buffer.read(length).decode('utf-8'))


def send(msg):
    msg['jsonrpc'] = '2.0'
    body = json.dumps(msg).encode('utf-8')
    sys.stdout.buffer.write(b'Content-Length: %d\r\n\r\n' % len(body) + body)
    sys.stdout.buffer.flush()


def units(text):
    """The length of text in UTF-16 units."""
    return len(text.encode('utf-16-le')) // 2


def char_at(line, character):
    """The index in line of UTF-16 column character."""
    n = 0
    for i, c in enumerate(line):
        if n >= character:
            return i
        n += units(c)
    return len(line)


def publish(uri):
    diags = []
    for i, line in enumerate(docs[uri].split('\n')):
        for word, severity in (('BAD', 1), ('WARN', 2)):
            col = line.find(word)
            if col >= 0:
                start = units(line[:col])
                diags.append({'range': {'start': {'line': i, 'character': start},
                                        'end': {'line': i, 'character': start + len(word)}},
                              'severity': severity, 'code': word.lower(),
                              'message': word.lower() + ' word here'})
    send({'method': 'textDocument/publishDiagnostics',
          'params': {'uri': uri, 'diagnostics': diags}})


def word_at(uri, pos):
    lines = docs[uri].split('\n')
    line = lines[pos['line']] if pos['line'] < len(lines) else ''
    i = char_at(line, pos['character'])
    start = i
    while start > 0 and re.match(r'\w', line[start - 1]):
        start -= 1
    end = i
    while end < len(line) and re.match(r'\w', line[end]):
        end += 1
    return line[start:end]


def handle(msg):
    method = msg.get('method')
    params = msg.get('params') or {}
    if method == 'initialize':
        return {'capabilities': {
            'textDocumentSync': {'openClose': True, 'change': 1, 'save': {'includeText': False}},
            'completionProvider': {'triggerCharacters': ['.']},
            'hoverProvider': True, 'definitionProvider': True, 'referencesProvider': True,
            'renameProvider': True, 'documentFormattingProvider': True,
            'signatureHelpProvider': {'triggerCharacters': ['(', ',']}},
            'serverInfo': {'name': 'fake', 'version': '1'}}
    if method == 'textDocument/didOpen':
        docs[params['textDocument']['uri']] = params['textDocument']['text']
        publish(params['textDocument']['uri'])
    elif method == 'textDocument/didChange':
        docs[params['textDocument']['uri']] = params['contentChanges'][-1]['text']
        publish(params['textDocument']['uri'])
    elif method == 'textDocument/completion':
        uri = params['textDocument']['uri']
        words = sorted(set(re.findall(r'[A-Za-z_]\w{2,}', docs[uri])))
        items = [{'label': w, 'kind': 6, 'detail': 'word'} for w in words]
        items.append({'label': 'snippet', 'kind': 15, 'insertTextFormat': 2,
                      'insertText': 'snip(${1:arg})$0'})
        items.append({'label': 'imported', 'kind': 3,
                      'additionalTextEdits': [{'range': {'start': {'line': 0, 'character': 0},
                                                         'end': {'line': 0, 'character': 0}},
                                               'newText': 'import imported\n'}]})
        return {'isIncomplete': False, 'items': items}
    elif method == 'textDocument/hover':
        word = word_at(params['textDocument']['uri'], params['position'])
        return {'contents': {'kind': 'markdown',
                             'value': '```\n' + word + '()\n```\nThe word ' + word + '.'}}
    elif method in ('textDocument/definition', 'textDocument/references'):
        uri = params['textDocument']['uri']
        word = word_at(uri, params['position'])
        res = []
        for i, line in enumerate(docs[uri].split('\n')):
            for m in re.finditer(r'\b%s\b' % re.escape(word), line):
                res.append({'uri': uri, 'range': {
                    'start': {'line': i, 'character': units(line[:m.start()])},
                    'end': {'line': i, 'character': units(line[:m.end()])}}})
        return res[:1] if method.endswith('definition') else res
    elif method == 'textDocument/rename':
        uri = params['textDocument']['uri']
        word = word_at(uri, params['position'])
        edits = []
        for i, line in enumerate(docs[uri].split('\n')):
            for m in re.finditer(r'\b%s\b' % re.escape(word), line):
                edits.append({'range': {
                    'start': {'line': i, 'character': units(line[:m.start()])},
                    'end': {'line': i, 'character': units(line[:m.end()])}},
                    'newText': params['newName']})
        return {'changes': {uri: edits}}
    elif method == 'textDocument/formatting':
        uri = params['textDocument']['uri']
        edits = []
        for i, line in enumerate(docs[uri].split('\n')):
            stripped = line.rstrip(' ')
            if stripped != line:
                edits.append({'range': {'start': {'line': i, 'character': units(stripped)},
                                        'end': {'line': i, 'character': units(line)}},
                              'newText': ''})
        return edits
    elif method == 'textDocument/signatureHelp':
        return {'signatures': [{'label': 'f(first, second)',
                                'parameters': [{'label': 'first'}, {'label': 'second'}]}],
                'activeSignature': 0, 'activeParameter': 1}
    elif method == 'shutdown':
        return None
    elif method == 'exit':
        sys.exit(0)
    return None


while True:
    msg = read()
    result = handle(msg)
    if 'id' in msg and 'method' in msg:
        send({'id': msg['id'], 'result': result})
