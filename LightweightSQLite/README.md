# LightweightSQLite

A minimal, type-safe SQLite wrapper for macOS and iOS using the system SQLite3 C API. Zero dependencies. One file.

---

## Why not GRDB or SQLite.swift?

Those are excellent libraries. Use them on large projects. But if you want:
- Zero external dependencies
- To understand what's actually happening under the hood
- A small utility app or framework where pulling in a library feels like overkill

...then 200 lines of straightforward C API wrapping is all you need.

The system SQLite3 is already linked into every macOS and iOS app. You're not adding anything — just using what's already there.

---

## Drop-in usage

Copy `LightweightSQLite.swift` into your project. Link against `libsqlite3` (already available in the macOS/iOS SDK — just add `sqlite3` to your linked libraries in Xcode if needed).

```swift
// Open or create a database
let db = try LightweightSQLite(path: "/path/to/app.sqlite")

// Run migrations on launch — safe to call every time, already-run migrations are skipped
try db.migrate([
    // Migration 1
    """
    CREATE TABLE notes (
        id   TEXT PRIMARY KEY,
        body TEXT NOT NULL,
        created_at REAL NOT NULL
    );
    """,
    // Migration 2 — added later
    "ALTER TABLE notes ADD COLUMN pinned INTEGER DEFAULT 0;"
])

// Insert
try db.run(
    "INSERT INTO notes (id, body, created_at) VALUES (?, ?, ?);",
    params: [.text(UUID().uuidString), .text("Hello"), .double(Date().timeIntervalSince1970)]
)

// Query
struct Note { let id: String; let body: String }

let notes = try db.query("SELECT id, body FROM notes ORDER BY created_at DESC;") { row in
    Note(id: row.string(0) ?? "", body: row.string(1) ?? "")
}

// Single row
let note = try db.queryOne("SELECT id, body FROM notes WHERE id = ?;",
                            params: [.text("some-id")]) { row in
    Note(id: row.string(0) ?? "", body: row.string(1) ?? "")
}

// Transaction
try db.transaction {
    try db.run("DELETE FROM notes WHERE pinned = 0;")
    try db.run("UPDATE notes SET body = ? WHERE id = ?;",
               params: [.text("updated"), .text("some-id")])
}
```

---

## Thread safety

All operations run on an internal serial `DispatchQueue`. You can call `run`, `query`, and `execute` from any thread — the wrapper handles serialisation.

---

## WAL mode

WAL (Write-Ahead Logging) is enabled automatically. This means:
- Readers don't block writers
- Writers don't block readers
- Much better performance for apps that read frequently

For almost every app database, WAL is the right choice.

---

## Migrations

Pass an ordered array of SQL strings to `migrate()`. The wrapper tracks which have been applied in a `_migrations` table. Call it on every launch — already-applied migrations are silently skipped.

```swift
// Safe to call every launch
try db.migrate([
    "CREATE TABLE ...",   // v1
    "ALTER TABLE ...",    // v2 — only runs once, when first deployed
])
```

---

## Parameter types

| Swift | SQLiteParam |
|---|---|
| `String` | `.text("hello")` |
| `String?` | `.text(optionalString)` |
| `Int` | `.int(42)` |
| `Double` / `Date` | `.double(value)` |
| `Data` | `.data(bytes)` |
| nil / NULL | `.null` |

---

## Requirements

- macOS 12+ / iOS 15+
- `libsqlite3` (included in Apple SDKs — no extra setup needed)
