// node verify-fixture.mjs: check the exports of both scanners against sizes reported by Windows (no admin rights needed).
import { readFileSync, readdirSync, statSync } from 'node:fs';
import { join, relative } from 'node:path';

const out = join(import.meta.dirname, '..', 'out');
const volumes = JSON.parse(readFileSync(join(out, 'volumes.json'), 'utf8'));
let failed = false;
for (const name of ['small', 'large']) for (const version of ['rust', 'blood']) {
  const nodes = new Map(JSON.parse(readFileSync(join(out, `${name}-${version}.json`), 'utf8')).nodes.map(n => [n.path, n]));
  let files = 0, unreadable = 0, unnamed = 0;
  const problems = [];
  const walk = folder => {
    let entries;
    try { entries = readdirSync(folder, { withFileTypes: true }); } catch { unreadable++; return; }
    for (const entry of entries) {
      const full = join(folder, entry.name), path = relative(volumes[name], full);
      // Scanners do not follow a junction: it stays in the tree as an empty, incomplete folder.
      if (entry.isSymbolicLink()) {
        const link = nodes.get(path);
        if (!link || link.size !== 0 || link.files !== 0 || !link.partial) problems.push(`junction: ${path}`);
        continue;
      }
      // Node replaces unpaired surrogates in names, so such a file cannot be looked up here.
      if (entry.name.includes("\ufffd")) { unnamed++; continue; }
      const node = nodes.get(path);
      if (!node) { problems.push(`missing: ${JSON.stringify(path)}`); continue; }
      if (entry.isDirectory()) { walk(full); continue; }
      files++;
      const size = statSync(full).size;
      if (node.size !== size) problems.push(`${JSON.stringify(path)}: ${node.size} != ${size}`);
    }
  };
  walk(volumes[name]);
  console.log(`${name} ${version}: ${files} files checked, ${unreadable} folders unreadable, ${unnamed} names not checkable, ${problems.length} problems`);
  for (const line of problems.slice(0, 10)) console.log('  ' + line);
  failed ||= problems.length > 0;
}
process.exit(failed ? 1 : 0);
