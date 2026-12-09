import assert from 'node:assert/strict';
import { execFileSync, spawn } from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';

const ROOT = path.resolve(import.meta.dirname, '..');
const BIN = path.join(ROOT, '.build', 'debug', 'disklens');
const WEB_DIST = path.join(ROOT, 'web', 'dist');
const RULES = path.join(ROOT, 'rules', 'v1-registry.json');

function run(cmd, args, cwd = ROOT) {
  return execFileSync(cmd, args, { cwd, encoding: 'utf8' });
}

function writeZeroFilledFile(filePath, bytes) {
  fs.mkdirSync(path.dirname(filePath), { recursive: true });
  fs.writeFileSync(filePath, Buffer.alloc(bytes, 0x41));
}

async function waitForServer(url, timeoutMs = 10000) {
  const start = Date.now();
  while (Date.now() - start < timeoutMs) {
    try {
      const res = await fetch(`${url}/api/health`);
      if (res.ok) return;
    } catch {
      // retry
    }
    await new Promise((r) => setTimeout(r, 150));
  }
  throw new Error('Server did not become ready in time');
}

async function main() {
  console.log('1. Building Swift binary and Web UI...');
  run('swift', ['build'], ROOT);
  run('npm', ['run', 'build'], path.join(ROOT, 'web'));
  assert.ok(fs.existsSync(BIN), 'disklens binary missing');
  assert.ok(fs.existsSync(path.join(WEB_DIST, 'index.html')), 'web/dist/index.html missing');

  const sandbox = fs.mkdtempSync(path.join(os.tmpdir(), 'disklens-e2e-'));
  const dbPath = path.join(sandbox, 'history.sqlite');
  const appsDir = path.join(sandbox, 'Applications');
  const libDir = path.join(sandbox, 'Library');

  try {
    console.log('2. Creating realistic APFS sandbox at', sandbox);
    // Normal + APFS CoW clone + hard link
    const mediaOrig = path.join(sandbox, 'Projects', 'dataset.bin');
    writeZeroFilledFile(mediaOrig, 256 * 1024);
    run('/bin/cp', ['-c', mediaOrig, path.join(sandbox, 'Projects', 'dataset-clone.bin')]);
    fs.linkSync(mediaOrig, path.join(sandbox, 'Projects', 'dataset-hardlink.bin'));

    // Dev & AI bloat
    writeZeroFilledFile(path.join(libDir, 'Developer/Xcode/DerivedData/App-abc/Build.bin'), 512 * 1024);
    writeZeroFilledFile(path.join(sandbox, '.ollama/models/blobs/sha256-llama'), 1024 * 1024);
    writeZeroFilledFile(path.join(sandbox, '.npm/_cacache/tarball.tgz'), 128 * 1024);
    writeZeroFilledFile(path.join(libDir, 'Application Support/Cursor/Cache/index.db'), 256 * 1024);

    // Cloud-sync folder
    writeZeroFilledFile(path.join(libDir, 'Mobile Documents/com~apple~CloudDocs/Report.pdf'), 64 * 1024);

    // Mock installed app + matching cache + orphaned cache
    const demoPlistDir = path.join(appsDir, 'DemoApp.app/Contents');
    fs.mkdirSync(demoPlistDir, { recursive: true });
    fs.writeFileSync(
      path.join(demoPlistDir, 'Info.plist'),
      `<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>com.example.demo</string>
  <key>CFBundleName</key><string>DemoApp</string>
  <key>CFBundleShortVersionString</key><string>2.0.1</string>
</dict></plist>`
    );
    writeZeroFilledFile(path.join(libDir, 'Caches/com.example.demo/cache.bin'), 64 * 1024);
    writeZeroFilledFile(path.join(libDir, 'Caches/com.old.orphan/leftover.dat'), 128 * 1024);

    console.log('3. Testing CLI subcommands...');
    const rulesOut = JSON.parse(run(BIN, ['rules', '--rules', RULES, '--json']));
    assert.ok(rulesOut.length >= 25, 'Expected >= 25 rules');

    // First scan (records snapshot 1)
    const scan1 = JSON.parse(run(BIN, ['scan', sandbox, '--db-path', dbPath, '--rules', RULES, '--json']));
    assert.ok(scan1.summary.cloneSavingsBytes > 0, 'Expected APFS clone savings > 0');
    assert.ok(scan1.summary.hardLinkDedupeBytes > 0, 'Expected hard link dedupe > 0');
    assert.ok(scan1.categoryMatches.length >= 4, 'Expected >= 4 category matches');

    // Backdate snapshot 1 by 3 days in SQLite, grow .ollama, then scan again for Growth Diff
    run('sqlite3', [dbPath, `UPDATE snapshots SET created_at = created_at - 259200;`]);
    writeZeroFilledFile(path.join(sandbox, '.ollama/models/blobs/sha256-qwen'), 512 * 1024);
    run(BIN, ['scan', sandbox, '--db-path', dbPath, '--rules', RULES, '--json']);

    const diffOut = JSON.parse(run(BIN, ['diff', sandbox, '--window', '7d', '--db-path', dbPath, '--json']));
    assert.ok(diffOut.snapshotCount === 2, 'Expected 2 snapshots in diff');
    assert.ok(diffOut.totalDeltaBytes > 0, 'Expected positive growth delta');
    assert.ok(diffOut.entries.some((e) => e.name === '.ollama'), 'Expected .ollama in growth diff');

    const cleanDry = JSON.parse(run(BIN, ['clean', sandbox, '--dry-run', '--rules', RULES, '--json']));
    assert.ok(cleanDry.approvedActions.length >= 4, 'Expected approved clean actions');
    assert.ok(
      cleanDry.approvedActions.some((a) => a.kind === 'evict' && a.path.includes('Mobile Documents')),
      'Expected iCloud path to be steered to evict'
    );

    const orphansOut = JSON.parse(
      run(BIN, ['orphans', '--apps-dir', appsDir, '--library-dir', libDir, '--json'])
    );
    assert.equal(orphansOut.apps.length, 1);
    assert.equal(orphansOut.orphans.length, 1);
    assert.equal(orphansOut.orphans[0].bundleId, 'com.old.orphan');

    // Duplicate file test (true duplicate + APFS clone)
    const dupOrig = path.join(sandbox, 'Projects', 'dup-orig.bin');
    const dupCopy = path.join(sandbox, 'Projects', 'dup-copy.bin');
    writeZeroFilledFile(dupOrig, 64 * 1024);
    writeZeroFilledFile(dupCopy, 64 * 1024);
    const dupesOut = JSON.parse(run(BIN, ['dupes', sandbox, '--min-size', '4096', '--json']));
    assert.ok(dupesOut.groupCount >= 1, 'Expected at least 1 duplicate group');
    assert.ok(dupesOut.totalReclaimableBytes >= 64 * 1024, 'Expected reclaimable duplicate bytes');

    console.log('4. Starting disklens serve & running HTTP API E2E tests...');
    const port = 7429;
    const server = spawn(
      BIN,
      [
        'serve',
        '--port',
        String(port),
        '--root',
        sandbox,
        '--static',
        WEB_DIST,
        '--db-path',
        dbPath,
        '--rules',
        RULES,
        '--apps-dir',
        appsDir,
        '--library-dir',
        libDir
      ],
      { stdio: ['ignore', 'pipe', 'pipe'] }
    );

    try {
      const baseUrl = `http://127.0.0.1:${port}`;
      await waitForServer(baseUrl);

      // Static UI check
      const htmlRes = await fetch(baseUrl);
      assert.equal(htmlRes.status, 200);
      const html = await htmlRes.text();
      assert.ok(html.includes('<title>DiskLens'), 'Expected DiskLens HTML');

      // API endpoints
      const cfg = await (await fetch(`${baseUrl}/api/config`)).json();
      assert.equal(cfg.defaultRoot, sandbox);

      const vol = await (await fetch(`${baseUrl}/api/volume`)).json();
      assert.ok(vol.volumeTotalBytes > 0);

      const apiScan = await (
        await fetch(`${baseUrl}/api/scan`, {
          method: 'POST',
          headers: { 'Content-Type': 'application/json' },
          body: JSON.stringify({ path: sandbox })
        })
      ).json();
      assert.equal(apiScan.summary.rootPath, sandbox);

      const apiDiff = await (await fetch(`${baseUrl}/api/diff?window=7d&root=${encodeURIComponent(sandbox)}`)).json();
      assert.ok(apiDiff.entries.length > 0);

      const apiApps = await (await fetch(`${baseUrl}/api/apps`)).json();
      assert.equal(apiApps.apps.length, 1);
      assert.equal(apiApps.orphans.length, 1);

      const apiDupes = await (
        await fetch(`${baseUrl}/api/duplicates`, {
          method: 'POST',
          headers: { 'Content-Type': 'application/json' },
          body: JSON.stringify({ path: sandbox, minSizeBytes: 4096 })
        })
      ).json();
      assert.ok(apiDupes.groupCount >= 1, 'Expected duplicate group from /api/duplicates');

      // Dry-run with SIP block + cloud deletion block + valid cache
      const npmPath = path.join(sandbox, '.npm');
      const cloudFile = path.join(libDir, 'Mobile Documents/com~apple~CloudDocs/Report.pdf');
      const dryRun = await (
        await fetch(`${baseUrl}/api/collector/dry-run`, {
          method: 'POST',
          headers: { 'Content-Type': 'application/json' },
          body: JSON.stringify({
            skipTrash: false,
            actions: [
              { kind: 'delete', path: '/System/Library', label: 'SIP', estimatedBytes: 100 },
              { kind: 'trash', path: cloudFile, label: 'Cloud', estimatedBytes: 65536 },
              { kind: 'trash', path: npmPath, label: 'npm Cache', estimatedBytes: 131072 }
            ]
          })
        })
      ).json();
      assert.equal(dryRun.blockedActions.length, 2, 'SIP and cloud deletion must be blocked');
      assert.equal(dryRun.approvedActions.length, 1, 'npm cache should be approved');

      // Execute Skip-Trash permanent cleanup on .npm inside sandbox
      const execRes = await (
        await fetch(`${baseUrl}/api/collector/execute`, {
          method: 'POST',
          headers: { 'Content-Type': 'application/json' },
          body: JSON.stringify({
            skipTrash: true,
            confirmPermanentDelete: true,
            actions: dryRun.approvedActions
          })
        })
      ).json();
      assert.equal(execRes.succeededCount, 1);
      assert.ok(execRes.totalReclaimedBytes >= 128 * 1024);
      assert.ok(!fs.existsSync(npmPath), '.npm should be deleted after execution');

      console.log('ALL E2E CLI + HTTP API ASSERTIONS PASSED!');
    } finally {
      server.kill('SIGTERM');
    }
  } finally {
    fs.rmSync(sandbox, { recursive: true, force: true });
  }
}

main().catch((err) => {
  console.error('E2E FAILED:', err);
  process.exit(1);
});
