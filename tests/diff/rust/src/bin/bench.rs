// Same operations as tests/benchmarks/bench.tg, over rusqlite. Prints "<phase> <ops> <microseconds> <checksum>".
use rusqlite::{params, Connection};
use std::time::Instant;

fn report(phase: &str, ops: i64, t0: Instant, sum: i64) {
    println!("{} {} {} {}", phase, ops, t0.elapsed().as_micros(), sum);
}

fn main() {
    let n: i64 = 100000;
    let db = Connection::open("tigr_sqlite_bench.db").unwrap();
    db.query_row("PRAGMA journal_mode = WAL", [], |_| Ok(())).unwrap();
    db.execute_batch("PRAGMA synchronous = NORMAL").unwrap();
    db.execute_batch(
        "CREATE TABLE kv(id INTEGER PRIMARY KEY, k TEXT NOT NULL, n INTEGER NOT NULL, d TEXT); CREATE UNIQUE INDEX kv_k ON kv(k)",
    )
    .unwrap();

    let mut ins = db.prepare("INSERT INTO kv(k, n, d) VALUES (?, ?, ?)").unwrap();
    let t0 = Instant::now();
    db.execute_batch("BEGIN").unwrap();
    for i in 1..=n {
        ins.execute(params![format!("key-{}", i), i * 7, format!("value-{}", i)]).unwrap();
    }
    db.execute_batch("COMMIT").unwrap();
    let s: i64 = db.query_row("SELECT sum(n) FROM kv", [], |r| r.get(0)).unwrap();
    report("insert_in_transaction", n, t0, s);

    let mut by_id = db.prepare("SELECT k, n, d FROM kv WHERE id = ?").unwrap();
    let mut sum: i64 = 0;
    let t0 = Instant::now();
    for i in 0..n {
        let mut rows = by_id.query(params![1 + (i * 7919) % n]).unwrap();
        if let Some(r) = rows.next().unwrap() {
            let k: String = r.get(0).unwrap();
            let v: i64 = r.get(1).unwrap();
            let d: String = r.get(2).unwrap();
            sum += v + k.len() as i64 + d.len() as i64;
        }
    }
    report("select_by_rowid", n, t0, sum);

    let mut by_key = db.prepare("SELECT n FROM kv WHERE k = ?").unwrap();
    sum = 0;
    let t0 = Instant::now();
    for i in 0..n / 2 {
        let mut rows = by_key.query(params![format!("key-{}", 1 + (i * 7919) % n)]).unwrap();
        if let Some(r) = rows.next().unwrap() {
            let v: i64 = r.get(0).unwrap();
            sum += v;
        }
    }
    report("select_by_key", n / 2, t0, sum);

    let t0 = Instant::now();
    for i in 1..=5000i64 {
        ins.execute(params![format!("auto-{}", i), i, "v"]).unwrap();
    }
    let s: i64 = db
        .query_row("SELECT sum(n) FROM kv WHERE k LIKE 'auto-%'", [], |r| r.get(0))
        .unwrap();
    report("insert_autocommit", 5000, t0, s);

    let mut scan = db.prepare("SELECT id, k, n, d FROM kv").unwrap();
    sum = 0;
    let t0 = Instant::now();
    let mut rows = scan.query([]).unwrap();
    let mut count: i64 = 0;
    while let Some(r) = rows.next().unwrap() {
        let id: i64 = r.get(0).unwrap();
        let k: String = r.get(1).unwrap();
        let v: i64 = r.get(2).unwrap();
        let d: String = r.get(3).unwrap();
        sum += id + v + k.len() as i64 + d.len() as i64;
        count += 1;
    }
    report("scan", count, t0, sum);
}
