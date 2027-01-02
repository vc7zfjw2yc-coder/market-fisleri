# Ankara yer listesi: Overture Maps "places" (CDLA-Permissive-2.0). ad, adres, ilçe, enlem, boylam; sıkıştırılmış (ham deflate)
import json,zlib,re
t=lambda s:re.sub(r'\s+',' ',s or '').strip()
L=set()
for l in open('p.jsonl'):
    f=json.loads(l);p=f['properties'];x=f['geometry']['coordinates'];ad=t((p.get('names') or {}).get('primary'));a=(p.get('addresses') or [{}])[0] or {}
    if (p.get('confidence') or 0)<.5 or len(ad)<2 or len(ad)>70 or p.get('operating_status') in('permanently_closed','closed'):continue
    L.add((ad,t(a.get('freeform'))[:70],t(a.get('locality'))[:30],f'{x[1]:.5f}',f'{x[0]:.5f}'))
b='\n'.join('\t'.join(r) for r in sorted(L)).encode();c=zlib.compressobj(9,zlib.DEFLATED,-15);z=c.compress(b)+c.flush();open('yerler.bin','wb').write(z);print(len(L),len(b),len(z))
