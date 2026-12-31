// Writes the language list in public/index.html from core/src/catalog.rs. Run: node website/languages.mjs
import fs from 'node:fs';
const page = new URL('public/index.html', import.meta.url);
const catalog = fs.readFileSync(new URL('../core/src/catalog.rs', import.meta.url), 'utf8').split('LANGUAGES')[1];
const own = { id: 'Bahasa Indonesia', ms: 'Bahasa Melayu', ku: 'kurdî' };
const rtl = ['ar', 'fa', 'he', 'ur'];
const all = [...catalog.matchAll(/\("(\w+)", "([^"]+)", /g)];
const items = all.map(([, code, name]) => {
  const native = own[code] ?? new Intl.DisplayNames([code], { type: 'language' }).of(code);
  const same = native.toLowerCase() === name.toLowerCase();
  return `      <li>${name}${same ? '' : `<small lang="${code}"${rtl.includes(code) ? ' dir="rtl" style="text-align:left"' : ''}>${native}</small>`}</li>`;
});
const html = fs.readFileSync(page, 'utf8')
  .replace(/(<!-- languages:start -->\n)[^]*?(<!-- languages:end -->)/, (_, a, b) => a + items.join('\n') + '\n' + b)
  .replace(/Speaks \d+ languages/, `Speaks ${all.length} languages`);
fs.writeFileSync(page, html);
console.log(`${all.length} languages`);
