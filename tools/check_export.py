"""Validate the schema and arithmetic of a pilot export without loading local files from the app."""
import json
from pathlib import Path
from statistics import median
import sys

if len(sys.argv)!=2: raise SystemExit('Usage: python3 tools/check_export.py path-to-export.json')
file = Path(sys.argv[1])
value=json.loads(file.read_text())
assert set(value)=={'version','set','comfort','planned','chancePct','hits','accuracyPct','medianMs','modes','trials'}
assert value['version']==1 and value['chancePct']==25 and value['planned'] in range(25,51,5)
assert value['set'] in {'local','signals'}
rows=value['trials']
assert 1<=len(rows)<=value['planned']
assert len({(row['target'],row['mode']) for row in rows})==len(rows)
for row in rows:
    assert set(row)=={'mode','target','options','answer','correct','responseMs','plays','interrupted','output'}
    assert row['output'] in {'SIMULATION','Timing only','Amplitude','Frequency'}
    assert len(set(row['options']))==len(row['options'])==4
    assert row['target'] in row['options'] and row['answer'] in row['options']
    assert all(type(i)==int and i in range(value['planned']//5) for i in row['options'])
    assert row['correct']==(row['target']==row['answer'])
    assert row['responseMs']>=0 and row['plays']>=1

def summary(subset,report):
    hits=sum(row['correct'] for row in subset)
    assert report['hits']==hits
    if subset:
        assert report['accuracyPct']==(hits*100+len(subset)//2)//len(subset)
        assert report['medianMs']==int(median(row['responseMs'] for row in subset))
summary(rows,value)
assert {group['mode'] for group in value['modes']}=={'ONSET','BASS','FLUX','CONTOUR','HYBRID'}
assert sum(group['n'] for group in value['modes'])==len(rows)
for group in value['modes']:
    subset=[row for row in rows if row['mode']==group['mode']]
    assert group['n']==len(subset)
    summary(subset,group)
print('Export verified:',len(rows),'rows with anonymous clip numbers and consistent scores.')
