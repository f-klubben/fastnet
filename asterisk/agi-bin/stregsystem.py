#!/usr/bin/env python3
import json
import os
import sys
import urllib.error
import urllib.parse
import urllib.request

API = os.environ.get('STREGSYSTEM_API', 'https://stregsystem.fklub.dk').rstrip('/')
ROOM_ID = os.environ.get('STREGSYSTEM_ROOM_ID', '10')
TIMEOUT = float(os.environ.get('STREGSYSTEM_TIMEOUT', '5'))


# AGI skriver "agi_xxx: value"-linjer til stdin og afslutter med en tom linje
def consume_agi_environment():
    while True:
        if sys.stdin.readline().strip() == '':
            return


def agi(command):
    sys.stdout.write(command + '\n')
    sys.stdout.flush()
    return sys.stdin.readline().strip()


def set_variable(name, value):
    agi(f'SET VARIABLE {name} "{value}"')


def log(message):
    sys.stderr.write(message + '\n')
    sys.stderr.flush()


def request(path, payload=None, **params):
    url = f'{API}{path}'
    if params:
        url += '?' + urllib.parse.urlencode(params)
    data = None if payload is None else json.dumps(payload).encode()
    http_request = urllib.request.Request(url, data=data, headers={'Content-Type': 'application/json'} if data else {})
    with urllib.request.urlopen(http_request, timeout=TIMEOUT) as response:
        return json.load(response)


def call(path, payload=None, **params):
    try:
        return request(path, payload, **params)
    except urllib.error.HTTPError as error:
        log(f'{path}: {error.code} {error.read().decode(errors="replace")}')
    except (OSError, ValueError) as error:
        log(f'{path}: {error}')
    return None


def member_info(member_id):
    if not member_id.isdigit():
        return None
    return call('/api/member', member_id=member_id)


def check(code):
    info = member_info(code)
    if info is None:
        return
    set_variable('STREG_MEMBER', code)
    set_variable('AGI_RESULT', info['username'])


def sale(member_id, product_id, amount):
    if not (product_id.isdigit() and amount.isdigit()) or int(amount) < 1:
        return
    info = member_info(member_id)
    if info is None:
        return
    result = call(
        '/api/sale',
        {
            'member_id': int(member_id),
            'buystring': f"{info['username']} {int(product_id)}:{int(amount)}",
            'room': ROOM_ID,
        },
    )
    if result is None:
        return
    if result.get('status') not in (200, 201):
        set_variable('AGI_RESULT', result.get('msg', ''))
        return
    set_variable('AGI_RESULT', 'OK')


def main():
    consume_agi_environment()
    # Rydder resultatet fra et tidligere AGI-kald i samme opkald
    set_variable('AGI_RESULT', '')
    command = sys.argv[1] if len(sys.argv) > 1 else ''
    arguments = sys.argv[2:]

    if command == 'check' and len(arguments) == 1:
        check(*arguments)
    elif command == 'sale' and len(arguments) == 3:
        sale(*arguments)
    else:
        log(f'usage: {sys.argv[0]} check <code> | sale <member> <product> <amount>')


if __name__ == '__main__':
    main()
