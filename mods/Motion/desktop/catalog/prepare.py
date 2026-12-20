from pathlib import Path
src=Path('cliplist.tsv.ready').read_text(encoding="utf8").splitlines(True)
top={'9:54:0':'Gauč • sledování televize','9:75:2':'Postel • sezení','46:35:0':'Lehátko • odpočinek','159:156:16':'Auto • nastoupení','154:84:0':'Člun • nastoupení','9:4:0':'Židle • odpočinek'}
for name in ('hc_sit','hc_rise'):
 if any(line.startswith("vise:"+name+"\t") for line in src):continue
 src.append(f'vise:{name}\tVISE / Blender / hc_motion85\t{name}\t3.600\t109\t8\tVISE / Blender\n')
rows={s.split('\t',1)[0]:s for s in src}
assert len(rows)==len(src)==294838
with open('cliplist.tsv','w',encoding='utf8',newline='') as f:
 for id,label in top.items():
  values=rows.pop(id).split('\t');values[2]=label+' • '+values[2];f.write('\t'.join(values))
 f.writelines(rows.values())
s=Path('models.tsv.ready').read_text(encoding='utf8').replace('Wardrobe / vlastní kombinace oblečení','Herní sada • přibližné barvy a účes')
Path('models.tsv').write_text(s,encoding='utf8')
