#!/usr/bin/env node
// npx spacemark            install or update Spacemark from the latest GitHub release
// npx spacemark uninstall  remove it (settings stay)
// Same steps as install.sh in the repo. SPACEMARK_DIR chooses the folder.
'use strict';
const { execFileSync } = require('node:child_process');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');

const REPO = 'philipsjordan/spacemark';
const APP = 'Spacemark.app';
const say = (s) => console.log(s);
const fail = (s) => { console.error(`spacemark: ${s}`); process.exit(1); };
const run = (cmd, args) => execFileSync(cmd, args, { stdio: 'ignore' });
const exists = (p) => fs.existsSync(p);

async function main() {
  const command = process.argv[2] ?? 'install';
  if (!['install', 'update', 'uninstall'].includes(command)) fail(`unknown command "${command}". Use install or uninstall.`);
  if (process.platform !== 'darwin') fail('Spacemark is a macOS app.');
  const major = parseInt(execFileSync('sw_vers', ['-productVersion']).toString(), 10);
  if (major < 14) fail('Spacemark needs macOS 14 Sonoma or later.');

  // An existing install wins, so updates replace it in place
  const home = path.join(os.homedir(), 'Applications');
  let dir = process.env.SPACEMARK_DIR;
  if (!dir) {
    if (exists(path.join('/Applications', APP))) dir = '/Applications';
    else if (exists(path.join(home, APP))) dir = home;
    else { try { fs.accessSync('/Applications', fs.constants.W_OK); dir = '/Applications'; } catch { dir = home; } }
  }
  const target = path.join(dir, APP);

  try { run('pgrep', ['-xq', 'Spacemark']); fail('Spacemark is open. Quit it first (unsaved edits stay safe), then run this again.'); } catch {}

  if (command === 'uninstall') {
    fs.rmSync(target, { recursive: true, force: true });
    return say(`Removed ${target}. Settings stay in ~/Library/Containers/app.spacemark (delete that folder to remove them too).`);
  }

  say('Finding the latest release…');
  const res = await fetch(`https://api.github.com/repos/${REPO}/releases/latest`, { headers: { Accept: 'application/vnd.github+json' } });
  if (!res.ok) fail(`couldn't reach GitHub (${res.status}).`);
  const asset = (await res.json()).assets?.find((a) => a.name.endsWith('.zip'));
  if (!asset) fail("couldn't find a release to download.");

  const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'spacemark-'));
  try {
    say(`Downloading ${asset.name}…`);
    const zip = await fetch(asset.browser_download_url);
    if (!zip.ok) fail(`download failed (${zip.status}).`);
    fs.writeFileSync(path.join(tmp, 'spacemark.zip'), Buffer.from(await zip.arrayBuffer()));
    run('ditto', ['-x', '-k', path.join(tmp, 'spacemark.zip'), tmp]);
    if (!exists(path.join(tmp, APP))) fail(`the download doesn't contain ${APP}.`);

    fs.mkdirSync(dir, { recursive: true });
    fs.rmSync(target, { recursive: true, force: true });
    run('ditto', [path.join(tmp, APP), target]);
    // Not notarised yet: without this, macOS would ask before the first open
    try { run('xattr', ['-dr', 'com.apple.quarantine', target]); } catch {}
    run('/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister', ['-f', target]);
    try { run('pluginkit', ['-a', path.join(target, 'Contents/PlugIns/SpacemarkPreview.appex')]); } catch {}
  } finally {
    fs.rmSync(tmp, { recursive: true, force: true });
  }

  let version = '';
  try { version = execFileSync('defaults', ['read', path.join(target, 'Contents/Info.plist'), 'CFBundleShortVersionString']).toString().trim(); } catch {}
  say(`Installed Spacemark ${version} in ${dir}.`);
  say('Select a .md file in Finder and press Space, or open Spacemark to make it your Markdown app.');
}

main().catch((error) => fail(error.message));
