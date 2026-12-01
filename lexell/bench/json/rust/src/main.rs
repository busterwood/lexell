use std::env;
use std::fs;
use std::time::Instant;
use serde::{Deserialize, Serialize};

#[derive(Deserialize, Serialize)]
struct Item {
    sku: String,
    qty: i64,
    price: f64,
}

#[derive(Deserialize, Serialize)]
struct Address {
    street: String,
    city: String,
    zip: String,
}

#[derive(Deserialize, Serialize)]
struct Record {
    id: i64,
    uuid: String,
    name: String,
    active: bool,
    score: f64,
    ratio: f64,
    balance: Option<i64>,
    address: Address,
    tags: Vec<String>,
    items: Vec<Item>,
    note: String,
}

fn best_of<T, F: FnMut() -> T>(reps: usize, mut f: F) -> (T, f64) {
    let mut best = f64::INFINITY;
    let mut out = None;
    for _ in 0..reps {
        let t0 = Instant::now();
        let r = f();
        let ms = t0.elapsed().as_secs_f64() * 1000.0;
        if ms < best {
            best = ms;
        }
        out = Some(r);
    }
    (out.unwrap(), best)
}

fn report(engine: &str, step: &str, size: usize, ms: f64) {
    println!("{engine} {step} {size} {ms:.2}");
}

fn main() {
    let args: Vec<String> = env::args().collect();
    let path = &args[1];
    let reps: usize = args.get(2).and_then(|s| s.parse().ok()).unwrap_or(5);
    let text = fs::read_to_string(path).expect("read");

    // 1. serde_json::Value (DOM)
    {
        let (v, t) = best_of(reps, || -> serde_json::Value {
            serde_json::from_str(&text).unwrap()
        });
        report("serde_json_dom", "parse", v.as_array().unwrap().len(), t);

        let (s, t) = best_of(reps, || serde_json::to_string(&v).unwrap());
        report("serde_json_dom", "compact", s.len(), t);

        let (s, t) = best_of(reps, || serde_json::to_string_pretty(&v).unwrap());
        report("serde_json_dom", "pretty", s.len(), t);

        let (q, t) = best_of(reps, || -> i64 {
            let mut sum = 0i64;
            for rec in v.as_array().unwrap() {
                if let Some(items) = rec.get("items").and_then(|x| x.as_array()) {
                    for it in items {
                        if let Some(q) = it.get("qty").and_then(|x| x.as_i64()) {
                            sum += q;
                        }
                    }
                }
            }
            sum
        });
        report("serde_json_dom", "query", q as usize, t);
    }

    // 2. serde_json typed struct
    {
        let (v, t) = best_of(reps, || -> Vec<Record> {
            serde_json::from_str(&text).unwrap()
        });
        report("serde_json_typed", "parse", v.len(), t);

        let (s, t) = best_of(reps, || serde_json::to_string(&v).unwrap());
        report("serde_json_typed", "compact", s.len(), t);

        let (s, t) = best_of(reps, || serde_json::to_string_pretty(&v).unwrap());
        report("serde_json_typed", "pretty", s.len(), t);

        let (q, t) = best_of(reps, || -> i64 {
            let mut sum = 0i64;
            for rec in &v {
                for it in &rec.items {
                    sum += it.qty;
                }
            }
            sum
        });
        report("serde_json_typed", "query", q as usize, t);
    }

    // 3. sonic-rs Value (AVX2 DOM)
    {
        use sonic_rs::JsonContainerTrait;
        use sonic_rs::JsonValueTrait;

        let (v, t) = best_of(reps, || -> sonic_rs::Value {
            sonic_rs::from_str(&text).unwrap()
        });
        report("sonic_rs_dom", "parse", v.as_array().unwrap().len(), t);

        let (s, t) = best_of(reps, || sonic_rs::to_string(&v).unwrap());
        report("sonic_rs_dom", "compact", s.len(), t);

        let (s, t) = best_of(reps, || sonic_rs::to_string_pretty(&v).unwrap());
        report("sonic_rs_dom", "pretty", s.len(), t);

        let (q, t) = best_of(reps, || -> i64 {
            let mut sum = 0i64;
            for rec in v.as_array().unwrap().iter() {
                if let Some(items) = rec.get("items").and_then(|x| x.as_array()) {
                    for it in items.iter() {
                        if let Some(q) = it.get("qty").and_then(|x| x.as_i64()) {
                            sum += q;
                        }
                    }
                }
            }
            sum
        });
        report("sonic_rs_dom", "query", q as usize, t);
    }

    // 4. sonic-rs typed struct (AVX2)
    {
        let (v, t) = best_of(reps, || -> Vec<Record> {
            sonic_rs::from_str(&text).unwrap()
        });
        report("sonic_rs_typed", "parse", v.len(), t);

        let (s, t) = best_of(reps, || sonic_rs::to_string(&v).unwrap());
        report("sonic_rs_typed", "compact", s.len(), t);

        let (s, t) = best_of(reps, || sonic_rs::to_string_pretty(&v).unwrap());
        report("sonic_rs_typed", "pretty", s.len(), t);

        let (q, t) = best_of(reps, || -> i64 {
            let mut sum = 0i64;
            for rec in &v {
                for it in &rec.items {
                    sum += it.qty;
                }
            }
            sum
        });
        report("sonic_rs_typed", "query", q as usize, t);
    }

    // 5. simd-json OwnedValue (AVX2 simdjson port; note: mutates input buffer in-place, so we clone buffer outside timing)
    {
        use simd_json::prelude::*;

        let mut bufs: Vec<Vec<u8>> = (0..reps).map(|_| text.as_bytes().to_vec()).collect();
        let mut best = f64::INFINITY;
        let mut last_v = None;
        for buf in &mut bufs {
            let t0 = Instant::now();
            let v = simd_json::to_owned_value(buf).unwrap();
            let ms = t0.elapsed().as_secs_f64() * 1000.0;
            if ms < best { best = ms; }
            last_v = Some(v);
        }
        let v = last_v.unwrap();
        report("simd_json_dom", "parse", v.try_as_array().unwrap().len(), best);

        let (s, t) = best_of(reps, || simd_json::to_string(&v).unwrap());
        report("simd_json_dom", "compact", s.len(), t);

        let (s, t) = best_of(reps, || simd_json::to_string_pretty(&v).unwrap());
        report("simd_json_dom", "pretty", s.len(), t);

        let (q, t) = best_of(reps, || -> i64 {
            let mut sum = 0i64;
            for rec in v.try_as_array().unwrap() {
                if let Some(items) = rec.get("items").and_then(|x| x.as_array()) {
                    for it in items {
                        if let Some(q) = it.get("qty").and_then(|x| x.as_i64()) {
                            sum += q;
                        }
                    }
                }
            }
            sum
        });
        report("simd_json_dom", "query", q as usize, t);
    }
}
