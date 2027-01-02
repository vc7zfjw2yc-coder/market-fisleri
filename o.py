import json,re,collections,gzip
n=0;c=collections.Counter();out=[];kay=collections.Counter()
for l in open('p.jsonl'):
    f=json.loads(l);p=f['properties'];x=f['geometry']['coordinates'];n+=1
    ad=(p.get('names') or {}).get('primary') or '';a=(p.get('addresses') or [{}])[0] or {}
    cf=p.get('confidence') or 0;c[round(cf,1)]+=1;kay[(p.get('sources') or [{}])[0].get('dataset')]+=1
    out.append((ad,a.get('freeform') or '',a.get('locality') or '',round(x[1],5),round(x[0],5),round(cf,2)))
    if re.search(r'mini\s?city',ad,re.I):print('MC',ad,'|',a.get('freeform'),'|',a.get('locality'),x[1],x[0],cf,p.get('operating_status'))
print('toplam',n,sorted(c.items()),kay)
for e in (0,.5,.7):
    s='\n'.join('\t'.join(map(str,o[:5])) for o in out if o[5]>=e);print('esik',e,s.count('\n')+1,len(s),'gz',len(gzip.compress(s.encode(),9)))
