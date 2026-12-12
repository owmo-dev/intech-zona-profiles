import { EventEmitter } from 'node:events';
import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import test from 'node:test';
import { grid } from '@intechstudio/grid-protocol';
import { Device } from '../tools/device.mjs';

const profile = JSON.parse(await readFile(new URL('../profiles/dual-xy.json', import.meta.url), 'utf8'));

class TestPort extends EventEmitter {
  page = 0;
  ram = new Map();
  flash = ['old 1', 'old 2', 'old 3', 'old 4'];

  write(bytes, done) {
    const frame = grid.decode_packet_frame([...bytes.subarray(0, -1)]);
    grid.decode_packet_classes(frame);
    const [request] = frame;
    const { class_name: name, class_instr: instr, class_parameters: p } = request;
    const reply = (instruction, fields) => {
      const { serial } = grid.encode_packet({
        brc_parameters: {}, class_name: name, class_instr: instruction, class_parameters: fields
      });
      const packet = Buffer.from([...serial, 10]);
      this.emit('data', packet.subarray(0, 9));
      this.emit('data', packet.subarray(9));
    };
    const ack = () => reply('ACKNOWLEDGE', { LASTHEADER: request.brc_parameters.ID });
    if (name === 'PAGEACTIVE') {
      if (!this.ignoreSwitch) this.page = p.PAGENUMBER;
      reply('REPORT', { PAGENUMBER: this.page });
    }
    if (name === 'CONFIG') {
      assert.equal(p.PAGENUMBER, this.page);
      const key = p.ELEMENTNUMBER + '/' + p.EVENTTYPE;
      if (instr === 'EXECUTE') {
        if (this.refuse === key) reply('NACKNOWLEDGE', { LASTHEADER: request.brc_parameters.ID });
        else {
          if (key !== this.ignoreWrite) this.ram.set(key, p.ACTIONSTRING);
          ack();
        }
      } else {
        const config = this.ram.get(key) ?? 'old';
        reply('REPORT', { ...p, ACTIONLENGTH: config.length, ACTIONSTRING: config });
      }
    }
    if (name === 'PAGESTORE') {
      this.flash[this.page] = new Map(this.ram);
      if (this.badReadback) this.ram.clear();
      ack();
    }
    done();
  }
}

function connected() {
  const port = new TestPort();
  const device = new Device(port);
  // The package's encoder uses -127/-127 as its source in this loopback.
  device.modules.set('solo', {
    class_parameters: { TYPE: 1, HWCFG: 166, PORTSTATE: 0 }, brc_parameters: { SX: -127, SY: -127 }
  });
  device.peer = device.target();
  return { device, port };
}

test('selects the requested page, stores five events, and verifies them', async () => {
  const { device, port } = connected();
  await device.install(profile, 3, 4);
  assert.equal(port.page, 2);
  assert.equal(port.flash[2].size, 5);
  assert.equal(port.flash[2].get('0/0'), profile.configs[0].events[0].config);
  assert.deepEqual([port.flash[0], port.flash[1], port.flash[3]], ['old 1', 'old 2', 'old 4']);
});

test('no flash write after a rejected event, invalid slot or second module', async () => {
  const { device, port } = connected();
  await assert.rejects(device.install(profile, 4, 3), /Slot/);
  assert.equal(port.ram.size, 0);
  port.refuse = '255/4';
  await assert.rejects(device.install(profile, 1, 4), /rejected/);
  device.modules.set('second', {});
  await assert.rejects(device.install(profile, 2, 4), /whole chain/);
  assert.deepEqual(port.flash, ['old 1', 'old 2', 'old 3', 'old 4']);
});

test('no write if the device does not confirm the requested page', async () => {
  const { device, port } = connected();
  port.ignoreSwitch = true;
  await assert.rejects(device.install(profile, 4, 4), /PAGEACTIVE timed out/);
  assert.equal(port.ram.size, 0);
  assert.equal(port.flash[0], 'old 1');
});

test('a store acknowledgement alone is not success', async () => {
  const { device, port } = connected();
  port.badReadback = true;
  await assert.rejects(device.install(profile, 4, 4), /Stored event differs/);
});

test('an acknowledged but unregistered Lua event is not stored to flash', async () => {
  const { device, port } = connected();
  port.ignoreWrite = '0/6';
  await assert.rejects(device.install(profile, 4, 4), /Loaded event differs: 0\/6/);
  assert.equal(port.flash[3], 'old 4');
});

test('failed page-file readback aborts before event or flash writes', async () => {
  const { buildProfile } = await import('../tools/build-profile.mjs');
  const enhanced = await buildProfile('dual-xy', undefined, true);
  const { device, port } = connected();
  const operations = [];
  device.evaluateBoolean = async script => {
    operations.push(script);
    if (script.includes('local ok=f:read(')) return false;
    return !script.includes('if f then f:close() return true');
  };
  await assert.rejects(device.install(enhanced, 2, 4), /File readback differs/);
  assert.match(operations.at(-1), /os.remove\("\/01\/zpc_.*\.tmp"\)/);
  assert.ok(!operations.some(s => s.includes('os.rename')));
  assert.equal(port.ram.size, 0);
  assert.deepEqual(port.flash, ['old 1', 'old 2', 'old 3', 'old 4']);
});
