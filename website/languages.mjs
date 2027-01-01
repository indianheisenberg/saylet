// Writes the language list in public/index.html from what the apps offer. Run: node website/languages.mjs
import fs from 'node:fs';
const page = new URL('public/index.html', import.meta.url);
const catalog = fs.readFileSync(new URL('../core/src/catalog.rs', import.meta.url), 'utf8').split('LANGUAGES')[1];
const core = fs.readFileSync(new URL('../core/src/lib.rs', import.meta.url), 'utf8');
const offered = ['BUILT_IN', 'MORE'].flatMap(list => [...core.match(new RegExp(`const ${list}:[^=]*= &\\[([^]*?)\\]`))[1].matchAll(/"(\w+)"/g)].map(m => m[1]));
const own = { id: 'Bahasa Indonesia' };
const rtl = ['ar', 'ur'];
const all = [...catalog.matchAll(/\("(\w+)", "([^"]+)", /g)].filter(l => offered.includes(l[1]));
if (all.length !== offered.length) throw new Error('an offered language is missing from the catalog');
const items = all.map(([, code, name]) => {
  const native = own[code] ?? new Intl.DisplayNames([code], { type: 'language' }).of(code);
  const same = native.toLowerCase() === name.toLowerCase();
  return `      <li>${name}${same ? '' : `<small lang="${code}"${rtl.includes(code) ? ' dir="rtl" style="text-align:left"' : ''}>${native}</small>`}</li>`;
});
const html = fs.readFileSync(page, 'utf8')
  .replace(/(<!-- languages:start -->\n)[^]*?(<!-- languages:end -->)/, (_, a, b) => a + items.join('\n') + '\n' + b)
  .replace(/Speaks \d+ languages/, `Speaks ${all.length} languages`)
  .replace(/<b>\d+<\/b> languages/, `<b>${all.length}</b> languages`);
fs.writeFileSync(page, html);
console.log(`${all.length} languages`);
