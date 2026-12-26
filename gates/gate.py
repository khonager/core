#!/usr/bin/env python3
"""Exercise both android hosts on ONE dedicated, empty AOSP emulator. Never clear app data."""
import argparse
import base64
import queue
import threading
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import time
import xml.etree.ElementTree as ET

PACKAGE='dev.musicrumble'
CERT='5a06bab2673d3b262ee5d9e3eaf7d8c37ed083f03fc0cad18559e4d9b3c11b9e'
OLD='62ddf57787d3fee5772c7826266760aa3991bf4eeae1699b0e68a33b394630ea'
NEW='3f6659b802033757d1b743ff0bca21ad83668d998fd3335c7cd29519c44e576d'
AUDIO=('Ember.flac','Frost.mp3','Moss.wav','Quartz.mp3','Slate.wav')
TEXT=('Original.lrc','Translation.lrc')
HERE=Path(__file__).resolve().parent
DL='/sdcard/Download/'
DUMP='/sdcard/rumble-ui.xml'


def check(condition, message):
    if not condition:
        raise AssertionError(message)


def command(*args, timeout=90, binary=False):
    attempt=subprocess.run([str(v) for v in args], stdout=subprocess.PIPE,
                           stderr=subprocess.PIPE, timeout=timeout)
    check(attempt.returncode == 0, f'{Path(args[0]).name} exited {attempt.returncode}')
    return attempt.stdout if binary else attempt.stdout.decode('utf-8','replace').strip()


def identity(apk, tools, version, digest, rebuilt):
    sha=hashlib.sha256(apk.read_bytes()).hexdigest()
    if not rebuilt:
        check(sha == digest, 'Frozen APK checksum mismatch')
    info=command(tools/'aapt2','dump','badging',apk)
    check(f"package: name='{PACKAGE}' versionCode='{version}'" in info, 'Package mismatch')
    forbidden=('INTERNET','READ_EXTERNAL_STORAGE','WRITE_EXTERNAL_STORAGE','MANAGE_EXTERNAL_STORAGE','READ_MEDIA_AUDIO')
    check(all('android.permission.'+key not in info for key in forbidden), 'Unexpected network or storage permission')
    certs=command(tools/'apksigner','verify','--print-certs',apk)
    signer=re.findall(r'^Signer #\d+ certificate SHA-256 digest: ([a-f0-9]{64})$',certs,re.M)
    check(len(signer) == 1, 'Expected one APK signer')
    if not rebuilt:
        check(signer[0] == CERT, 'Signer changed')
    else:
        check(signer[0] != CERT, 'CI tests need a separate disposable signer')
    return sha,signer[0]


