"""Run against a compiled trusted_node.dart. No user profiles or external LAN."""
import select
import subprocess
import sys
import time
from contextlib import ExitStack

stack = ExitStack()
def start(role, grant=None):
    proc = subprocess.Popen([sys.argv[1], role], stdin=subprocess.PIPE,
                            stdout=subprocess.PIPE, text=True)
    stack.callback(stop,proc)
    call(proc,'open'+(' '+grant if grant else ''),'opened 1' if grant else 'opened 0')
    return proc

def stop(proc):
    if proc.poll() is None:
        send(proc,'exit')
        try:
            proc.wait(3)
        except subprocess.TimeoutExpired:
            proc.kill()
            proc.wait()

def send(proc,msg):
    print(msg,file=proc.stdin,flush=True)

def read(proc):
    assert select.select([proc.stdout],[],[],12)[0], 'fixture timeout'
    line=proc.stdout.readline().strip()
    assert line, 'fixture quit'
    return line

def call(proc,msg,want=None):
    send(proc,msg)
    result=read(proc)
    if want is not None:
        assert result==want,(msg.split()[0],want,result)
    return result

def discover(client,host,ip):
    for _ in range(25):
        call(host,'announce','announced')
        time.sleep(.15)
        endpoint=call(client,'found')
        if endpoint.startswith(ip+':'):
            return endpoint
    raise AssertionError('authenticated discovery failed')

with stack:
    server=start('host')
    phone=start('controller')
    send(server,'pair')
    port=read(server)
    assert port.startswith('port ')
    a=call(phone,'pair '+port.split()[1])
    b=read(server)
    assert a==b and len(a)==24, 'fingerprint mismatch'
    call(server,'confirm incorrect','refused')
    for p in [server,phone]:
        call(p,'confirm '+a,'confirmed')
    print('PASS mutual comparison and mismatch refusal')
    sg,cg=call(server,'grant'),call(phone,'grant')
    call(phone,'listen 127.0.0.1','ready')
    call(server,'listen 127.0.0.1','ready')
    first=discover(phone,server,'127.0.0.1')
    call(phone,'list','1.0.0 idle')
    call(phone,'request odd launch','refused')
    call(phone,'request elemental update','declined')
    call(server,'count','1 0')
    print('PASS scoped status, disallowed project, target denial')
    stop(server)
    stop(phone)
    phone=start('controller',cg)
    server=start('host',sg)
    call(phone,'listen 127.0.0.1','ready')
    call(server,'listen 127.0.0.2','ready')
    second=discover(phone,server,'127.0.0.2')
    assert first!=second
    call(server,'approve','approved')
    call(phone,'request elemental update','queued')
    call(phone,'list','1.1.0 idle')
    call(phone,'request elemental launch','launchRequested')
    call(server,'count','2 2')
    print('PASS two process restart, rediscovery on changed IP/port, approved update and launch')
    call(server,'forget','forgotten')
    call(phone,'list','refused')
    call(server,'count','2 2')
    call(server,'stop','stopped')
    time.sleep(16.3)
    call(phone,'found','offline')
    print('PASS revoke blocks stale endpoint, expires presence with no extra action')
