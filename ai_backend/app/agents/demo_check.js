const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const path = require('node:path');

class Element {
  constructor() {
    this.children = [];
    this.dataset = {};
    this.style = {setProperty(name, value) { this[name] = value; }};
    this.textContent = '';
    this.html = '';
    this.value = '';
    this.scrollLeft = 0; this.scrollTop = 0; this.scrollHeight = 300;
  }
  append(node) {
    if (node.parent) node.remove();
    this.children.push(node); node.parent = this; node.parentNode = this;
  }
  insertBefore(node, before) {
    if (node.parent) node.remove();
    this.children.splice(before ? this.children.indexOf(before) : this.children.length, 0, node); node.parent = this; node.parentNode = this;
  }
  remove() { this.parent.children = this.parent.children.filter(node => node !== this); }
  scrollIntoView(options) { this.scrolled = options; }
  getBoundingClientRect() { return {left:0, top:0, width:160, height:38}; }
  replaceChildren() { this.children = []; this.html = ''; this.textContent = ''; }
  setAttribute(name, value) { this[name] = value; }
  getAttribute(name) { return this[name]; }
  addEventListener(name, callback) { (this.events ||= {})[name] = callback; }
  get classList() {
    const names = () => (this.className || '').split(' ').filter(Boolean);
    return {toggle: (name, on) => {
      this.className = (on ? [...new Set([...names(), name])] : names().filter(item => item !== name)).join(' ');
    }, add: name => { this.className = [...new Set([...names(), name])].join(' '); },
      remove: name => { this.className = names().filter(item => item !== name).join(' '); }};
  }
  get firstElementChild() { return this.children[0]; }
  set innerHTML(value) {
    this.children = [];
    this.html = value;
    this.nodes = [...value.matchAll(/data-(card|leaf)="(\d+)"/g)].map(match => {
      const node = new Element();
      node.dataset[match[1]] = match[2];
      return node;
    });
  }
  get innerHTML() { return this.html; }
  querySelectorAll(selector) {
    const key = selector.match(/^\[data-(card|leaf)\]$/)?.[1];
    assert.ok(key, 'unsupported selector: ' + selector);
    return (this.nodes || []).filter(node => key in node.dataset);
  }
  insertAdjacentHTML(position, html) { this.innerHTML += html; }
}

const html = fs.readFileSync(path.join(__dirname, 'demo.html'), 'utf8');
const inbox = {last_pass:null, last_error:null, heartbeat_on:false, open:0, groups:[]};
const ready = [
  {run_id:'r-old', job_title:'Data <b>Analyst</b>', applied_at:'2026-11-08T09:00:00Z', state:'ready', receipt:{model_used:false}},
  {run_id:'r-new', job_title:'Junior Analyst', applied_at:'2026-11-08T10:00:00Z', state:'preparing', receipt:null}];