class Device:
    def __init__(self,serial,fixtures,out):
        check(re.fullmatch(r'emulator-\d+',serial),'Use an isolated emulator serial')
        self.serial=serial
        self.fixtures=fixtures
        self.out=out
        self.staged=set()
        self.report={'completed':[], 'releaseGate':False}

    def adb(self, *args, timeout=90, binary=False):
        return command('adb','-s',self.serial,*args,timeout=timeout,binary=binary)

    def shell(self, *args):
        return self.adb('shell',*args)

    def mark(self, step):
        self.report['completed'].append(step)
        self.record()
        print('PASS',step,flush=True)

    def record(self):
        (self.out/'gate.json').write_text(json.dumps(self.report,indent=2)+'\n')

    def preflight(self):
        check(self.shell('getprop','ro.kernel.qemu')=='1' or
              self.shell('getprop','ro.boot.qemu')=='1','Physical devices are excluded')
        check(self.shell('getprop','sys.boot_completed')=='1','Emulator still booting')
        check('x86_64' in self.shell('getprop','ro.product.cpu.abilist'),'Need x86_64 Android')
        check('package:'+PACKAGE not in self.shell('pm','list','packages',PACKAGE),
              'Use a clean AVD. Existing data will not be removed')
        self.shell('mkdir','-p',DL)
        check(not self.shell('ls','-A',DL),'Use a clean Downloads directory')
        check(not self.shell('pm','list','packages','-3'),'Use a fresh unpersonalized AOSP AVD')
        self.w,self.h=map(int,re.findall(r'(\d+)x(\d+)',self.shell('wm','size'))[-1])
        check(self.h>self.w,'Use portrait orientation')
        self.shell('input','keyevent','224')
        self.shell('wm','dismiss-keyguard')
        for flag in ('window_animation_scale','transition_animation_scale','animator_duration_scale'):
            self.shell('settings','put','global',flag,'0')
        self.shell('settings','put','system','screen_off_timeout','1800000')
        self.report['api']=self.shell('getprop','ro.build.version.sdk')
        self.report['resolution']=[self.w,self.h]
        self.mark('clean AOSP emulator')

    def launch(self):
        msg=self.shell('am','start','-W','-a','android.intent.action.MAIN',
                       '-c','android.intent.category.LAUNCHER','-n',PACKAGE+'/.MainActivity')
        check('Error:' not in msg and 'Status: ok' in msg,'Launcher failed')
        time.sleep(1.4)

    def reopen(self):
        self.shell('am','force-stop',PACKAGE)
        self.launch()

    def install(self,apk,version):
        msg=self.adb('install',*(['-r'] if version==3 else []),apk,timeout=200)
        check('Success' in msg,'APK install failed')
        info=self.shell('dumpsys','package',PACKAGE)
        check(f'versionCode={version} ' in info,'Installed version mismatch')
        uid=re.search(r'userId=(\d+)',info)
        check(uid,'Missing app UID')
        if version==2:
            self.uid=uid.group(1)
        else:
            check(self.uid==uid.group(1),'App UID changed during upgrade')
        self.launch()

    def stage(self, name):
        check(name in AUDIO+TEXT+('Silver.wav',),'Unexpected file name')
        if name in self.staged:
            return
        src=self.fixtures/name
        check(src.is_file(), 'Missing test fixture '+name)
        self.adb('push',src,DL+name)
        self.shell('am','broadcast','-a','android.intent.action.MEDIA_SCANNER_SCAN_FILE',
                   '-d','file://'+DL+name)
        self.staged.add(name)

    def stageExtra(self):
        for name in TEXT+('Silver.wav',):
            self.stage(name)

    @staticmethod
    def label(node):
        return (node.get('text','') or node.get('content-desc','')).strip()

    @staticmethod
    def bounds(node):
        return tuple(map(int,re.findall(r'-?\d+',node.get('bounds',''))))

    def point(self,node):
        x,y,u,v=self.bounds(node)
        return ((x+u)//2,(y+v)//2)

    def snap(self,name):
        check(re.fullmatch(r'[a-zA-Z0-9_-]+',name),'Invalid capture name')
        pixels=self.adb('exec-out','screencap','-p',binary=True)
        check(pixels.startswith(b'\x89PNG\r\n\x1a\n'),'Screenshot failed')
        (self.out/(name+'.png')).write_bytes(pixels)

    def observe(self, apk):
        check(self.adb('install','-t',apk).find('Success')>=0,'UI test probe install failed')
        self.frames=queue.Queue(1)
        self.reader=subprocess.Popen(['adb','-s',self.serial,'shell','am','instrument','-r','-w','qa.rumble/.Observe'],
                                     stdout=subprocess.PIPE,stderr=subprocess.DEVNULL)
        def read():
            for line in self.reader.stdout:
                if not line.startswith(b'INSTRUMENTATION_STATUS: screen='):
                    continue
                try:
                    rows=json.loads(base64.b64decode(line.split(b'=',1)[1]))
                except (ValueError,TypeError):
                    continue
                try:
                    self.frames.get_nowait()
                except queue.Empty:
                    pass
                self.frames.put(rows)
        threading.Thread(target=read,daemon=True).start()
        self.screen()
        self.mark('test-only UI observer active')

    def screen(self):
        if hasattr(self,'frames'):
            # Always wait for a frame after the last action.
            until=time.monotonic()+12
            try:
                self.frames.get_nowait()
            except queue.Empty:
                pass
            while time.monotonic()<until and self.reader.poll() is None:
                try:
                    rows=self.frames.get(timeout=2)
                except queue.Empty:
                    continue
                if rows:
                    self.last=rows
                    return rows
            raise AssertionError('No live accessibility tree from UI test probe')
        return self.staticScreen()

    def staticScreen(self):
        for _ in range(3):
            try:
                msg=self.adb('shell','uiautomator','dump',DUMP,timeout=24)
                if 'dumped' not in msg.lower():
                    time.sleep(.6)
                    continue
                page=ET.fromstring(self.adb('exec-out','cat',DUMP,binary=True))
                nodes=[]
                for el in page.iter('node'):
                    rect=self.bounds(el)
                    if len(rect)==4 and rect[2]>rect[0] and rect[3]>rect[1]:
                        nodes.append(el)
                if nodes:
                    self.last=nodes
                    return nodes
            except (ET.ParseError,subprocess.TimeoutExpired,AssertionError):
                time.sleep(.7)
        raise AssertionError('Android UI hierarchy unavailable')

    def nodes(self,regex):
        p=re.compile(regex,re.I)
        return [n for n in self.screen() if p.search(self.label(n))]

    def wait(self,regex,timeout=40):
        until=time.monotonic()+timeout
        while True:
            nodes=self.nodes(regex)
            if nodes:
                return nodes[0]
            if time.monotonic()>until:
                raise AssertionError('Missing visible control '+regex)
            time.sleep(.5)

    def raw(self,x,y):
        self.shell('input','tap',int(x),int(y))
        time.sleep(.55)

    def xy(self,x720,y1560):
        self.raw(x720*self.w/720,y1560*self.h/1560)

    def touch(self,node):
        self.raw(*self.point(node))

    def tap(self,regex,timeout=40):
        self.touch(self.wait(regex,timeout))

    def back(self):
        self.shell('input','keyevent','4')
        time.sleep(.65)

    def text(self,value):
        check(re.fullmatch(r'[A-Za-z0-9]+',value),'Unsupported test string')
        self.shell('input','text',value)

    def scroll(self,regex,timeout=25):
        until=time.monotonic()+timeout
        while True:
            nodes=self.nodes(regex)
            if nodes:
                return nodes[0]
            if time.monotonic()>until:
                raise AssertionError('Missing after scrolling '+regex)
            self.shell('input','swipe',self.w//2,int(self.h*.73),
                       self.w//2,int(self.h*.29),450)
            time.sleep(.7)

    def documents(self,target):
        # Some releases start in Recents without indexing adb-pushed files.
        until=time.monotonic()+40
        while True:
            page=self.screen()
            if any(n.get('package','').endswith('documentsui') for n in page):
                break
            if time.monotonic()>until:
                raise AssertionError('Document picker did not open')
            time.sleep(.7)
        if not any(self.label(n).lower()=='downloads' for n in page):
            buttons=[n for n in page if re.search(r'(show roots|open navigation|navigate up|open drawer|show navigation)',self.label(n),re.I)]
            if buttons:
                self.touch(buttons[0])
            else:
                self.xy(54,103)
            self.tap(r'^Downloads$')
        page=self.screen()
        # Prefer list view to fit all five files without scrolling while selecting.
        for n in page:
            if re.search(r'(list view|view as list|switch to list)',self.label(n),re.I):
                self.touch(n)
                break

    @staticmethod
    def filepattern(filename):
        stem,ext=filename.split('.')
        return r'(?<!\w)'+stem+r'(?:\.'+ext+r')?(?!\w)'

    def pickFive(self):
        self.documents(self.filepattern(AUDIO[0]))
        # Select all is safe only inside this freshly checked synthetic Downloads
        # folder on the private AVD. Verify the folder and the five visible rows.
        check(set(self.shell('ls','-A',DL).splitlines())==set(AUDIO),'Unexpected files in test Downloads')
        def find(page,pattern):
            return next((n for n in page if re.fullmatch(pattern,self.label(n),re.I)),None)
        def row(page,name):
            return find(page,self.filepattern(name))
        until=time.monotonic()+12
        while True:
            page=self.screen()
            if all(row(page,k) is not None for k in AUDIO) or time.monotonic()>=until:
                break
        check(find(page,'Downloads') is not None and all(row(page,k) is not None for k in AUDIO),
              'Expected five visible test files in Downloads')
        def menu(page):
            more=find(page,'More options')
            if more is None:
                return False
            self.touch(more)
            command=find(self.screen(),'Select all')
            if command is None:
                self.back()
                return False
            self.touch(command)
            return True
        def confirm(page):
            # Different picker versions use text, resource id or description.
            button=find(page,r'(Open|Select|Done)(\s*\(?\d+\)?)?')
            if button is None:
                button=next((n for n in page if n.get('resource-id','').split('/')[-1]
                             in ('action_menu_select','action_menu_open','button_open','button_select')),None)
            return button
        if not menu(page):
            first=next(n for n in page if any(n is row(page,k) for k in AUDIO))
            x,y=self.point(first)
            self.shell('input','swipe',x,y,x,y,800)
            time.sleep(.7)
            page=self.screen()
            if not menu(page):
                for name in AUDIO:
                    n=row(page,name)
                    check(n is not None,'File missing in multi-select')
                    if self.label(n)!=self.label(first):
                        self.touch(n)
        page=self.screen()
        button=confirm(page)
        if button is None:
            # API 30 has a checkbox area to the left of each file title.
            for name in AUDIO:
                n=row(page,name)
                check(n is not None,'File no longer in the picker')
                self.raw(self.w//12,self.point(n)[1])
            page=self.screen()
            button=confirm(page)
        check(button is not None,'Missing document picker confirmation after selecting five files')
        self.touch(button)

    def pickOne(self,name):
        self.stage(name)
        regex=self.filepattern(name)
        self.documents(regex)
        # Filter preview descriptions and wait for the list to settle before
        # pressing the body of a row. The leftmost icon toggles selection.
        exact='^'+regex+'$'
        self.scroll(exact,45)
        for attempt in range(2):
            time.sleep(.5)
            page=self.screen()
            if not any(n.get('package','').endswith('documentsui') for n in page):
                return
            buttons=[n for n in page if re.fullmatch(r'(Open|Select|Done)(\s*\(?1\)?)?',self.label(n),re.I)]
            if buttons:
                self.touch(buttons[0])
                continue
            node=next((n for n in page if re.fullmatch(regex,self.label(n),re.I)),None)
            check(node is not None and node.get('enabled')=='true','Fixture is not selectable')
            x,y=self.point(node)
            print('Picker:',name,self.bounds(node),attempt,flush=True)
            self.raw(self.w//2 if attempt==0 else x,y)
        # AOSP DocumentsUI can ignore a synthetic pointer without a tool type.
        # Move only the picker focus and activate the exact expected row with
        # Enter. Accessibility includes the entire row and the preview icon.
        for i in range(25):
            page=self.screen()
            if not any(n.get('package','').endswith('documentsui') for n in page):
                return
            focus=next((n for n in page if n.get('focused')=='true'),None)
            target=next((n for n in page if re.fullmatch(regex,self.label(n),re.I)),None)
            key='KEYCODE_TAB'
            if focus is not None and target is not None:
                l,t,r,b=self.bounds(focus)
                x,y=self.point(target)
                if r-l>self.w*.6 and b-t<self.h*.18:
                    if t<=y<=b and l<=x<=r:
                        key='KEYCODE_ENTER'
                    else:
                        key='KEYCODE_DPAD_DOWN' if y>b else 'KEYCODE_DPAD_UP'
                if i<4 or key=='KEYCODE_ENTER':
                    print('Picker navigation',key,(l,t,r,b))
            self.shell('input','keyevent',key)
            time.sleep(.5 if key=='KEYCODE_ENTER' else .18)
        check(not any(n.get('package','').endswith('documentsui') for n in self.screen()),'Single-file selection did not close')

    def verifyExport(self):
        self.documents(r'(?!)')
        self.tap(r'^Save$')
        until=time.monotonic()+30
        while True:
            names=self.shell('ls',DL).splitlines()
            output=[n for n in names if re.fullmatch(r'music-rumble(?:\.json){1,2}',n)]
            if len(output)==1:
                data=self.adb('exec-out','cat',DL+output[0],binary=True)
                if data.endswith(b'}') or data.endswith(b'}\n'):
                    break
            if time.monotonic()>until:
                raise AssertionError('Missing exported JSON in Downloads')
            time.sleep(.8)
        val=json.loads(data)
        check(len(val['trials'])==1 and val['planned']==25 and val['set']=='local',
              'Unexpected benchmark metadata')
        check(val['comfort']==self.report['strength'],'Calibration missing from export')
        check(not re.search(rb'content://|Ember|Moss|Frost|Slate|Quartz|Silver|Signals',data),
              'Unexpected media identifiers in JSON')
        scratch=self.out/'synthetic-result.json'
        try:
            scratch.write_bytes(data)
            command(sys.executable,HERE/'check_export.py',scratch)
        finally:
            scratch.unlink(missing_ok=True)
        self.report['exportChecked']=True
        return val

    def grants(self):
        # Compare Android's actual grants for this UID after force-stop, including
        # numeric DocumentsUI identifiers. Never print the document URIs.
        text=self.shell('dumpsys','activity','permissions')
        matches=re.split(r'(?m)^\s*\*\s*UID\s+(\d+)\s+holds:\s*$',text)
        grants=set()
        for uid,body in zip(matches[1::2],matches[2::2]):
            if uid!=str(self.uid):
                continue
            for entry in body.split('UriPermission{')[1:]:
                uri=re.search(r'content://[^\s}]+',entry)
                target=re.search(r'\btargetPkg=([^\s]+)',entry)
                persisted=re.search(r'\bpersisted=0x([a-fA-F0-9]+)',entry)
                if uri and (not target or target[1]==PACKAGE) and (not persisted or int(persisted[1],16)&1):
                    grants.add(uri[0])
        return grants

def run():
    parser=argparse.ArgumentParser()
    parser.add_argument('--serial',required=True)
    for op in ['old','new','tools','fixtures','out']:
        parser.add_argument('--'+op,type=Path,required=True)
    parser.add_argument('--test-signed',action='store_true',
                        help='Verify a pair of temporary CI builds, never set releaseGate')
    args=parser.parse_args()
    old=identity(args.old,args.tools,2,OLD,args.test_signed)
    new=identity(args.new,args.tools,3,NEW,args.test_signed)
    check(old[1]==new[1],'Both Android packages must be signed by the same key')
    from seed import seed
    from check_player import check_player
    from check_game import check_game
    args.out.mkdir(parents=True,exist_ok=False)
    d=Device(args.serial,args.fixtures,args.out)
    d.report.update({'frozen':not args.test_signed,'fromSha256':old[0],'toSha256':new[0]})
    d.mark('verified APK pair and certificate continuity')
    started=False
    try:
        d.preflight()
        if args.test_signed:
            d.observe(args.old.with_name('observer.apk'))
        for item in AUDIO:
            d.stage(item)
        d.install(args.old,2)
        started=True
        profile=seed(d)
        d.report['strength']=profile['strength']
        check(profile['strength']!=55,'Need a nondefault calibration value')
        d.mark('0.2 five audio imports, playlist, local lab and persistent strength')
        d.shell('am','force-stop',PACKAGE)
        before=d.grants()
        d.install(args.new,3)
        d.shell('am','force-stop',PACKAGE)
        after=d.grants()
        d.report['observableGrants']=[len(before),len(after)]
        grant_ok=before==after and len(before)==5
        if grant_ok:
            d.mark('same five document grants retained after force-stop and upgrade')
        d.mark('0.2 to 0.3 update, same UID, launcher opened')
        d.reopen()
        player_error=None
        try:
            check_player(d)
            d.mark('Flutter library, playlist, queue, lyrics, seek and media controls')
        except AssertionError as err:
            player_error=err
            print('Player check failed:',str(err)[:120])
            if args.test_signed:
                print('Last player controls:',[d.label(n)[:62] for n in d.last if n.get('package')==PACKAGE and d.label(n)][:32])
            # Exercise the independent game checks too. The job must still fail.
            for i in range(3):
                if not any(n.get('package','').endswith('documentsui') for n in d.screen()):
                    break
                d.back()
            d.reopen()
        scored=check_game(d,profile)
        if player_error is not None:
            raise player_error
        check(grant_ok,'Expected the same five Android document grants after upgrade')
        if not scored:
            d.report['blocked']='Android reports no vibration service on this emulator'
            d.mark('unsupported actuator fallback, scoring withheld')
            return 3
        check(d.report.get('exportChecked'),'Scored trial did not export')
        d.mark('verified touch-only round, explicit sound reveal, export arithmetic')
        d.report['releaseGate']=not args.test_signed
        d.record()
        return 0
    except Exception as err:
        if started:
            try:
                d.snap('stopped')
            except Exception:
                pass
        # Only synthetic labels from the disposable UI. No media paths, dumps or captures leave the runner.
        if args.test_signed:
            labels=[d.label(n) for n in getattr(d,'last',[]) if
                    n.get('package','') in (PACKAGE,'com.android.documentsui','com.google.android.documentsui','android')]
            print('Last controls:', [v[:72] for v in labels if v and '://' not in v][:48])
            print('Button positions:',[(n.get('resource-id','').split('/')[-1],n.get('bounds')) for n in getattr(d,'last',[]) if n.get('clickable')=='true'][:22])
        d.report['blocked']=type(err).__name__
        d.record()
        raise

if __name__=='__main__':
    sys.exit(run())
