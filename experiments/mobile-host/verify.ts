// Ordinary TypeScript run by Bun. No network or installation on a user's phone.
const bytes = await Bun.file(import.meta.dir + "/build/rule.wasm").arrayBuffer();
const module = new WebAssembly.Module(bytes);
const imports = WebAssembly.Module.imports(module);
if (imports.length !== 0) throw Error("The rule must have no host imports");
const rule = new WebAssembly.Instance(module).exports.score as
  (impact: number, probability: number) => number;
for (let a = 1; a <= 5; a++) {
  for (let b = 1; b <= 5; b++) {
    if (rule(a, b) !== a * b) throw Error("Unexpected risk score");
  }
}
console.log(JSON.stringify({
  bun: Bun.version, platform: process.platform, arch: process.arch,
  imports: imports.length, cases: 25, score: rule(4, 3)
}));
