import { EventEmitter, on } from 'node:events';
import { setTimeout as delay } from 'node:timers/promises';
import { SerialPort } from 'serialport';
import { installPageFile, luaRequest } from './page-file.mjs';
import { grid } from '@intechstudio/grid-protocol';

const broadcast = { DX: -127, DY: -127 };
const version = grid.getProperty('VERSION');
const configVersion = { VERSIONMAJOR: version.MAJOR, VERSIONMINOR: version.MINOR, VERSIONPATCH: version.PATCH };

export async function findPort(requested) {
  if (requested) return requested; // Still requires a ZONA heartbeat.
  const ports = await SerialPort.list();
  const matches = ports.filter(p => ['2e8a:1145', '303a:8123'].includes(
    (p.vendorId + ':' + p.productId).toLowerCase()
  ));
  if (matches.length !== 1) throw new Error('Cannot select a unique ZONA USB port. Pass --port <path>.');
  return matches[0].path;
}

export class Device extends EventEmitter {
  constructor(port) {
    super();
    this.port = port;
    this.modules = new Map();
    let bytes = Buffer.alloc(0);
    port.on('data', chunk => {
      bytes = Buffer.concat([bytes, chunk]);
      for (let i = 3; i < bytes.length; i++) {
        if (bytes[i] !== 10 || bytes[i - 3] !== 4) continue;
        const frame = grid.decode_packet_frame([...bytes.subarray(0, i)]);
        bytes = bytes.subarray(i + 1);
        i = 2;
        if (!frame) continue;
        grid.decode_packet_classes(frame);
        for (const msg of frame) {
          const { SX, SY } = msg.brc_parameters;
          if (msg.class_name === 'HEARTBEAT' && msg.class_parameters.TYPE < 2) {
            this.modules.set(SX + ',' + SY, msg);
          }
          if (msg.class_name === 'PAGEACTIVE' && msg.class_instr === 'REPORT') {
            this.active = { SX, SY, page: msg.class_parameters.PAGENUMBER };
          }
          this.emit('reply', msg);
        }
      }
      if (bytes.length > 8192) bytes = Buffer.alloc(0);
    });
    const disconnected = error => {
      this.failure = error || new Error('ZONA disconnected');
      this.emit('disconnect');
    };
    port.on('error', disconnected);
    port.on('close', () => disconnected());
  }

  target() {
    if (this.failure) throw this.failure;
    const [module] = this.modules.values();
    if (!module) throw new Error('No Grid heartbeat. Close Grid Editor/HANGAR and check the USB cable and port.');
    const { HWCFG, TYPE, PORTSTATE } = module.class_parameters;
    if (this.modules.size !== 1 || PORTSTATE) throw new Error('Disconnect other Grid modules: Store affects the whole chain.');
    if (TYPE !== 1 || grid.module_type_from_hwcfg(HWCFG) !== 'ZONA') throw new Error('The USB device is not a ZONA.');
    return { DX: module.brc_parameters.SX, DY: module.brc_parameters.SY };
  }

  async exchange(name, instruction, fields, address, accept, timeout = 2000) {
    if (this.failure) throw this.failure;
    const packet = name === 'EVALUATE' ? luaRequest(fields.script, address) : grid.encode_packet({ class_name: name, class_instr: instruction, class_parameters: fields, brc_parameters: address });
    const replies = on(this, 'reply', { signal: AbortSignal.timeout(timeout), close: ['disconnect'] });
    try {
      await new Promise((resolve, reject) => this.port.write(Buffer.from([...packet.serial, 10]), error => error ? reject(error) : resolve()));
      if (!accept) return;
      for await (const [msg] of replies) {
        if (msg.class_name !== name || msg.brc_parameters.SX !== (this.peer?.DX ?? address.DX) ||
            msg.brc_parameters.SY !== (this.peer?.DY ?? address.DY)) continue;
        const fields = msg.class_parameters;
        if (msg.class_instr === 'NACKNOWLEDGE' && fields.LASTHEADER === packet.id) throw new Error(name + ' rejected by device');
        if (accept(msg.class_instr, fields, packet.id)) return name === 'EVALUATE' ? msg : fields;
      }
      throw this.failure ?? new Error('Port closed');
    } catch (error) {
      if (error.name === 'AbortError') throw new Error(name + ' timed out; operation not confirmed');
      throw error;
    } finally {
      await replies.return();
    }
  }

