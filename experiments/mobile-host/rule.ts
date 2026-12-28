// AssemblyScript (a typed subset with Wasm numerics), not general TypeScript.
// The Rust caller validates the inputs. The guest has no host imports.
export function score(impact: i32, probability: i32): i32 {
  return impact * probability;
}
