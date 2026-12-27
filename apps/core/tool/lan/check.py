import subprocess,sys,select
def line(p):
 if not select.select([p.stdout],[],[],25)[0]:raise TimeoutError()
 r=p.stdout.readline().strip()
 assert r
 return r
def tell(p,s):p.stdin.write(s+'\n');p.stdin.flush()
def do(p,s):tell(p,s);return line(p)
def test(receiver,sysname,mode,op,expect,count):
 sender=b if receiver==a else a
 port=do(receiver,'receive '+sysname+' '+mode)
 assert port.startswith('port '),port
 r=do(sender,'ask '+port.split()[1]+' '+sysname+' '+op)
 ack=line(receiver)
 print(sysname,mode,op,r,ack,flush=True)
 assert r==expect and ack==('refused ' if r.startswith('refused') else 'done ')+str(count)
 if r.startswith(('queued ', 'confirmOnTarget ')):
  assert do(sender, 'dismiss')=='dismissed'
def start():
 return subprocess.Popen([sys.argv[1]],stdin=subprocess.PIPE,stdout=subprocess.PIPE,text=True,
    env={'PATH':'/nonexistent','HOME':'/nonexistent','DBUS_SESSION_BUS_ADDRESS':'unix:path=/nonexistent/bus'})
a=start();b=start()
try:
 x=line(a);y=line(b)
 assert x!=y and len(x)==88
 port=do(a,'exchange')
 assert port.startswith('port ')
 match=do(b,'exchange '+port.split()[1])
 assert line(a)==match and len(match)==24
 assert do(a,'verify mismatch')=='refused 0'
 assert do(a,'receive linux ok')=='refused 0'
 assert do(a,'verify '+match)==do(b,'verify '+match)=='paired'
 print('PASS fresh visual fingerprint exchange, mismatch refusal, no desktop session or tool PATH')
 test(a,'linux','ok','status','online 0',0)
 test(b,'android','ok','update','confirmOnTarget 0',1)
 test(a,'linux','empty','install','queued 0',1)
 test(a,'linux','ok','launch','launchRequested 0',1)
 test(b,'linux','ok','update','queued 0',1)
 test(a,'linux','deny','update','declined 0',0)
 test(b,'android','change','launch','refused 0',0)
 # Same grant, fresh authenticated connections. Each recheck must dispatch zero actions.
 def begin(platform,mode):
  port=do(a,'receive '+platform+' '+mode)
  assert port.startswith('port ')
  return port.split()[1]
 def check(platform,mode,expected):
  port=begin(platform,mode)
  result=do(b,'check '+port)
  count=line(a)
  assert (result,count)==(expected,'refused 0' if expected=='refused 0' else 'done 0'),(platform,mode,result,count)
 for platform,item,op in [('linux','elemental','install'),('android','tipstroke','update'),('windows','shadow','update')]:
  mode='empty' if op=='install' else 'ok'
  port=begin(platform,mode)
  assert do(b,'ask '+port+' '+platform+' '+op)==('confirmOnTarget 0' if platform=='android' else 'queued 0')
  assert line(a)=='done 1'
  pending=f'{platform} {op} {item} 1.1.0 true'
  assert do(b,'pending')==pending
  # A closed one-shot endpoint is offline. This is never a failed install receipt.
  assert do(b,'check '+port)=='refused 0'
  assert do(b,'pending')==pending
  check(platform,mode,'observed absent' if op=='install' else 'observed 1.0.0')
  check(platform,'newer','observed 1.2.0')
  check(platform,'stable','refused 0')
  check(platform,'other','refused 0')
  check('windows' if platform!='windows' else 'linux','complete','refused 0')
  check(platform,'change','refused 0')
  assert do(b,'pending')==pending
  # A second submission is refused locally, leaving this listener for a read.
  port=begin(platform,'complete')
  assert do(b,'ask '+port+' '+platform+' update')=='refused 0'
  assert do(b,'check '+port)=='observed 1.1.0' and line(a)=='done 0'
  assert do(b,'pending')=='none'
  print('PASS',platform,'one dispatch, offline, stale/other version, channel/item/platform, duplicate blocked, status only')
 test(a,'linux','ok','wrong-version','refused 0',0)
 assert do(b,'pending')=='none'
 test(a,'linux','change','update','refused 0',0)
 assert do(b,'pending')=='linux update elemental 1.1.0 true'
 assert do(b,'dismiss')=='dismissed'
 test(a,'linux','ok','cancel','refused 0',0)
 assert do(b,'pending')=='none'
 test(a,'linux','deny','update','declined 0',0)
 assert do(b,'pending')=='none'
 test(a,'linux','lost','update','refused 0',1)
 assert do(b,'pending')=='linux update elemental 1.1.0 true'
 c=start()
 try:
  assert line(c) not in (x,y)
  assert do(c,'pair '+y+' all')=='paired'
  port=do(c,'receive linux complete').split()[1]
  assert do(b,'check '+port)=='refused 0'
 finally:
  c.kill();c.wait()
 assert do(b,'pending')=='linux update elemental 1.1.0 true'
 check('linux','ok','observed 1.0.0')
 assert do(b,'dismiss')=='dismissed' and do(b,'pending')=='none'
 test(a,'linux','lost','update','refused 0',1)
 assert do(b,'disable')=='disabled' and do(b,'pending')=='none'
 assert do(b,'pair '+x+' all')=='paired' and do(b,'pending')=='none'
 print('PASS cancel, denial, lost post-dispatch reply, wrong peer, local dismiss and grant revocation')
 test(a,'linux','revoke','update','refused 0',0)
 assert do(a,'receive linux ok')=='refused 0'
 assert do(a,'pair '+y+' read')=='paired'
 test(a,'linux','ok','launch','refused 0',0)
 assert 1<int(do(a,'audit'))<=32
 a.kill();a.wait();a=start()
 assert line(a) not in (x,y)
 assert do(a,'receive linux ok')=='refused 0'
 print('PASS mutual roles, fresh identity after restart, grants, revocation, audit')
finally:
 for p in [a,b]:p.kill();p.wait()
