// Scenario runner over database/sql + modernc.org/sqlite (see ../PROTOCOL.md).
// Prints the canonical result stream.
package main

import (
	"bufio"
	"context"
	"database/sql"
	"encoding/hex"
	"errors"
	"fmt"
	"math"
	"os"
	"strconv"
	"strings"

	"modernc.org/sqlite"
	_ "modernc.org/sqlite"
)

func hx(b []byte) string { return hex.EncodeToString(b) }

func unescapeSQL(s string) string {
	var b strings.Builder
	for i := 0; i < len(s); i++ {
		if s[i] == '\\' && i+1 < len(s) {
			if s[i+1] == 'n' {
				b.WriteByte('\n')
				i++
				continue
			}
			if s[i+1] == '\\' {
				b.WriteByte('\\')
				i++
				continue
			}
		}
		b.WriteByte(s[i])
	}
	return b.String()
}

func parseParams(tokens []string) []any {
	var out []any
	for _, t := range tokens {
		switch {
		case t == "":
		case t == "n":
			out = append(out, nil)
		case strings.HasPrefix(t, "i:"):
			v, err := strconv.ParseInt(t[2:], 10, 64)
			if err != nil {
				panic(err)
			}
			out = append(out, v)
		case strings.HasPrefix(t, "r:"):
			v, err := strconv.ParseUint(t[2:], 16, 64)
			if err != nil {
				panic(err)
			}
			out = append(out, math.Float64frombits(v))
		case strings.HasPrefix(t, "t:"):
			b, _ := hex.DecodeString(t[2:])
			out = append(out, string(b))
		case strings.HasPrefix(t, "b:"):
			b, _ := hex.DecodeString(t[2:])
			if b == nil {
				b = []byte{}
			}
			out = append(out, b)
		}
	}
	return out
}

func show(v any) string {
	switch x := v.(type) {
	case nil:
		return "N"
	case int64:
		return fmt.Sprintf("I:%d", x)
	case float64:
		return fmt.Sprintf("R:%016x", math.Float64bits(x))
	case string:
		return "T:" + hx([]byte(x))
	case []byte:
		return "B:" + hx(x)
	}
	return fmt.Sprintf("?:%T", v)
}

// modernc reports "<message> (<code>)" with the extended code; Code() is that code.
func report(w *bufio.Writer, err error) {
	var se *sqlite.Error
	if errors.As(err, &se) {
		ext := se.Code()
		msg := se.Error()
		// "<errmsg> (<code>)", possibly with a "constraint failed: " style prefix before the errmsg
		if i := strings.LastIndex(msg, " ("); i >= 0 {
			msg = msg[:i]
		}
		msg = strings.TrimPrefix(msg, "constraint failed: ")
		fmt.Fprintf(w, "ERR %d %d\n", ext&0xff, ext)
		fmt.Fprintf(w, "MSG %s\n", hx([]byte(msg)))
		return
	}
	fmt.Fprintf(w, "ERR 0 0\n")
	fmt.Fprintf(w, "MSG %s\n", hx([]byte(err.Error())))
}

func main() {
	path := os.Args[len(os.Args)-1]
	data, err := os.ReadFile(path)
	if err != nil {
		panic(err)
	}
	w := bufio.NewWriter(os.Stdout)
	defer w.Flush()
	ctx := context.Background()
	dbs := map[string]*sql.DB{}
	conns := map[string]*sql.Conn{}
	cur := ""
	for _, line := range strings.Split(string(data), "\n") {
		line = strings.TrimSuffix(line, "\r")
		if line == "" || strings.HasPrefix(line, "#") {
			continue
		}
		cmd, rest := line, ""
		if i := strings.Index(line, " "); i >= 0 {
			cmd, rest = line[:i], line[i+1:]
		}
		switch cmd {
		case "OPEN":
			parts := strings.Split(rest, " ")
			db, err := sql.Open("sqlite", parts[1])
			if err == nil {
				var c *sql.Conn
				c, err = db.Conn(ctx)
				if err == nil {
					dbs[parts[0]] = db
					conns[parts[0]] = c
					cur = parts[0]
					fmt.Fprintln(w, "OPENED")
					continue
				}
			}
			report(w, err)
			continue
		case "USE":
			cur = rest
			continue
		case "CLOSE":
			conns[rest].Close()
			dbs[rest].Close()
			delete(conns, rest)
			delete(dbs, rest)
			fmt.Fprintln(w, "CLOSED")
			continue
		case "TIMEOUT":
			if _, err := conns[cur].ExecContext(ctx, "PRAGMA busy_timeout = "+rest); err != nil {
				panic(err)
			}
			continue
		}
		q, tokens := rest, []string(nil)
		if i := strings.Index(rest, " ||| "); i >= 0 {
			q, tokens = rest[:i], strings.Split(rest[i+5:], " ")
		}
		q = unescapeSQL(q)
		params := parseParams(tokens)
		c := conns[cur]
		switch cmd {
		case "BATCH":
			if _, err := c.ExecContext(ctx, q); err != nil {
				report(w, err)
			} else {
				fmt.Fprintln(w, "OK")
			}
		case "EXEC", "DML":
			rows, err := c.QueryContext(ctx, q, params...)
			if err == nil {
				for rows.Next() {
				}
				err = rows.Err()
				rows.Close()
			}
			if err != nil {
				report(w, err)
				continue
			}
			if cmd == "EXEC" {
				fmt.Fprintln(w, "OK")
				continue
			}
			var changes, rowid int64
			if err := c.QueryRowContext(ctx, "SELECT changes(), last_insert_rowid()").Scan(&changes, &rowid); err != nil {
				panic(err)
			}
			fmt.Fprintf(w, "OK changes=%d rowid=%d\n", changes, rowid)
		case "QUERY":
			rows, err := c.QueryContext(ctx, q, params...)
			if err != nil {
				report(w, err)
				continue
			}
			cols, _ := rows.Columns()
			names := make([]string, len(cols))
			for i, n := range cols {
				names[i] = hx([]byte(n))
			}
			fmt.Fprintf(w, "COLS %s\n", strings.Join(names, " "))
			count := 0
			for rows.Next() {
				vals := make([]any, len(cols))
				ptrs := make([]any, len(cols))
				for i := range vals {
					ptrs[i] = &vals[i]
				}
				if err := rows.Scan(ptrs...); err != nil {
					panic(err)
				}
				parts := make([]string, len(cols))
				for i, v := range vals {
					parts[i] = show(v)
				}
				fmt.Fprintf(w, "ROW %s\n", strings.Join(parts, " "))
				count++
			}
			fmt.Fprintf(w, "END %d\n", count)
			if err := rows.Err(); err != nil {
				report(w, err)
			}
			rows.Close()
		default:
			panic("unknown command " + cmd)
		}
	}
}