const elements = new Map([...html.matchAll(/\bid="([^"]+)"/g)].map(match => [match[1], new Element()]));
const runs = [
  {id:'run-1', agent:'career_coach', goal:'Sample analyst plan', status:'paused_for_user',
    waiting_for:'reply', started_at:new Date().toISOString()},
  {id:'run-2', agent:'recruitment', goal:'Sample evidence check', status:'completed',
    waiting_for:null, started_at:new Date().toISOString()}
];
const system = {
  interfaces:[
    {id:'job_seeker', title:'Job Seeker', tools:['read_resume'], power:'acts for the user, L0 to L2'},
    {id:'recruiter', title:'Recruiter', tools:['check_evidence'], power:'asks approval, L0 to L3'}
  ],
  tools:{read_resume:{uses:1, last_status:'ok', runs:['run-1']},
    check_evidence:{uses:1, last_status:'retry', runs:['run-2']}},
  runs,
  recent_steps:[{run_id:'run-1', n:1, agent:'career_coach', interface_id:'job_seeker',
    tool:'read_resume', status:'ok', result_summary:'Sample text read', created_at:'2026-11-06T01:00:00Z'},
    {id:'old-activity', run_id:null, agent:'analysis', interface_id:'shared', tool:'language_model',
      status:'ok', result_summary:'profile_extract', created_at:'2026-11-06T00:00:00Z'}]
};
const trail = [
  {id:'a1', flow_id:'analysis-1', flow_kind:'analysis', interface_id:'job_seeker', tool:'read_file', status:'ok', created_at:'2026-11-06T01:00:00Z'},
  {id:'a2', flow_id:'analysis-1', flow_kind:'analysis', interface_id:'job_seeker', tool:'match_job', status:'ok', created_at:'2026-11-06T01:00:01Z'},
  {id:'b1', flow_id:'analysis-2', flow_kind:'analysis', interface_id:'job_seeker', tool:'read_file', status:'ok', created_at:'2026-11-06T01:00:02Z'},
  {id:'b2', flow_id:'analysis-2', flow_kind:'analysis', interface_id:'job_seeker', tool:'match_job', status:'failed', created_at:'2026-11-06T01:00:03Z'}
];
let digest = {items:[{sentence:'A practice pack is ready. <img>', count:2, at:'2026-11-08T10:00:00Z', targets:[]}],
  window:'The last 7 days <img>', from:'2026-11-01T12:00:00Z', to:'2026-11-08', notice:'Older items may have been cleaned up.',
  empty:'Nothing new since your last visit.'};
const requests = [];
const intervals = new Map(), timeouts = new Map(), listeners = new Map();
let timerId = 0, reducedMotion = false, inboxFailure = false;
const flush = () => new Promise(resolve => setImmediate(resolve));
const context = vm.createContext({
  window:{matchMedia:() => ({get matches() { return reducedMotion; }})},
  setInterval(fn, ms) { assert.equal(ms, 1500); intervals.set(++timerId, fn); return timerId; },
  clearInterval(id) { intervals.delete(id); },
  setTimeout(fn, ms) { assert.ok([400, 700, 3000].includes(ms)); timeouts.set(++timerId, fn); return timerId; },
  clearTimeout(id) { timeouts.delete(id); },
  document:{
    hidden:false,
    addEventListener(name, callback) { const previous = listeners.get(name); listeners.set(name, () => { previous?.(); callback(); }); },
    getElementById(id) { assert.ok(elements.has(id), 'missing DOM element: ' + id); return elements.get(id); },
    createElement() { return new Element(); },
    createElementNS() { return new Element(); }
  },
  fetch:async (url, options) => {
    requests.push({url, options});
    let data;
    if (url.includes('/trail')) data = trail.filter(item => !url.includes('?after=') || item.created_at > decodeURIComponent(url.split('?after=')[1]));
    else if (url.endsWith('/digest?viewer=admin')) data = digest;
    else if (url.endsWith('/digest/read?viewer=admin')) { digest.items = []; data = {read_at:'2026-11-08'}; }
    else if (url.endsWith('/patrol/records/not-loaded/review')) {
      assert.equal(options.method, 'POST');
      inbox.groups[0].items[0].reviewed_at = new Date().toISOString();
      inbox.groups[0].open = 0; inbox.open = 0;
      data = {reviewed_at:inbox.groups[0].items[0].reviewed_at};
    }
    else if (url.endsWith('/patrol/inbox')) { if (inboxFailure) throw Error('unavailable'); data = inbox; }
    else if (url.endsWith('/recruitment/ready')) data = ready;
    else if (url.endsWith('/system')) data = system;
    else if (url.includes('/trace/')) data = system.recent_steps.filter(step => step.request_id === url.split('/').pop());
    else if (url === '/testing/logbook') data = [{id:'sample', file_name:'sample-resume.pdf'}];
    else if (url.endsWith('/settings')) data = {coach_on:false};
    else if (url.endsWith('/jobs/publish')) data = {job_id:'job-example'};
    else if (url.endsWith('/notifications')) data = [];
    else if (url.endsWith('/runs/run-1')) data = {...runs.find(run => run.id === 'run-1'), model_calls:2, tokens_used:120,
      steps:[{tool:'read_resume', status:'ok', ms:40, result_summary:'Sample text read', why_next:'Check sample skills'},
        {tool:'read_resume', status:'retry', ms:10}, {tool:'read_resume', status:'waiting', ms:0}]};
    else throw Error('unexpected request: ' + url);
    return {ok:true, json:async () => structuredClone(data)};
  }
});

async function check() {
  // the page sees a fixed today so dated samples never age out of the seven day window
  vm.runInContext(`{const Real = Date; const today = Real.parse('2026-11-08T12:00:00Z');
    globalThis.Date = class extends Real { constructor(...a) { super(...(a.length ? a : [today])); } static now() { return today; } };}`, context);
  vm.runInContext(html.match(/<script>([\s\S]*?)<\/script>/)[1], context, {filename:'demo.html'});
  assert.equal(intervals.size, 1, 'polling starts on Brain');
  await new Promise(resolve => setImmediate(resolve));
  assert.equal(vm.runInContext('brainView', context), 'trail');
  assert.equal(elements.get('trail-wrap').hidden, false);
  assert.equal(vm.runInContext('trailRows.size', context), 2);
  const run = code => vm.runInContext(code, context);
  const away = elements.get('away-digest');
  assert.match(away.innerHTML, /Prepared automatically/);
  assert.match(away.innerHTML, /The last 7 days &lt;img&gt;/);
  assert.doesNotMatch(away.innerHTML, /<img>/);
  assert.equal(away.children[0].textContent, '2 · A practice pack is ready. <img> · 2026-11-08 10:00');
  assert.match(away.innerHTML, /The last 7 days &lt;img&gt;, from 2026-11-01 12:00/);
  assert.equal(away.children[0].innerHTML, '');
  await away.children.at(-1).onclick();
  await flush();
  assert.ok(requests.some(row => row.url.endsWith('/digest/read?viewer=admin') && row.options.method === 'POST'));
  assert.equal(away.children[0].textContent, 'Nothing new since your last visit.');

  assert.equal(run('attentionOnly'), true);
  elements.get('trail-mode').onclick();
  assert.equal(elements.get('trail-window').textContent, ' · Last 7 days');
  run('globalThis.row = [...trailRows.values()][0]');
  assert.equal(run('row.items.length'), 2);
  assert.equal(run('row.title.getAttribute("aria-expanded")'), 'false');
  const network = elements.get('trail-lines').innerHTML;
  assert.equal((network.match(/data-link="interface"/g) || []).length, 4);
  assert.match(network, /stroke-dasharray="6 5"/);
  assert.doesNotMatch(network, /data-link="(?:chip|column|row)"/);
  run('row.title.onkeydown({key:"Enter",preventDefault(){}})');
  assert.equal(run('row.title.getAttribute("aria-expanded")'), 'true');
  assert.equal(run('row.cards.length'), 2);
  assert.equal(run('row.cards.every(card => card.innerHTML.includes("data-rung"))'), true);
  // wheel slides an unfolded strip, then lets the page scroll at the end
  run('Object.assign(row.strip, {scrollWidth:900, clientWidth:300, scrollLeft:0})');
  run('globalThis.stopped = 0; row.strip.onwheel({deltaX:0, deltaY:120, deltaMode:0, preventDefault(){ stopped++; }})');
  assert.equal(run('row.strip.scrollLeft'), 120);
  run('row.strip.scrollLeft = 600; row.strip.onwheel({deltaX:0, deltaY:120, deltaMode:0, preventDefault(){ stopped++; }})');
  assert.equal(run('stopped'), 1);
  run('row.strip.scrollLeft = 0');
  run('globalThis.lane = row.title; globalThis.card = row.cards[0]');
  trail.push({...trail[1], id:'a3', tool:'coach_tips', request_id:'sample-request', ms:32, created_at:'2026-11-06T01:00:04Z'});
  await run('loadTrail()');
  assert.equal(run('row.cards.length'), 3);
  assert.equal(run('row.title === lane && row.cards[0] === card'), true);
  assert.equal(run('row.dna.getAttribute("class")'), '');
  assert.equal(run('row.expanded'), true);
  assert.equal(run('trailComets.size'), 1);
  assert.equal(run('[...trailComets.keys()][0].parentNode === $("trail-comets")'), true);
  const route = run('trailRoutes.get(row)');
  assert.ok(run('[...trailComets.keys()][0].innerHTML').includes('path="'+route+'"'));
  run('row.cards[2].onclick()');
  assert.match(elements.get('details').innerHTML, /sample-request/);
  run('row.title.onclick()');
  assert.equal(run('row.title.getAttribute("aria-expanded")'), 'false');
  for (const [id,callback] of [...timeouts]) { timeouts.delete(id); callback(); }
  reducedMotion = true;
  trail.push({...trail[0],id:'c1',flow_id:'analysis-3',created_at:'2026-11-06T01:00:05Z'});
  for (let n=0; n<60; n++) trail.push({...trail[0],id:'request-'+n,flow_id:null,created_at:'2026-11-06T01:01:00Z'});
  await run('loadTrail()');
  assert.equal(run('[...trailRows.values()][2].label'), 'Analysis #3');
  assert.equal(run('trailSections.get("job_seeker").groups.get("analysis").lanes.children[2] === [...trailRows.values()][2].node'), true);
  run('globalThis.requestsRow = [...trailRows.values()][3]');
  assert.equal(run('requestsRow.label'), 'Requests');
  assert.equal((run('requestsRow.beads.innerHTML').match(/class="trail-bead/g)||[]).length, 13);
  assert.match(run('requestsRow.beads.innerHTML'), /\+47/);
  run('requestsRow.title.onclick()');
  assert.equal(run('requestsRow.cards.length'), 60);
  assert.equal(run('requestsRow.dna.getAttribute("class")'), '');
  assert.equal(run('trailComets.size'), 0);
  for (let n=0;n<32;n++) run(`appendTrail([{id:'flow-${n}',flow_id:'flow-${n}',flow_kind:'analysis',interface_id:'recruiter',tool:'read_file',status:'running',created_at:'2026-11-06T02:00:00Z'}],false)`);
  assert.equal(run('trailSections.get("recruiter").lanes.filter(row => !row.node.hidden).length'), 32);
  assert.equal(run('trailSections.get("recruiter").lanes.filter(row => !row.node.hidden).length'), 32);
  run(`appendTrail([{id:'legacy',tool:'/unmatched',interface_id:'shared',created_at:'2026-11-06T00:00:00Z'}],false)`);
  assert.equal(run('trailSeen.has("legacy")'),false);
  assert.match(html, /\.trail-strip \{ overflow-x:auto/);
  console.log('PASS trail: compact lanes, DNA toggles, incremental cards, separate comets, requests, reduced motion and older lanes');
  reducedMotion = false;
  elements.get('explore-view').onclick();
  const graph = elements.get('graph');
  assert.match(graph.innerHTML, /<svg /);
  assert.match(graph.innerHTML, /data-orb="true"/);
  assert.equal(graph.querySelectorAll('[data-card]').length, 4);
  assert.ok((graph.innerHTML.match(/<path /g) || []).length >= 1);
  assert.match(graph.innerHTML, /stroke-dasharray/);
  assert.equal(elements.get('error').textContent, '');
  console.log('PASS loadBrain: orb, four cards and curved lines (2 interfaces, 2 runs)');
  assert.equal(vm.runInContext('flightCount', context), 0, 'old steps never fly');
  system.recent_steps.unshift({...system.recent_steps[0], n:2, result_summary:'31% coverage'});
  await [...intervals.values()][0]();
  assert.equal(vm.runInContext('flightCount', context), 1, 'second payload starts one flight');
  assert.match(elements.get('flight').innerHTML, /animateMotion/);
  assert.match(elements.get('activity').innerHTML, /31% coverage/);
  await [...intervals.values()][0]();
  assert.equal(vm.runInContext('flightCount', context), 1, 'repeated step never flies twice');
  const [flightId, finishFlight] = [...timeouts.entries()][0];
  timeouts.delete(flightId);
  finishFlight();
  reducedMotion = true;
  system.recent_steps.unshift({...system.recent_steps[0], n:3});
  await [...intervals.values()][0]();
  assert.equal(vm.runInContext('flightCount', context), 1, 'reduced motion starts no flight');
  assert.equal(timeouts.size, 0);
  reducedMotion = false;
  system.recent_steps.unshift({...system.recent_steps[0], n:4}, {...system.recent_steps[0], n:5});
  await [...intervals.values()][0]();
  assert.equal(vm.runInContext('flightCount', context), 2);
  assert.equal(vm.runInContext('flightQueue.length', context), 1);
  for (let i = 0; i < 2; i++) {
    const [id, callback] = [...timeouts.entries()][0];
    timeouts.delete(id);
    callback();
  }
  assert.equal(vm.runInContext('flightCount', context), 3);
  assert.equal(timeouts.size, 0);
  console.log('PASS trajectory: old steps ignored, second payload flies once, ticker updates, reduced motion starts none');
  console.log('PASS queue: new steps fly sequentially and finish without leftover timers');
  for (const id of ['activity-1', 'activity-2']) {
    system.recent_steps.unshift({id, run_id:null, agent:'analysis', interface_id:'job_seeker',
      tool:'profile_extract', status:'ok', result_summary:'14 skills found', created_at:'2026-11-06T02:00:00Z'});
    await [...intervals.values()][0]();
    assert.match(elements.get('flight').innerHTML, /profile_extract/);
    assert.match(elements.get('activity').innerHTML, /14 skills found/);
    const [timer, finish] = [...timeouts.entries()][0];
    timeouts.delete(timer);
    finish();
  }
  assert.equal(vm.runInContext('flightCount', context), 5, 'distinct activity items fly without a run');
  await [...intervals.values()][0]();
  assert.equal(vm.runInContext('flightCount', context), 5, 'activity never flies twice');
  console.log('PASS activity: two items without runs fly once each and update latest activity');

  for (const [status, color] of [['refused', '#e6ae4f'], ['failed', '#ef7d7d']]) {
    system.recent_steps.unshift({id:'request-' + status, request_id:'trace-' + status, ms:12,
      interface_id:'shared', tool:'/testing/agents/runs/{run_id}/approve', status,
      result_summary:status === 'failed' ? 'ValueError' : '', created_at:'2026-11-06T03:00:00Z'});
    await [...intervals.values()][0]();
    assert.match(elements.get('flight').innerHTML, /approve/);
    assert.ok(elements.get('flight').innerHTML.includes(color));
    assert.match(elements.get('activity').innerHTML, new RegExp('title="trace-' + status + '"'));
    const [timer, finish] = [...timeouts.entries()][0];
    timeouts.delete(timer);
    finish();
  }
  elements.get('trace-id').value = 'trace-failed';
  elements.get('trace-form').onsubmit({preventDefault() {}});
  await flush();
  assert.match(elements.get('trace-result').textContent, /failed · 12 ms · ValueError/);
  assert.doesNotMatch(elements.get('trace-result').textContent, /refused/);
  console.log('PASS request activity: refused amber, failed red, route chip, hover id and trace lookup');

  await graph.querySelectorAll('[data-card]')[0].onclick();
  assert.match(graph.innerHTML, /read_resume/);
  assert.match(graph.innerHTML, /1 uses/);
  await graph.querySelectorAll('[data-leaf]')[0].onclick();
  assert.match(graph.innerHTML, /career_coach/);
  assert.match(graph.innerHTML, /Sample analyst plan/);
  await graph.querySelectorAll('[data-leaf]')[0].onclick();
  assert.ok(elements.get('path').children.some(node => node.textContent === 'Replay run'));
  runs.unshift({id:'run-3', agent:'career_coach', goal:'New sample run', status:'running'});
  system.tools.read_resume.runs.unshift('run-3');
  await [...intervals.values()][0]();
  assert.match(graph.innerHTML, /New sample run/);
  assert.match(graph.innerHTML, /new-run/);
  assert.match(elements.get('recent').children[1].innerHTML, /pulse/);
  assert.equal(vm.runInContext('selectedRun', context), 'run-1');
  assert.equal(vm.runInContext('selectedTool', context), 'read_resume');
  console.log('PASS live refresh: polling starts, new run drawn, selection and path preserved');
  const details = elements.get('details').innerHTML;
  assert.match(details, /Sample analyst plan/);
  assert.match(details, /Waiting for reply/);
  assert.match(details, /2 model calls · 120 tokens/);
  assert.match(details, /40 ms/);
  assert.match(details, /Check sample skills/);
  assert.equal(elements.get('error').textContent, '');
  const beforeReplay = JSON.stringify(system);
  await elements.get('path').children.find(node => node.textContent === 'Replay run').onclick();
  assert.doesNotMatch(elements.get('details').innerHTML, /Sample text read/);
  for (let frame = 1; frame <= 6; frame++) {
    const [id, callback] = [...timeouts.entries()][0];
    timeouts.delete(id);
    callback();
    assert.equal((graph.innerHTML.match(/class="replay-edge"/g) || []).length, Math.min(frame, 3));
    assert.equal((elements.get('details').innerHTML.match(/class="step /g) || []).length, Math.max(0, frame - 3));
    if (frame === 5) assert.match(elements.get('details').innerHTML, /retry-flash/);
  }
  assert.match(elements.get('details').innerHTML, /waiting-step pulse/);
  assert.equal(JSON.stringify(system), beforeReplay);
  reducedMotion = true;
  await elements.get('path').children.find(node => node.textContent === 'Replay run').onclick();
  assert.equal(timeouts.size, 0);
  assert.match(elements.get('details').innerHTML, /Sample text read/);
  reducedMotion = false;
  console.log('PASS replay: three path segments, ordered steps, retry, waiting and reduced motion');
  await elements.get('path').children[0].onclick();
  assert.match(elements.get('details').innerHTML, /Explore the brain/);
  assert.equal(graph.querySelectorAll('[data-leaf]').length, 0);
  console.log('PASS drill-down: role, function, run, waterfall, why_next and breadcrumb reset');
  for (const tab of ['Coach','Recruitment','Events']) {
    await elements.get('tabs').children.find(node => node.textContent === tab).onclick();
    assert.equal(intervals.size, 0, 'polling stops outside Brain');
    assert.equal(elements.get(tab).hidden, false);
    assert.equal(elements.get('Brain').hidden, true);
  }
  assert.ok(requests.some(request => request.url.endsWith('/notifications')));
  await elements.get('tabs').children.find(node => node.textContent === 'Brain').onclick();
  assert.equal(intervals.size, 1);
  context.document.hidden = true;
  listeners.get('visibilitychange')();
  assert.equal(intervals.size, 0);
  context.document.hidden = false;
  listeners.get('visibilitychange')();
  listeners.get('visibilitychange')();
  assert.equal(intervals.size, 1, 'only one polling timer');
  await elements.get('recent').children[2].onclick();
  await elements.get('path').children.find(node => node.textContent === 'Replay run').onclick();
  assert.equal(timeouts.size, 1);
  await elements.get('tabs').children.find(node => node.textContent === 'Coach').onclick();
  assert.equal(timeouts.size, 0, 'tab change cancels replay');
  assert.equal(intervals.size, 0);
  assert.ok(requests.filter(request => request.url.includes('/runs/')).every(request => request.options.method === 'GET'));
  console.log('PASS tabs: Coach, Recruitment and Events navigation; polling stops and restarts');
  await run('loadInbox()');
  assert.match(elements.get('review-inbox').innerHTML, /Automatic checks are off/);
  inbox.heartbeat_on = true;
  await run('loadInbox()');
  assert.match(elements.get('review-inbox').innerHTML, /No check has run yet/);
  inbox.last_pass = '2026-11-08T10:00:00Z';
  await run('loadInbox()');
  assert.match(elements.get('review-inbox').innerHTML, /All clear/);
  const firstRows = elements.get('review-inbox').children.slice();
  inbox.last_pass = '2026-11-08T10:00:30Z';
  await run('loadInbox()');
  assert.ok(firstRows.length && elements.get('review-inbox').children.every((node, i) => node === firstRows[i]));
  assert.match(run('inboxTime.textContent'), /Last check/);
  run("trailFollow = true; setBrainView('explore')");
  assert.equal(run('trailFollow'), false);
  run("setBrainView('trail')");
  inbox.last_error = 'malformed_records';
  await run('loadInbox()');
  assert.match(elements.get('review-inbox').innerHTML, /All clear/);
  inbox.last_error = 'patrol_failed';
  await run('loadInbox()');
  assert.match(elements.get('review-inbox').innerHTML, /The last check could not finish/);
  assert.ok(!elements.get('review-inbox').innerHTML.includes('patrol_failed'));
  run('openInboxItem({items:[{id:row.items[1].id, reviewed_at:null}]})');
  assert.equal(run('row.expanded'), true);
  assert.equal(run('row.strip.hidden'), false);
  assert.equal(run('row.cards[1].scrolled.behavior'), 'instant');
  assert.equal(run('trailFollow'), false);
  console.log('PASS inbox: checks off, no check yet, all clear and failed check');
  run(`appendTrail([
    {id:'completed-step', flow_id:'run-2', flow_kind:'recruitment', interface_id:'recruiter', status:'failed', tool:'check_evidence', created_at:new Date().toISOString()},
    {id:'running-step', flow_id:'run-3', flow_kind:'career_coach', interface_id:'job_seeker', status:'ok', tool:'read_resume', created_at:new Date().toISOString()},
    {id:'expired-step', flow_id:'expired', flow_kind:'analysis', interface_id:'shared', status:'ok', tool:'read_file', created_at:new Date(Date.now()-8*86400000).toISOString()}
  ], false)`);
  run('refreshTrail(); globalThis.completed = [...trailRows.values()].find(row => row.items[0].flow_id === "run-2"); globalThis.running = [...trailRows.values()].find(row => row.items[0].flow_id === "run-3")');
  assert.equal(run('completed.node.hidden'), true);
  assert.match(run('completed.info.textContent'), /done/);
  assert.doesNotMatch(run('completed.info.textContent'), /failed/);
  assert.match(run('running.info.textContent'), /running/);
  assert.equal(run('[...trailRows.values()].find(row => row.items[0].flow_id === "expired").node.hidden'), true);
  assert.match(run('completed.section.groups.get("recruitment").summary.textContent'), /1 completed runs/);
  run('completed.section.groups.get("recruitment").summary.onclick()');
  assert.equal(run('completed.node.hidden'), false);
  run('completed.section.groups.get("recruitment").summary.onclick()');
  assert.equal(run('requestsRow.node.hidden'), true);
  run('requestsRow.section.groups.get("request").summary.onclick()');
  assert.equal(run('requestsRow.node.hidden'), false);
  run('requestsRow.section.groups.get("request").summary.onclick()');
  inbox.groups = [{title:'A run needs review', summary:'Check the run', next:'Open it', open:1, items:[
    {id:'not-loaded:1', record_id:'not-loaded', target_id:'run-2', source_type:'run', at:new Date().toISOString(), reviewed_at:null}]}];
  inbox.open = 1;
  const beforeInbox = requests.filter(row => row.url.endsWith('/patrol/inbox')).length;
  await run('loadInbox()');
  assert.equal(requests.filter(row => row.url.endsWith('/patrol/inbox')).length, beforeInbox + 1);
  assert.equal(run('completed.node.hidden'), false, 'findings override completed folding');
  assert.match(run('completed.info.textContent'), /done · Needs review/);
  assert.equal(elements.get('trail-findings').children.length, 1, 'unloaded findings render directly');
  elements.get('trail-findings').children[0].onclick();
  assert.match(elements.get('details').innerHTML, /Check the run/);
  elements.get('trail-mode').onclick();
  assert.equal(run('completed.node.hidden'), false);
  assert.equal(run('running.node.hidden'), true, 'attention means findings, not run status');
  inbox.groups[0].items[0].source_type = 'job';
  await run('loadInbox()');
  assert.equal(run('completed.node.hidden'), true, 'non-run targets cannot associate by id');
  inbox.groups[0].items[0].source_type = 'run';
  elements.get('trail-findings').children[0].onclick();
  const beforeReview = requests.filter(row => row.url.endsWith('/patrol/inbox')).length;
  await elements.get('details').children[0].onclick();
  await flush();
  assert.equal(requests.filter(row => row.url.endsWith('/patrol/inbox')).length, beforeReview + 1);
  assert.equal(run('completed.node.hidden'), true, 'reviewed findings leave attention');
  assert.equal(elements.get('trail-findings').children.length, 0);
  assert.equal(elements.get('review-inbox').children.length, 1, 'reviewed groups leave sidebar');
  elements.get('trail-mode').onclick();
  assert.equal(run('completed.node.hidden'), false, 'reviewed findings still override folding in all activity');
  assert.match(run('completed.info.textContent'), /done · Reviewed/);
  inbox.groups[0].items[0].source_type = 'requests';
  await run('loadInbox()');
  assert.equal(run('requestsRow.node.hidden'), false, 'request findings override routine folding');
  inbox.groups[0].items[0].source_type = 'run';
  inboxFailure = true;
  await run('loadInbox()');
  assert.match(elements.get('review-inbox').innerHTML, /could not load/);
  assert.doesNotMatch(elements.get('review-inbox').innerHTML, /All clear/);
  assert.equal(run('requestsRow.node.hidden'), false, 'requests stay visible when inbox fails');
  elements.get('trail-mode').onclick();
  assert.equal(run('requestsRow.node.hidden'), false);
  inboxFailure = false;
  await run('loadInbox()');
  assert.equal(run('requestsRow.node.hidden'), true);
  assert.match(run('completed.section.header.textContent'), /lanes/);
  assert.match(run('completed.section.groups.get("recruitment").title.textContent'), /Recruitment/);
  assert.doesNotMatch(html, /virtuali[sz]|trail-search|filter-chip|time-selector/i);
  console.log('PASS attention: shared inbox, authoritative status, folding overrides, review refresh, seven days and failure');
  await run('loadReady()');
  const list = elements.get('ready-list'), shownRows = list.children.map(node => node.innerHTML);
  assert.equal(shownRows.length, 2);
  assert.match(shownRows[0], /Applied 2026-11-08 09:00 · Ready for review/);
  assert.match(shownRows[0], /Prepared automatically/);
  assert.ok(!shownRows[0].includes('<b>Analyst</b>'));
  assert.match(shownRows[1], /Being prepared/);
  assert.match(list.innerHTML, /Nothing is ranked or hidden/);
  const readyTimers = () => [...timeouts.values()].filter(fn => String(fn).includes('loadReady')).length;
  await elements.get('tabs').children.find(node => node.textContent === 'Recruitment').onclick();
  await Promise.all([run('loadReady()'), run('loadReady()')]);
  assert.equal(readyTimers(), 1, 'overlapping loads keep one timer');
  await elements.get('tabs').children.find(node => node.textContent === 'Events').onclick();
  assert.equal(readyTimers(), 0, 'leaving the tab stops the list');
  console.log('PASS ready list: arrival order, plain states, marker and escaping');
  elements.get('title').value = 'Example Analyst';
  elements.get('description').value = 'Prepare reports using the required skills.';
  elements.get('skills').value = 'SQL, Excel, Python';
  await elements.get('publish-job').onclick();
  const published = requests.find(row => row.url.endsWith('/jobs/publish'));
  assert.equal(published.options.method, 'POST');
  assert.deepEqual(JSON.parse(published.options.body), {title:'Example Analyst',
    description:'Prepare reports using the required skills.', required_skills:['SQL', 'Excel', 'Python']});
  assert.equal(elements.get('recruit-run').textContent, 'Job published.');
  assert.match(html, /You will not see who/);
  console.log('PASS lifecycle: hidden page stops polling, one timer, replay cancels, run requests read only');
}
check().catch(error => { console.error(error); process.exitCode = 1; });
