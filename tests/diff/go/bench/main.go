// Same operations as tests/benchmarks/bench.tg, over database/sql + modernc.org/sqlite.
// Prints "<phase> <ops> <microseconds> <checksum>".
package main

import (
	"database/sql"
	"fmt"
	"time"

	_ "modernc.org/sqlite"
)

func report(phase string, ops int64, t0 time.Time, sum int64) {
	fmt.Printf("%s %d %d %d\n", phase, ops, time.Since(t0).Microseconds(), sum)
}

func must(err error) {
	if err != nil {
		panic(err)
	}
}

func main() {
	var n int64 = 100000
	db, err := sql.Open("sqlite", "tigr_sqlite_bench.db")
	must(err)
	defer db.Close()
	db.SetMaxOpenConns(1)
	var mode string
	must(db.QueryRow("PRAGMA journal_mode = WAL").Scan(&mode))
	_, err = db.Exec("PRAGMA synchronous = NORMAL")
	must(err)
	_, err = db.Exec("CREATE TABLE kv(id INTEGER PRIMARY KEY, k TEXT NOT NULL, n INTEGER NOT NULL, d TEXT); CREATE UNIQUE INDEX kv_k ON kv(k)")
	must(err)

	ins, err := db.Prepare("INSERT INTO kv(k, n, d) VALUES (?, ?, ?)")
	must(err)
	t0 := time.Now()
	_, err = db.Exec("BEGIN")
	must(err)
	for i := int64(1); i <= n; i++ {
		_, err = ins.Exec(fmt.Sprintf("key-%d", i), i*7, fmt.Sprintf("value-%d", i))
		must(err)
	}
	_, err = db.Exec("COMMIT")
	must(err)
	var s int64
	must(db.QueryRow("SELECT sum(n) FROM kv").Scan(&s))
	report("insert_in_transaction", n, t0, s)

	byID, err := db.Prepare("SELECT k, n, d FROM kv WHERE id = ?")
	must(err)
	var sum int64
	t0 = time.Now()
	for i := int64(0); i < n; i++ {
		var k, d string
		var v int64
		must(byID.QueryRow(1 + (i*7919)%n).Scan(&k, &v, &d))
		sum += v + int64(len(k)) + int64(len(d))
	}
	report("select_by_rowid", n, t0, sum)

	byKey, err := db.Prepare("SELECT n FROM kv WHERE k = ?")
	must(err)
	sum = 0
	t0 = time.Now()
	for i := int64(0); i < n/2; i++ {
		var v int64
		must(byKey.QueryRow(fmt.Sprintf("key-%d", 1+(i*7919)%n)).Scan(&v))
		sum += v
	}
	report("select_by_key", n/2, t0, sum)

	t0 = time.Now()
	for i := int64(1); i <= 5000; i++ {
		_, err = ins.Exec(fmt.Sprintf("auto-%d", i), i, "v")
		must(err)
	}
	must(db.QueryRow("SELECT sum(n) FROM kv WHERE k LIKE 'auto-%'").Scan(&s))
	report("insert_autocommit", 5000, t0, s)

	rows, err := db.Query("SELECT id, k, n, d FROM kv")
	must(err)
	sum = 0
	var count int64
	t0 = time.Now()
	for rows.Next() {
		var id, v int64
		var k, d string
		must(rows.Scan(&id, &k, &v, &d))
		sum += id + v + int64(len(k)) + int64(len(d))
		count++
	}
	must(rows.Err())
	rows.Close()
	report("scan", count, t0, sum)
}
