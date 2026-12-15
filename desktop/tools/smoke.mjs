import { spawn } from 'node:child_process';
import { readFile, mkdtemp, rm } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join, resolve } from 'node:path';
import { once } from 'node:events';

const exe = resolve(
  process.argv[2] || 'native/target/release/rpdf' + (process.platform === 'win32' ? '.exe' : ''),
);
const root = await mkdtemp(join(tmpdir(), 'rpdf-smoke-'));
const fixture = spawn(process.execPath, ['../Tools/Mock.mjs'], { stdio: ['ignore', 'pipe', 'inherit'] });
try {
  const [data] = await once(fixture.stdout, 'data');
  const port = Number(data.toString());
  if (!port) throw Error('Fixture unavailable');
  for (const expected of ['interactive', 'restart']) {
    const result = join(root, 'result.txt');
    await rm(result, { force: true });
    const child = spawn(exe, [], {
      env: { ...process.env, RPDF_CHECK: root, RPDF_PORT: String(port) },
      stdio: 'inherit',
    });
    const timeout = setTimeout(() => child.kill(), 180000);
    const [code] = await once(child, 'exit');
    clearTimeout(timeout);
    const report = await readFile(result, 'utf8').catch(
      () => 'No frontend result. Window exited or timed out.',
    );
    console.log('RPDF ' + process.platform + ' ' + report);
    if (code !== 0 || !report.startsWith('PASS ' + expected))
      throw new Error('Desktop check failed: ' + code);
  }
} finally {
  fixture.kill();
  await rm(root, { recursive: true, force: true });
}
