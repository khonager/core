# Instrument only the disposable client. The peer under test stays unchanged.
from pathlib import Path
import tempfile,subprocess,sys
exec(Path('tool/lan/check.py').read_text().split('a=start()')[0])
with tempfile.TemporaryDirectory(dir='.') as temp:
 d=Path(temp)
 src=Path('lib/platform/catalog_link.dart').read_text()
 marker='await _write(_socket!, [raw, base64.encode(sig.bytes)]);'
 assert marker in src
 src=src.replace('class Link {','class Link { static List? previous; static int index=0;').replace(marker,"""
 var f=[raw,base64.encode(sig.bytes)];
 if(stage=='request'){
   index++;
   if(index==1)previous=f;
   if(index==2)f=previous!.cast<String>();
   if(index==3)f=[raw,base64.encode(List<int>.filled(64,0))];
   if(index==4){_socket!.add([255,255]);await _socket!.flush();return;}
 }
 await _write(_socket!,f);
 """)
 (d/'testwire.dart').write_text(src)
 # Keep the trusted transport part with the isolated copy of its parent library.
 (d/'trusted_protocol.dart').write_text(
     Path('lib/platform/trusted_protocol.dart').read_text().replace(
         "part of 'catalog_link.dart';", "part of 'testwire.dart';"))
 (d/'sender.dart').write_text(Path('tool/lan/node.dart').read_text().replace('package:core_app/platform/catalog_link.dart','testwire.dart'))
 subprocess.run(['dart','compile','exe',str(d/'sender.dart'),'-o',str(d/'sender')],check=True)
 a=start();b=subprocess.Popen([str(d/'sender')],stdin=subprocess.PIPE,stdout=subprocess.PIPE,text=True)
 try:
  x=line(a);y=line(b)
  assert do(a,'pair '+y+' all')==do(b,'pair '+x+' all')=='paired'
  test(a,'linux','ok','update','queued 0',1)
  for n in ['replay','broken signature','oversized frame']:
   print(n,flush=True)
   test(a,'linux','ok','update','refused 0',0)
  assert do(a,'pair '+x[::-1]+' all')=='refused 0'
  assert do(a,'pair '+x+' all')=='refused 0'
  print('PASS replay, signature and size')
 finally:
  for p in (a,b):p.kill();p.wait()
