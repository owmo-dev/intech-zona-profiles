import { profileArgs } from './profile-args.mjs';
import { SerialPort } from 'serialport';
import { Device, findPort } from './device.mjs';
import { buildProfile } from './build-profile.mjs';

async function main() {
  const { values, positionals, programChanges } = profileArgs({
    slot: { type: 'string' }, port: { type: 'string' }, slots: { type: 'boolean' }
  });
  if (values.slots ? positionals.length || values.slot !== undefined || values.config !== undefined || programChanges !== undefined :
    positionals.length !== 1 || !/^[1-4]$/.test(values.slot ?? '')) {
    throw new Error('Use npm run upload -- <profile> --slot <1-4> [--config <path>] [--program-changes [path]], or npm run slots. Optional: --port <path>.');
  }
  const profile = values.slots ? null : await buildProfile(positionals[0], values.config, programChanges);
  const path = await findPort(values.port);
  const port = new SerialPort({ path, baudRate: 2_000_000, autoOpen: false });
  const device = new Device(port);
  await new Promise((resolve, reject) => port.open(error => error ? reject(error) : resolve()));
  try {
    const { count, current } = await device.inspect();
    console.log('ZONA: slots 1–' + count + ', active slot ' + current);
    if (profile) {
      console.log('Installing ' + profile.name + ' to slot ' + values.slot);
      await device.install(profile, Number(values.slot), count);
      console.log('Stored and verified slot ' + values.slot);
    }
  } finally {
    if (port.isOpen) await new Promise(resolve => port.close(resolve));
  }
}

main().catch(error => { console.error(error.message); process.exitCode = 1; });
