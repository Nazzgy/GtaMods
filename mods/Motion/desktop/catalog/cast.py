from pathlib import Path
import json,re,sys
def h(s):
 a=0
 for b in s.lower().encode():
  a=((a+b)*1025)&0xffffffff
  a^=a>>6
 a=a*9&0xffffffff
 return '%08x'%(((a^(a>>11))*32769)&0xffffffff)
peds={}
import subprocess
if len(sys.argv)<3:
 raise SystemExit("Pass characters.json and peds.txt, optionally followed by sixng.exe")
for line in Path(sys.argv[2]).read_text(encoding="utf-8-sig").splitlines():
 if not line or line.startswith('#'):continue
 a=line.split('|')
 if len(a)<2:continue
 n=a[1].lower()
 if not re.fullmatch('[a-z0-9_]+',n):continue
 label=next((x[5:] for x in a if x.startswith('name=')),None)
 peds[h(n)]=(n,a[0],label)
d=json.loads(Path(sys.argv[1]).read_text(encoding="utf-8-sig"))
rows={}
def add(key,target,count,category):
 n,g,label=peds.get(key,(target,category,None))
 title=label or re.sub('^(cs_|player_)','',n).replace('_',' ').title()
 if n=='cs_vicki':title='Viki · Vicki'
 rows[n]=(n,target,'Neznámé ID' if n.startswith('ped_0x') else g,title,str(max(1,count)),category)
for x in d['models']:add(x['hash'],x['name'],x['outfits'],'Other characters')
for x in d['characters']:
 if x['name'] not in rows:add(h(x['name']),x['name'],1,'Other characters')
for key,(n,g,label) in peds.items():
 if n not in rows: add(key,n,1,'Other characters')

folder=Path('LooksHD')
folder.mkdir(exist_ok=True)
result=[]
for row in rows.values():
 name=row[1]
 if not re.fullmatch('[a-zA-Z0-9_]{1,120}',name):
  raise ValueError('Invalid model identifier')
 path=folder/(name+'.json')
 if not path.exists() and len(sys.argv)==4:
  query=subprocess.run([sys.argv[3],'--quiet','ped-look',name],capture_output=True,timeout=90)
  if query.returncode==0:
   data=json.loads(query.stdout)
   if data.get('look') and data['look'].get('model')==name:
    path.write_text(json.dumps({'look':data['look']}),encoding='utf8')
 look=json.loads(path.read_bytes())['look'] if path.is_file() else {}
 outfits=look.get('outfits',[])
 ready=look.get('model')==name and outfits and all(x.get('parts') for x in outfits)
 result.append((*row[:4],str(len(outfits) if ready else 0),'Local' if ready else 'Index',' '.join((outfits[0].get('label') or '').split()) if ready else ''))
result.sort(key=lambda x:(x[5]!='Local',x[3].casefold(),x[0]))
print(len(result),'entries,',sum(x[5]=='Local' for x in result),'previews')
Path('cast.tsv').write_text(''.join('\t'.join(x)+'\n' for x in result),encoding='utf8')
