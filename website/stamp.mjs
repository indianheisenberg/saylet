// Adds a version to every stylesheet and script address, so that a browser never pairs a new page with an old file it
// kept. The workflow runs this on its own copy just before publishing: node website/stamp.mjs <version>
import { readFileSync, writeFileSync } from 'node:fs';

const version = process.argv[2];
if (!/^\w+$/.test(version ?? '')) throw new Error('Give a version');
const expected = { 'index.html': ['style.css', 'site.js'], 'privacy.html': ['style.css'], 'site.js': ['engine.js', 'mic.js', 'motion/motion.js'] };
for (const [name, files] of Object.entries(expected)) {
  const path = new URL(`public/${name}`, import.meta.url);
  let text = readFileSync(path, 'utf8');
  for (const file of files) {
    const next = text.replaceAll(new RegExp(`(["'])((?:\\./)?${file.replace('.', '\\.')})\\1`, 'g'), `$1$2?v=${version}$1`);
    if (next === text) throw new Error(`${name} doesn't load ${file}`);
    text = next;
  }
  writeFileSync(path, text);
}
