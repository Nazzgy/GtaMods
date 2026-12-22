from pathlib import Path
first=['levels.rpf:'+x for x in ['1449:2','1940:1','483:18','1602:4','21:14','955:204']]
rows={}
for fn in ['levels','packs','data','anim']:
 for line in open(fn+'.rpf.tsv',encoding='utf8'):
  i,_,path,name,_=line.rstrip('\n').split('\t')
  if not name.lower().endswith(('.#dd','.#dr','.#ft')):continue
  name=name[:-4]
  if name.startswith('entries/'):name=name[8:]
  category='Postavy' if 'metaped' in path else 'Lodě' if 'vehicles_boat' in path else 'Auta' if '/vehicles/' in path else 'Nábytek' if '/furniture/' in path else 'Modely'
  if i=='levels.rpf:955:204':name='Dinghy • boat'
  rows[i]=f'{i}\t{category}\t{name}\t{path}\n'
with open('models.tsv','w',encoding='utf8',newline='') as f:
 f.write('mandy\tPostavy\tMandy • cs_mandy\tWardrobe / vlastní kombinace oblečení\nvicki\tPostavy\tViki • cs_vicki\tWardrobe / vlastní kombinace oblečení\n')
 for k in first:f.write(rows.pop(k))
 for k in sorted(rows,key=lambda x:rows[x].split('\t')[2].lower()):f.write(rows[k])
print(len(rows)+8)
