for q in "Miniciyt natoyolu" "Minicity natoyolu" "Minicity" "Natoyolu Caddesi 238"; do echo "== PHOTON $q"; curl -s -G https://photon.komoot.io/api/ --data-urlencode "q=$q" -d limit=15 -d bbox=25.5,35.7,45,42.3 -d lat=39.925 -d lon=32.925 | python3 -c "
import json,sys
for f in json.load(sys.stdin)['features']:p=f['properties'];print('  ',p.get('name'),'|',p.get('street'),p.get('housenumber'),p.get('district'),p.get('city'),f['geometry']['coordinates'])"
echo "== NOMINATIM $q"; curl -s -A "Araclarim-deneme/1.0" -G https://nominatim.openstreetmap.org/search --data-urlencode "q=$q" -d format=jsonv2 -d limit=8 -d countrycodes=tr | python3 -c "
import json,sys
for f in json.load(sys.stdin):print('  ',f['name'],'|',f['display_name'][:110],f['lat'],f['lon'])"; sleep 1.5; done
