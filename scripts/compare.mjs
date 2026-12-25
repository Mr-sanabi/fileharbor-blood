// node compare.mjs rust.json blood.json: compare two exports by path, ignoring node order and elapsed_seconds.
import { readFileSync } from 'node:fs';

const [first, second] = process.argv.slice(2).map(file => {
  const { nodes, elapsed_seconds, ...header } = JSON.parse(readFileSync(file, 'utf8'));
  const byPath = new Map(nodes.map(({ path, ...node }) => [path, node]));
  if (byPath.size !== nodes.length) throw new Error(`${file}: ${nodes.length - byPath.size} duplicate paths`);
  return { header, byPath };
});
const differences = [];
const compare = (where, a, b) => {
  for (const key of new Set([...Object.keys(a), ...Object.keys(b)]))
    if (a[key] !== b[key]) differences.push(`${where} ${key}: ${JSON.stringify(a[key])} != ${JSON.stringify(b[key])}`);
};
compare('<header>', first.header, second.header);
for (const [path, node] of first.byPath) {
  const other = second.byPath.get(path);
  if (other) compare(JSON.stringify(path), node, other);
  else differences.push(`only in first: ${JSON.stringify(path)}`);
}
for (const path of second.byPath.keys()) if (!first.byPath.has(path)) differences.push(`only in second: ${JSON.stringify(path)}`);
const count = test => [...first.byPath.values()].filter(test).length;
console.log(JSON.stringify({
  equal: differences.length === 0, differences: differences.length, nodes: [first.byPath.size, second.byPath.size], header: first.header,
  files: count(n => n.kind === 'file'), folders: count(n => n.kind === 'directory'),
  aliases: count(n => n.hardlink_alias), partial: count(n => n.partial), unknown_sizes: count(n => n.size === null),
}));
for (const line of differences.slice(0, 40)) console.log('  ' + line);
process.exit(differences.length ? 1 : 0);
