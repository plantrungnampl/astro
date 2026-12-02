// Model-checks ImageDeletion.tla with TLC. Exits 0 when every property gives its expected
// result, 1 otherwise. Needs Java 11+; downloads the pinned tla2tools.jar on first use.
import { spawnSync } from 'node:child_process';
import { createHash } from 'node:crypto';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const TLA_VERSION = '1.7.4';
const TLA_SHA256 = '936a262061c914694dfd669a543be24573c45d5aa0ff20a8b96b23d01e050e88';
const jar = path.join(os.homedir(), '.cache', 'tlaplus', `tla2tools-${TLA_VERSION}.jar`);
const here = path.dirname(fileURLToPath(import.meta.url));

const checks = [{ invariant: 'NoBrokenLink', expected: 'pass' }];

if (!fs.existsSync(jar)) {
	const url = `https://github.com/tlaplus/tlaplus/releases/download/v${TLA_VERSION}/tla2tools.jar`;
	console.log(`Downloading ${url}`);
	const res = await fetch(url);
	if (!res.ok) throw new Error(`Download failed: ${res.status} ${res.statusText}`);
	const bytes = Buffer.from(await res.arrayBuffer());
	const sha = createHash('sha256').update(bytes).digest('hex');
	if (sha !== TLA_SHA256) throw new Error(`tla2tools.jar SHA-256 mismatch: ${sha}`);
	fs.mkdirSync(path.dirname(jar), { recursive: true });
	fs.writeFileSync(jar, bytes);
}

let ok = true;
for (const { invariant, expected } of checks) {
	const tlc = spawnSync(
		'java',
		[
			'-XX:+UseParallelGC',
			'-cp',
			jar,
			'tlc2.TLC',
			'-workers',
			'auto',
			'-cleanup',
			'-metadir',
			path.join(os.tmpdir(), 'tlc-image-deletion'),
			'-config',
			`${invariant}.cfg`,
			'ImageDeletion.tla',
		],
		{ cwd: here, encoding: 'utf8' },
	);
	const out = `${tlc.stdout}${tlc.stderr}`;
	const actual = out.includes('No error has been found')
		? 'pass'
		: out.includes(`Invariant ${invariant} is violated`)
			? 'fail'
			: 'error';
	const matches = actual === expected;
	ok &&= matches;
	console.log(`${matches ? 'OK  ' : 'BAD '} ${invariant}: ${actual} (expected ${expected})`);
	if (!matches) console.log(out);
}
process.exit(ok ? 0 : 1);
