//! Isolated portability probe. The rule is first-party and fixed at build time.
use wasmi::{Config, Engine, Linker, Module, Store, StoreLimitsBuilder};

const RULE: &[u8] = include_bytes!("../build/rule.wasm");

fn run(impact: i32, probability: i32, fuel: u64) -> Result<i32, wasmi::Error> {
    let mut config = Config::default();
    config.consume_fuel(true);
    let engine = Engine::new(&config);
    let module = Module::new(&engine, RULE)?;
    let limits = StoreLimitsBuilder::new()
        .instances(1)
        .memories(1)
        .memory_size(65_536)
        .tables(0)
        .trap_on_grow_failure(true)
        .build();
    let mut store = Store::new(&engine, limits);
    store.limiter(|limits| limits);
    store.set_fuel(fuel)?;
    // No WASI, file system, sockets, or other host imports.
    let instance = Linker::new(&engine).instantiate_and_start(&mut store, &module)?;
    instance
        .get_typed_func::<(i32, i32), i32>(&store, "score")?
        .call(&mut store, (impact, probability))
}

/// C ABI for a mobile application. -1 is invalid input, -2 is a rule failure.
#[no_mangle]
pub extern "C" fn oa_score(impact: i32, probability: i32) -> i32 {
    if !(1..=5).contains(&impact) || !(1..=5).contains(&probability) {
        return -1;
    }
    match run(impact, probability, 1_000) {
        Ok(score @ 1..=25) => score,
        _ => -2,
    }
}

#[cfg(target_os = "android")]
#[no_mangle]
pub extern "system" fn Java_dev_looopmax_onagents_probe_ProbeActivity_score(
    _env: *mut std::ffi::c_void,
    _class: *mut std::ffi::c_void,
    impact: i32,
    probability: i32,
) -> i32 {
    oa_score(impact, probability)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn scores_match_the_reference() {
        for a in 1..=5 {
            for b in 1..=5 {
                assert_eq!(oa_score(a, b), a * b);
            }
        }
    }

    #[test]
    fn invalid_inputs_are_rejected_before_calling_the_guest() {
        for input in [-1, 0, 6, i32::MAX] {
            assert_eq!(oa_score(input, 1), -1);
            assert_eq!(oa_score(1, input), -1);
        }
    }

    #[test]
    fn zero_fuel_stops_the_rule() {
        assert!(run(4, 3, 0).is_err());
    }
}
