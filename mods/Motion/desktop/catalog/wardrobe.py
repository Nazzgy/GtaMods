from pathlib import Path
import json
def h(s):
 a=0
 for b in s.lower().encode():
  a=((a+b)*1025)&0xffffffff
  a^=a>>6
 a=a*9&0xffffffff
 return ((a^(a>>11))*32769)&0xffffffff

import sys
recipe=Path(sys.argv[1])
def read(name):return json.loads((recipe/'text'/name).read_text(encoding='utf-8-sig'))
keys={'%08X'%h(k):(k[10:-5],v) for k,v in read('outfit_names.json').items()}
pieces=read('r4_text.json')
out=[]
recipes=[]
for line in (recipe/'price/outfits.tsv').read_text(encoding='utf-8-sig').splitlines():
 if not line or line.startswith('#'):continue
 a=line.split('\t')
 recipes.append("\t".join(a[:2]))
 code,name=keys.get(a[4],(a[4],a[0]))
 labels=[]
 for i in a[1].split(','):
  tag='ws_item_'+i.lower()
  labels.append(pieces.get(tag+'_name','Díl '+i)+(' • '+pieces[tag+'_variant'] if tag+'_variant' in pieces else ''))
 out.append((a[0],name,code,' | '.join(labels)))
out.sort(key=lambda r:(not r[2].startswith(('cs_mandy#','cs_vicki#')),r[1]))
print(len(out),out[0][:3],out[4][:3])
assert len(out)==len(set(a[0] for a in out)) and len(out)>2000
Path('wardrobe.tsv').write_text(''.join('\t'.join(line)+'\n' for line in out),encoding='utf8')


Path("outfits.tsv").write_text("\n".join(recipes)+"\n",encoding="utf8")
