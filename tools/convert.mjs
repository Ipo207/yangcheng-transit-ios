import fs from 'node:fs';
import path from 'node:path';
import { pathToFileURL } from 'node:url';
const src = process.argv[2];
const out = process.argv[3];
for (const name of ['metro', 'timetable', 'bus']) {
  const mod = await import(pathToFileURL(path.join(src, name + '.js')).href + '?t=' + Date.now());
  const json = JSON.stringify(mod.default, null, 1);
  fs.writeFileSync(path.join(out, name + '.json'), json, 'utf8');
  console.log(name + '.json', json.length, 'bytes', Array.isArray(mod.default.lines) ? mod.default.lines.length + ' lines' : Object.keys(mod.default.lines).length + ' timetable entries');
}
