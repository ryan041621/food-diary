import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import {test} from 'node:test';
import vm from 'node:vm';

const html = await readFile(new URL('../app/web/naver-map.html', import.meta.url), 'utf8');
const script = new vm.Script(html.match(/<script>([^]*?)<\/script>/)[1]);

function render(points, selectable = false, picker = false, reference = false, names) {
  const status = {}, markers = [];
  let loader, timeout;
  const events = {};
  const messages = [];
  status.addEventListener = (name, fn) => {events[name]=fn;};
  const window = {parent:{postMessage:(...args)=>messages.push(args)},addEventListener(){},naver:{maps:{
    Event:{addListener(map,name,fn){events[name]=fn;}},
    Map: class {
      constructor(id, options){status.zoom=options.zoom;}
      getZoom(){return status.zoom;}
      setZoom(z){status.zoom=z;}
      setCenter(point){status.center=point;}
      fitBounds() {status.fit=true;}},
    LatLng: class {constructor(lat,lon){this.lat=lat;this.lon=lon;}},
    LatLngBounds: class {extend(){}},
    Point: class {},
    Marker: class {constructor(options){this.options=options;markers.push(options);} setPosition(p){this.options.position=p;} setMap(map){this.options.map=map;}},
  }}};
  script.runInNewContext({
    URL, location:{href:'https://app.example/naver-map.html',hash:'#'+encodeURIComponent(JSON.stringify({key:'demo',points,selectable,picker,reference,names}))},
    document:{getElementById:()=>status, createElement:()=>({}), head:{appendChild(s){loader=s;}}},
    requestAnimationFrame(fn){events.frame=fn;return 1;}, window, setTimeout(fn){timeout=fn;}, clearTimeout(){},
  });
  return {status,loader,markers,timeout,window,events,messages};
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

function layout(points,width=320,height=300) {
  const elements=points.map(([x,y])=>({
    querySelector:()=>null,
    getBoundingClientRect:()=>({left:x-15,top:y-15}),
    classList:{toggle(name,value){this.linked=value;}},
    style:{setProperty(key,value){this[key]=parseFloat(value);}},
  }));
  const context=vm.createContext({innerWidth:width,innerHeight:height,
    document:{querySelectorAll:()=>elements,getElementById:()=>({})},
    window:{},setTimeout(){},location:{hash:''}});
  script.runInContext(context);
  context.layoutPins();
  return elements.map((el,i)=>[points[i][0]+el.style['--dx'],points[i][1]+el.style['--dy']]);
}

test('overlapping results 2 and 4 separate while the other labels stay fixed',()=>{
  const points=[[145,60],[142,170],[230,40],[154,176],[237,233]];
  const labels=layout(points);
  for(const i of [0,2,4]) assert.deepEqual(labels[i],points[i]);
  for(const i of [1,3]) assert.notDeepEqual(labels[i],points[i]);
  const zoomed=points.map(([x,y])=>[x*4,y*4]);
  assert.deepEqual(layout(zoomed,1280,1200),zoomed);
  const {loader,events}=render([[37,127]]);
  loader.onload();
  for(const event of ['init','idle','zoom_changed','resize']) assert.equal(typeof events[event],'function');
});

test('all five labels fit at identical points and small viewport corners',()=>{
  for(const point of [[130,150],[2,2],[258,298],[2,298],[258,2]]) {
    const labels=layout(Array(5).fill(point),260);
    for(const [i,[x,y]] of labels.entries()) {
      assert.ok(x>=18 && x<=242 && y>=18 && y<=282);
      for(const [u,v] of labels.slice(i+1)) assert.ok(Math.hypot(x-u,y-v)>=35);
    }
  }
});

test('only selectable pins notify the parent with their in-range index',()=>{
  const points=[[37,127],null,[36,128]];
  assert.equal(render(points).events.click,undefined);
  const {loader,events,markers,messages,window}=render(points,true);
  loader.onload();
  assert.match(markers[1].icon.content,/data-index="2"/);
  const click=(index,isTrusted=true)=>events.click({isTrusted,target:{closest:()=>({dataset:{index}})}});
  click('1');
  click('2',false);
  click('5');
  click('2');
  window.navermap_authFailure();
  click('0');
  assert.deepEqual(messages,[['food-pin:2','https://app.example']]);
});

test('picker requires a close view and uses one movable pin, independent of search',()=>{
  assert.equal(render([[37,127]],true,true).loader,undefined);
  assert.equal(render([[37,127],[36,127]],false,true).loader,undefined);
  const {status,loader,events,messages,markers,window}=render([],false,true);
  loader.onload();
  assert.equal(status.zoom,7);
  const tap=(lat,lon)=>events.click({coord:{lat:()=>lat,lng:()=>lon}});
  tap(37,127); tap(37,127); tap(37,127);
  assert.equal(status.zoom,16);
  assert.equal(markers.length,0);
  tap(127,37); tap(NaN,127);
  assert.equal(messages.length,3);
  assert.ok(messages.every(([msg])=>msg==='food-location:clear'));
  tap(37.12345678,127);
  assert.deepEqual(messages.at(-1),['food-location:37.123457,127.000000','https://app.example']);
  tap(37.4,126.91);
  assert.equal(markers.length,1);
  assert.equal(markers[0].position.lng(),126.91);
  assert.equal(messages.at(-1)[0],'food-location:37.400000,126.910000');
  window.navermap_authFailure();
  tap(37,127);
  assert.equal(messages.at(-1)[0],'food-location:clear');
  assert.match(status.textContent,/직접 입력/);
});

test('search reference zooms in but only a fresh map tap can pick a location',()=>{
  assert.equal(render([],false,true,true).loader,undefined);
  assert.equal(render([[37,127]],false,false,true).loader,undefined);
  const {status,loader,markers,events,messages}=render([[37,127]],false,true,true);
  loader.onload();
  assert.equal(status.zoom,18);
  assert.equal(markers.length,1);
  assert.equal(markers[0].clickable,false);
  assert.equal(markers[0].position.lat,37);
  assert.deepEqual(messages,[]);
  events.click({coord:{lat:()=>37.001,lng:()=>127.002}});
  assert.equal(markers[0].map,null);
  assert.equal(markers.length,2);
  assert.deepEqual(messages,[['food-location:37.001000,127.002000','https://app.example']]);
});

test('pin names use escaped text, keep indices and never label reference markers',()=>{
  const result=render([null,[37,127]],true,false,false,['skip','한옥집 & <img src=x>']);
  result.loader.onload();
  const content=result.markers[0].icon.content;
  assert.match(content,/data-index="1"/);
  assert.match(content,/한옥집 &amp; &lt;img src=x&gt;/);
  assert.doesNotMatch(content,/<img|skip/);
  const picker=render([[37,127]],false,true,true,['ignored']);
  picker.loader.onload();
  assert.doesNotMatch(picker.markers[0].icon.content,/ignored/);
});
