import { copyFileSync, existsSync, mkdirSync, readdirSync, unlinkSync } from 'node:fs';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

const here = dirname(fileURLToPath(import.meta.url));
const appDir = resolve(here, '..');
const rootDir = resolve(appDir, '..', '..');
const srcDir = join(appDir, 'src');
const outDir = join(rootDir, 'supabase', 'functions', 'coordinator');

mkdirSync(outDir, { recursive: true });
const files = readdirSync(srcDir).filter((name) => name.endsWith('.ts')).sort();
if (existsSync(outDir)) {
  for (const name of readdirSync(outDir).filter((name) => name.endsWith('.ts'))) {
    if (!files.includes(name)) unlinkSync(join(outDir, name));
  }
}
for (const name of files) {
  copyFileSync(join(srcDir, name), join(outDir, name));
}
console.log(`Synced ${files.length} files to supabase/functions/coordinator`);
