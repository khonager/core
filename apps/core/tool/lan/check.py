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