  async evaluateBoolean(script) {
    const msg = await this.exchange('EVALUATE', 'EXECUTE', { script }, this.peer,
      (instr, fields, id) => instr === 'REPORT' && fields.LASTHEADER === id);
    // One result, Lua boolean (01), two ASCII hex digits: ff or 00.
    const result = Buffer.from(msg.raw).subarray(6).toString('ascii');
    if (result === '01010002ff') return true;
    if (result === '0101000200') return false;
    throw new Error('Expected a boolean from the ZONA file operation');
  }

  async inspect() {
    // USB CDC can stay silent until a host introduces itself.
    for (let i = 0; i < 5; i++) {
      await this.heartbeat();
      await delay(300);
    }
    this.peer = this.target();
    const count = await this.exchange('PAGECOUNT', 'FETCH', { PAGENUMBER: 0 }, this.peer, instr => instr === 'REPORT');
    if (!this.active || this.active.SX !== this.peer.DX || this.active.SY !== this.peer.DY ||
        !Number.isInteger(this.active.page) || this.active.page < 0 ||
        !Number.isInteger(count.PAGENUMBER) || count.PAGENUMBER <= this.active.page) throw new Error('Invalid page report');
    return { count: count.PAGENUMBER, current: this.active.page + 1 };
  }

  heartbeat() {
    return this.exchange('HEARTBEAT', 'EXECUTE', { TYPE: 255, HWCFG: 255, VMAJOR: 1, VMINOR: 0, VPATCH: 0 }, broadcast);
  }

  assertPage(page) {
    this.target();
    if (this.active?.page !== page || this.active.SX !== this.peer.DX || this.active.SY !== this.peer.DY) {
      throw new Error('Active page changed; stopping');
    }
  }

  async install(profile, slot, count) {
    if (!Number.isInteger(slot) || slot < 1 || slot > count) throw new Error('Slot must be between 1 and ' + count);
    const page = slot - 1;
    // Setup runs on CONFIG execute. Install the events it calls first.
    const rows = [[255, 6], [255, 4], [0, 6], [255, 0], [0, 0]].map(([element, event]) => {
      const entry = profile.configs.find(c => c.controlElementNumber === element).events.find(e => e.event === event);
      return { key: { ...configVersion, PAGENUMBER: page, ELEMENTNUMBER: element, EVENTTYPE: event }, config: entry.config };
    });
    const fetch = async ({ key }) => {
      this.assertPage(page);
      return this.exchange('CONFIG', 'FETCH', { ...key, ACTIONLENGTH: 0 }, this.peer,
        (instr, p) => instr === 'REPORT' && p.PAGENUMBER === page && p.ELEMENTNUMBER === key.ELEMENTNUMBER && p.EVENTTYPE === key.EVENTTYPE);
    };
    const verify = async (row, label) => {
      const result = await readWhenReady(() => fetch(row));
      if (result.ACTIONSTRING !== row.config) throw new Error(label + ' event differs: ' + row.key.ELEMENTNUMBER + '/' + row.key.EVENTTYPE);
    };
    const ack = (instr, p, id) => instr === 'ACKNOWLEDGE' && p.LASTHEADER === id;
    this.target();
    await this.heartbeat();
    await this.exchange('PAGEACTIVE', 'EXECUTE', { PAGENUMBER: page }, this.peer,
      (instr, p) => instr === 'REPORT' && p.PAGENUMBER === page);
    // PAGEACTIVE changes at the start of a load. An event read confirms the page is ready.
    await readWhenReady(() => fetch(rows[0]));
    try {
      for (const file of profile.files ?? []) {
        await installPageFile(page, file, script => {
          this.assertPage(page);
          return this.evaluateBoolean(script);
        });
      }
      for (const { key, config } of rows) {
        this.assertPage(page);
        await this.exchange('CONFIG', 'EXECUTE', { ...key, ACTIONLENGTH: config.length, ACTIONSTRING: config }, this.peer, ack);
      }
      // Firmware can ACK a CONFIG whose Lua did not compile. Don't persist that page.
      for (const row of rows) await verify(row, 'Loaded');
      this.assertPage(page);
      await this.exchange('PAGESTORE', 'EXECUTE', {}, broadcast, ack, 5000);
      for (const row of rows) await verify(row, 'Stored');
    } finally {
      // CONFIG writes disable the side button until the host releases it.
      if (!this.failure) await this.heartbeat();
    }
  }
}

async function readWhenReady(read) {
  for (let attempt = 0; ; attempt++) {
    try { return await read(); }
    catch (error) {
      if (attempt === 3 || error.message !== 'CONFIG rejected by device') throw error;
      await delay(250);
    }
  }
}
