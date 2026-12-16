import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import {test} from 'node:test';
import vm from 'node:vm';

const html = await readFile(new URL('../app/web/naver-map.html', import.meta.url), 'utf8');
const script = new vm.Script(html.match(/<script>([^]*?)<\/script>/)[1]);

function render(points) {
  const status = {}, markers = [];
  let loader, timeout;
  const window = {naver:{maps:{
    Map: class {fitBounds() {status.fit=true;}},
    LatLng: class {constructor(lat,lon){this.lat=lat;this.lon=lon;}},
    LatLngBounds: class {extend(){}},
    Point: class {},
    Marker: class {constructor(options){markers.push(options);}},
  }}};
  script.runInNewContext({
    location:{hash:'#'+encodeURIComponent(JSON.stringify({key:'demo',points}))},
    document:{getElementById:()=>status, createElement:()=>({}), head:{appendChild(s){loader=s;}}},
    window, setTimeout(fn){timeout=fn;}, clearTimeout(){},
  });
  return {status,loader,markers,timeout,window};
}

test('map skips missing coordinates without renumbering or sending coordinates to SDK URL',()=>{
  const {loader,markers,status,window}=render([[37,127],null,[36,128]]);
  assert.equal(loader.src,'https://oapi.map.naver.com/openapi/v3/maps.js?ncpKeyId=demo');
  loader.onload();
  assert.equal(status.hidden,true);
  assert.equal(status.fit,true);
  assert.equal(markers.length,2);
  assert.equal(markers[0].position.lat,37);
  assert.equal(markers[0].position.lon,127);
  assert.match(markers[1].icon.content,/>3</);
  window.navermap_authFailure();
  assert.equal(status.hidden,false);
});
test('map rejects invalid coordinates before loading and keeps failure message on late load',()=>{
  for(const points of [[],[null],[[127,37]],Array(6).fill([37,127])]){
    assert.equal(render(points).loader,undefined);
  }
  const {timeout,loader,status,markers}=render([[37,127]]);
  timeout();
  loader.onload();
  assert.equal(markers.length,0);
  assert.match(status.textContent,/목록/);
});
