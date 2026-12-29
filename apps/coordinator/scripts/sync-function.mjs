import { copyFileSync, mkdirSync, readdirSync } from 'node:fs';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

const here = dirname(fileURLToPath(import.meta.url));
const appDir = resolve(here, '..');
const rootDir = resolve(appDir, '..', '..');
const srcDir = join(appDir, 'src');
const outDir = join(rootDir, 'supabase', 'functions', 'coordinator');

mkdirSync(outDir, { recursive: true });
const files = readdirSync(srcDir).filter((name) => name.endsWith('.ts')).sort();
for (const name of files) {
  copyFileSync(join(srcDir, name), join(outDir, name));
}
console.log(`Synced ${files.length} files to supabase/functions/coordinator`);
