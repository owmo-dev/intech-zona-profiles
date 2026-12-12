import { createHash } from 'node:crypto';
import { grid } from '@intechstudio/grid-protocol';

// grid-protocol encodes the EVALUATE header, but not the variable-length
// typed elements. Append one Lua string, just as Grid Editor does.
export function luaRequest(script, address) {
  const packet = grid.encode_packet({
    class_name: 'EVALUATE', class_instr: 'EXECUTE', brc_parameters: address,
    class_parameters: { LASTHEADER: 0, ELEMENTS: 1 }
  });
  const hex = (value, width) => Buffer.from(value.toString(16).padStart(width, '0'));
  const bytes = Buffer.from([...packet.serial.slice(0, -4), ...Buffer.from('04'),
    ...hex(script.length, 4), ...Buffer.from(script), 3, 4]);
  hex(bytes.length, 4).copy(bytes, 2);
  return { id: packet.id, serial: Buffer.concat([bytes, hex(bytes.reduce((a, b) => a ^ b), 2)]) };
}

// Install only our immutable ASCII module. Never truncate another profile's
// file; publish a verified staging file before the profile can refer to it.
export async function installPageFile(page, file, evaluate) {
  const hash = createHash('sha256').update(file.content).digest('hex').slice(0, 12);
  if (file.name !== 'zpc_' + hash + '.lua' || /[^ -~]/.test(file.content)) {
    throw new Error('Unsupported page file: ' + file.name);
  }
  const folder = '"/0' + page + '"';
  const dest = '"/0' + page + '/' + file.name + '"';
  // A retry after a disconnect reuses this module's staging file.
  const tmp = '"/0' + page + '/zpc_' + hash + '.tmp"';
  async function check(script, message) {
    if (!await evaluate(script)) throw new Error(message + ': ' + file.name);
  }
  const exists = path => 'local f=io.open(' + path + ',"r") if f then f:close() return true end return false';
  const chunks = file.content.match(/.{1,240}/g);
  async function verify(path) {
    let offset = 0;
    for (const chunk of chunks) {
      await check('local f=assert(io.open(' + path + ',"r")) f:seek("set",' + offset +
        ') local ok=f:read(' + chunk.length + ')==' + JSON.stringify(chunk) +
        (offset + chunk.length === file.content.length ? ' and f:read(1)==nil' : '') +
        ' f:close() return ok', 'File readback differs');
      offset += chunk.length;
    }
    await check('return type(loadfile(' + path + '))=="function"', 'Invalid on-device Lua module');
  }
  if (await evaluate(exists(dest))) return verify(dest);

  await check('return dirent.list(' + folder + ')~=nil or dirent.mkdir(' + folder + ')==true', 'Cannot prepare page folder');
  try {
    for (const [i, chunk] of chunks.entries()) {
      await check('local f=assert(io.open(' + tmp + ',"' + (i === 0 ? 'w' : 'a') + '")) local ok=f:write(' +
        JSON.stringify(chunk) + ') f:close() return ok~=nil', 'File write failed');
    }
    await verify(tmp);
    await check('return os.rename(' + tmp + ',' + dest + ')==true', 'Cannot publish verified file');
  } catch (error) {
    await evaluate('return os.remove(' + tmp + ')==true').catch(() => {});
    throw error;
  }
}
