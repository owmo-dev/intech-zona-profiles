import { parseArgs } from 'node:util';

// parseArgs does not support optional option values. Normalize our single
// optional path before parsing the rest of the CLI in strict mode.
export function profileArgs(options, args = process.argv.slice(2)) {
  const normalized = [];
  for (let i = 0; i < args.length; i++) {
    const arg = args[i];
    if (arg === '--') {
      normalized.push(...args.slice(i));
      break;
    }
    if (arg === '--program-changes') {
      const next = args[i + 1];
      normalized.push('--program-changes=' + (next && !next.startsWith('-') ? args[++i] : ''));
    } else {
      normalized.push(arg);
    }
  }
  const { positionals, values } = parseArgs({
    args: normalized, allowPositionals: true,
    options: { ...options, config: { type: 'string' }, 'program-changes': { type: 'string', multiple: true } }
  });
  const paths = values['program-changes'];
  if (paths?.length > 1) throw new Error('Specify --program-changes only once');
  return { positionals, values, programChanges: paths && (paths[0] || true) };
}
