// Scenario runner over rusqlite (see ../PROTOCOL.md). Prints the canonical result stream.
use rusqlite::types::{Value, ValueRef};
use rusqlite::{ffi, params_from_iter, Connection, Error};
use std::collections::HashMap;
use std::io::Write;
use std::time::Duration;

fn hex(b: &[u8]) -> String {
    b.iter().map(|x| format!("{:02x}", x)).collect()
}

fn unhex(s: &str) -> Vec<u8> {
    (0..s.len() / 2)
        .map(|i| u8::from_str_radix(&s[2 * i..2 * i + 2], 16).unwrap())
        .collect()
}

fn unescape_sql(s: &str) -> String {
    let mut out = String::new();
    let mut it = s.chars().peekable();
    while let Some(c) = it.next() {
        if c == '\\' {
            match it.peek() {
                Some('n') => {
                    out.push('\n');
                    it.next();
                    continue;
                }
                Some('\\') => {
                    out.push('\\');
                    it.next();
                    continue;
                }
                _ => {}
            }
        }
        out.push(c);
    }
    out
}

fn parse_params(tokens: &[&str]) -> Vec<Value> {
    let mut out = Vec::new();
    for t in tokens {
        if t.is_empty() {
            continue;
        }
        if *t == "n" {
            out.push(Value::Null);
        } else if let Some(x) = t.strip_prefix("i:") {
            out.push(Value::Integer(x.parse::<i64>().unwrap()));
        } else if let Some(x) = t.strip_prefix("r:") {
            out.push(Value::Real(f64::from_bits(u64::from_str_radix(x, 16).unwrap())));
        } else if let Some(x) = t.strip_prefix("t:") {
            out.push(Value::Text(String::from_utf8(unhex(x)).unwrap()));
        } else if let Some(x) = t.strip_prefix("b:") {
            out.push(Value::Blob(unhex(x)));
        }
    }
    out
}

fn show(v: ValueRef) -> String {
    match v {
        ValueRef::Null => "N".to_string(),
        ValueRef::Integer(i) => format!("I:{}", i),
        ValueRef::Real(r) => format!("R:{:016x}", r.to_bits()),
        ValueRef::Text(t) => format!("T:{}", hex(t)),
        ValueRef::Blob(b) => format!("B:{}", hex(b)),
    }
}

fn report(out: &mut impl Write, e: &Error) {
    match e {
        Error::SqliteFailure(f, msg) => {
            let ext: i32 = f.extended_code.get();
            let m = match msg {
                Some(m) => m.clone(),
                None => String::new(),
            };
            writeln!(out, "ERR {} {}", ext & 0xff, ext).unwrap();
            writeln!(out, "MSG {}", hex(m.as_bytes())).unwrap();
        }
        Error::SqlInputError { error, msg, .. } => {
            let ext: i32 = error.extended_code.get();
            writeln!(out, "ERR {} {}", ext & 0xff, ext).unwrap();
            writeln!(out, "MSG {}", hex(msg.as_bytes())).unwrap();
        }
        other => {
            writeln!(out, "ERR 0 0").unwrap();
            writeln!(out, "MSG {}", hex(other.to_string().as_bytes())).unwrap();
        }
    }
}

// run a statement to completion, discarding rows; the number of rows changed
fn run(conn: &Connection, sql: &str, params: Vec<Value>) -> Result<(), Error> {
    let mut stmt = conn.prepare(sql)?;
    let mut rows = stmt.query(params_from_iter(params))?;
    while rows.next()?.is_some() {}
    Ok(())
}

fn main() {
    let path = std::env::args().last().unwrap();
    let text = std::fs::read_to_string(path).unwrap();
    let stdout = std::io::stdout();
    let mut out = std::io::BufWriter::new(stdout.lock());
    let mut conns: HashMap<String, Connection> = HashMap::new();
    let mut cur = String::new();
    for raw in text.split('\n') {
        let line = raw.trim_end_matches('\r');
        if line.is_empty() || line.starts_with('#') {
            continue;
        }
        let (cmd, rest) = match line.find(' ') {
            Some(i) => (&line[..i], &line[i + 1..]),
            None => (line, ""),
        };
        match cmd {
            "OPEN" => {
                let parts: Vec<&str> = rest.split(' ').collect();
                match Connection::open(parts[1]) {
                    Ok(c) => {
                        conns.insert(parts[0].to_string(), c);
                        cur = parts[0].to_string();
                        writeln!(out, "OPENED").unwrap();
                    }
                    Err(e) => report(&mut out, &e),
                }
                continue;
            }
            "USE" => {
                cur = rest.to_string();
                continue;
            }
            "CLOSE" => {
                let c = conns.remove(rest).unwrap();
                c.close().map_err(|(_, e)| e).unwrap();
                writeln!(out, "CLOSED").unwrap();
                continue;
            }
            "TIMEOUT" => {
                conns[&cur].busy_timeout(Duration::from_millis(rest.parse().unwrap())).unwrap();
                continue;
            }
            _ => {}
        }
        let (sql, tokens): (&str, Vec<&str>) = match rest.find(" ||| ") {
            Some(i) => (&rest[..i], rest[i + 5..].split(' ').collect()),
            None => (rest, Vec::new()),
        };
        let sql_owned = unescape_sql(sql);
        let sql: &str = &sql_owned;
        let params = parse_params(&tokens);
        let conn = &conns[&cur];
        match cmd {
            "BATCH" => match conn.execute_batch(sql) {
                Ok(()) => writeln!(out, "OK").unwrap(),
                Err(e) => report(&mut out, &e),
            },
            "EXEC" => match run(conn, sql, params) {
                Ok(()) => writeln!(out, "OK").unwrap(),
                Err(e) => report(&mut out, &e),
            },
            "DML" => match run(conn, sql, params) {
                Ok(()) => writeln!(
                    out,
                    "OK changes={} rowid={}",
                    conn.changes(),
                    conn.last_insert_rowid()
                )
                .unwrap(),
                Err(e) => report(&mut out, &e),
            },
            "QUERY" => {
                let mut stmt = match conn.prepare(sql) {
                    Ok(s) => s,
                    Err(e) => {
                        report(&mut out, &e);
                        continue;
                    }
                };
                let names: Vec<String> = stmt.column_names().into_iter().map(|n| hex(n.as_bytes())).collect();
                writeln!(out, "COLS {}", names.join(" ")).unwrap();
                let ncols = names.len();
                let mut rows = match stmt.query(params_from_iter(params)) {
                    Ok(r) => r,
                    Err(e) => {
                        writeln!(out, "END 0").unwrap();
                        report(&mut out, &e);
                        continue;
                    }
                };
                let mut count = 0;
                loop {
                    match rows.next() {
                        Ok(Some(row)) => {
                            let vals: Vec<String> =
                                (0..ncols).map(|j| show(row.get_ref(j).unwrap())).collect();
                            writeln!(out, "ROW {}", vals.join(" ")).unwrap();
                            count += 1;
                        }
                        Ok(None) => {
                            writeln!(out, "END {}", count).unwrap();
                            break;
                        }
                        Err(e) => {
                            writeln!(out, "END {}", count).unwrap();
                            report(&mut out, &e);
                            break;
                        }
                    }
                }
            }
            _ => panic!("unknown command {}", cmd),
        }
    }
    let _ = ffi::SQLITE_OK;
    out.flush().unwrap();
}
