// Runs ad detection off the page's thread. Fetches the detector (core.bin and
// the model) when told to, keeps it in browser storage, and analyses episodes.
//
// In:  {cmd: 'load', cache, files: [{name, url, size}]}
//      {cmd: 'analyze', blob, ext}
// Out: {type: 'fetching', done, total}   bytes, while downloading
//      {type: 'ready'}
//      {type: 'progress', value}         0..1
//      {type: 'result', json}
//      {type: 'error', message}
//
// The core analyses in one blocking call, so to stop it, the page ends the worker
// and starts another (which loads from storage).

let core; // the core's exports
let failure; // what it last reported going wrong
let episode, reader;
let chunk, chunkAt; // the last piece of the episode read

// The core reads in small steps; fetching this much at once is far quicker.
const CHUNK = 1 << 20;

const bytes = (ptr, len) => new Uint8Array(core.memory.buffer, ptr, len);
const text = (ptr, len) => new TextDecoder().decode(bytes(ptr, len));

const host = {
  read(pos, ptr, len) {
    try {
      if (!chunk || pos < chunkAt || pos >= chunkAt + chunk.length) {
        chunk = new Uint8Array(
          reader.readAsArrayBuffer(episode.slice(pos, pos + CHUNK)),
        );
        chunkAt = pos;
      }
      const at = pos - chunkAt;
      const part = chunk.subarray(at, at + len);
      bytes(ptr, len).set(part);
      return part.length;
    } catch (e) {
      return -1;
    }
  },
  progress: (value) => postMessage({type: 'progress', value}),
  result: (ptr, len) => postMessage({type: 'result', json: text(ptr, len)}),
  error: (ptr, len) => {
    failure = text(ptr, len);
  },
  random(ptr, len) {
    const b = bytes(ptr, len);
    // At most 65536 bytes a call.
    for (let i = 0; i < len; i += 65536) {
      crypto.getRandomValues(b.subarray(i, i + 65536));
    }
  },
};

/** Copies `data` into the core's memory; returns [pointer, length]. */
function pass(data) {
  const ptr = core.alloc(data.length);
  bytes(ptr, data.length).set(data);
  return [ptr, data.length];
}

/** The files, from storage or (with progress) the network. */
async function get(cacheName, files) {
  const cache = await caches.open(cacheName);
  const stored = await Promise.all(
    files.map(async (f) => {
      const res = await cache.match(f.url);
      const data = res && new Uint8Array(await res.arrayBuffer());
      return data?.length === f.size ? data : null;
    }),
  );
  if (stored.every(Boolean)) return stored;

  const total = files.reduce((sum, f) => sum + f.size, 0);
  let done = 0;
  const report = (n) => {
    done += n;
    postMessage({type: 'fetching', done, total});
  };
  report(0);
  return Promise.all(
    files.map(async (f, i) => {
      if (stored[i]) {
        report(f.size);
        return stored[i];
      }
      const res = await fetch(f.url);
      if (!res.ok) throw new Error(`${f.name}: HTTP ${res.status}`);
      const data = new Uint8Array(f.size);
      let at = 0;
      const body = res.body.getReader();
      for (;;) {
        const {done: end, value} = await body.read();
        if (end) break;
        if (at + value.length > f.size) throw new Error(`${f.name}: too long`);
        data.set(value, at);
        at += value.length;
        report(value.length);
      }
      if (at !== f.size) throw new Error(`${f.name}: incomplete`);
      try {
        await cache.put(f.url, new Response(data));
      } catch (e) {
        // Storage is full or off: it works now, and is fetched again next time.
        console.warn('Could not store the ad detector', e);
      }
      return data;
    }),
  );
}

async function load({cache, files}) {
  const got = await get(cache, files);
  const file = (name) => got[files.findIndex((f) => f.name === name)];
  const unpacked = new Blob([file('core')])
    .stream()
    .pipeThrough(new DecompressionStream('gzip'));
  const {instance} = await WebAssembly.instantiate(
    await new Response(unpacked).arrayBuffer(),
    {host},
  );
  core = instance.exports;
  const ok = core.load(
    ...pass(file('encoder')),
    ...pass(file('sequence')),
    ...pass(file('meta')),
  );
  if (!ok) throw new Error(failure ?? 'the model did not load');
  postMessage({type: 'ready'});
}

function analyze({blob, ext}) {
  episode = blob;
  reader = new FileReaderSync();
  chunk = undefined;
  failure = undefined;
  try {
    core.analyze(blob.size, ...pass(new TextEncoder().encode(ext)));
  } finally {
    episode = chunk = undefined;
  }
  if (failure) throw new Error(failure);
}

onmessage = async ({data}) => {
  try {
    if (data.cmd === 'load') await load(data);
    if (data.cmd === 'analyze') analyze(data);
  } catch (e) {
    // After a crash inside the core, its own message says more.
    postMessage({type: 'error', message: failure ?? e.message ?? String(e)});
  }
};
