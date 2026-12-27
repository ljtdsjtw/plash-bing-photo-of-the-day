// Simulate the actual inline module. All timers, images and responses are local fixtures.
import {readFileSync} from 'node:fs';
import {runInNewContext} from 'node:vm';
import assert from 'node:assert/strict';

const period = 21600000;
const step = () => new Promise(resolve => setImmediate(resolve));
const path = id => '/th?id=' + id + '&rf=x';
const mock = (id, status=200) => ({ok: status === 200, json: async () => ({images: [{url: path(id)}]})});

function create(initial) {
	const events = {}, jobs = new Map(), queue = [initial];
	let now = 1, number = 0, response, paints = [], loads = [], pending = [];
	const frame = {
		style: {},
		replaceChildren(img) { paints.push(img.src); },
	};
	const client = {
		window: {addEventListener: (name,fn) => {events[name] = fn;}},
		document: {
			querySelector(id) {assert.equal(id, '#photo'); return frame;},
			hidden: false,
			addEventListener(name,fn) {events[name] = fn;},
		},
		URL, AbortController,
		Date: {now: () => now},
		fetch: async (url, options) => {
			assert.equal(url, '/api');
			response = options;
			loads.push(url);
			const result = queue.shift();
			if (result instanceof Error) throw result;
			return result;
		},
		Image: class {
			naturalHeight = 900;
			naturalWidth = 1600;
			removeAttribute(attr) { delete this[attr]; }
			async decode() {
				if (this.src.includes('broken')) throw new Error('bad fixture');
				if (this.src.includes('empty')) this.naturalWidth = 0;
				if (this.src.includes('held')) await new Promise(resolve => pending.push(resolve));
			}
		},
		setTimeout(fn,ms) { const key = ++number; jobs.set(key,{fn,at:now+ms}); return key; },
		clearTimeout(key) {jobs.delete(key);},
	};
	const html = readFileSync(new URL('../index.html', import.meta.url), 'utf8');
	runInNewContext(html.match(/<script type="module">([\s\S]*?)<\/script>/)[1],client);
	const job = () => {
		assert.equal(jobs.size, 1);
		return [...jobs][0];
	};
	return {
		events, paints, queue, loads, pending, client,
		aborted() {return response.signal.aborted;},
		delay() {return job()[1].at - now;},
		sleep(interval) {now += interval;},
		async fire() {
			const [key, task] = job();
			jobs.delete(key);
			now = task.at;
			task.fn();
			await step();
		},
	};
}

const a = create(mock('first'));
await step();
assert.equal(a.delay(),period);
assert.deepEqual(a.paints, ['https://www.bing.com' + path('first')]);
a.events.online();
a.events.visibilitychange();
assert.equal(a.loads.length, 1);
a.queue.push(mock('first'));
await a.fire();
assert.equal(a.paints.length,1);
assert.equal(a.delay(),period);
const errors = [
	new Error('offline'), mock('failure',503), {ok:true, json:async()=>({images:[]})},
	{ok:true, json:async()=>({images:[{url:'//example.invalid/other'}]})},
	mock('broken'), mock('empty'), {ok:true,json:async()=>{throw new SyntaxError();}},
];
for (const [index, error] of errors.entries()) {
	a.queue.push(error);
	await a.fire();
	assert.equal(a.paints.length, 1);
	assert.equal(a.delay(), [30000,120000,600000][index] ?? 1800000);
}
a.queue.push(mock('second'));
a.events.online();
a.events.online();
await step();
assert.equal(a.paints.length,2);
assert.equal(a.loads.length,10);
assert.equal(a.delay(),period);
a.queue.push(mock('held'));
await a.fire();
assert.equal(a.delay(),20000);
assert.equal(a.paints.length,2);
a.events.visibilitychange();
await a.fire();
assert.equal(a.aborted(),true);
assert.equal(a.delay(),30000);
a.queue.push(mock('third'));
await a.fire();
assert.equal(a.delay(),period);
a.pending.shift()();
await step();
assert.equal(a.paints.length,3);
assert.equal(a.paints.at(-1),'https://www.bing.com'+path('third'));
console.log('PASS last decoded frame, same image, seven failures, retry cap, network recovery, stale image timeout');

let release;
const b = create(new Promise(resolve => {release = resolve;}));
await step();
assert.equal(b.delay(),20000);
await b.fire();
assert.equal(b.aborted(),true);
assert.equal(b.delay(),30000);
assert.equal(b.paints.length,0);
b.queue.push(mock('ready'));
b.events.online();
await step();
assert.equal(b.paints.length,1);
release(mock('late'));
await step();
assert.equal(b.paints.length,1);
assert.equal(b.delay(),period);
b.sleep(period+2000);
b.client.document.hidden = true;
b.events.visibilitychange();
assert.equal(b.loads.length,2);
b.client.document.hidden = false;
b.queue.push(mock('wake'));
b.events.visibilitychange();
b.events.visibilitychange();
await step();
assert.equal(b.loads.length,3);
assert.equal(b.delay(),period);
assert.equal(b.paints.at(-1),'https://www.bing.com'+path('wake'));
console.log('PASS hung request, late result, sleep, hidden tab, wake, event coalescing, regular six-hour timer');
