// LightweightSQLite.swift
// A minimal, type-safe SQLite wrapper using the system SQLite3 C API.
//
// Most projects reach for GRDB or SQLite.swift immediately. Those are great
// libraries — but if you want zero dependencies, understand what's underneath,
// or just need simple read/write without an ORM, this is all you need.
//
// What this gives you:
//   - WAL mode for better concurrent read performance
//   - A serial queue so you can call from any thread safely
//   - Prepared statements with typed parameter binding
//   - Row decoding via a simple closure
//   - Schema migrations with a version table
//
// What this intentionally omits:
//   - ORM / model mapping (add your own on top)
//   - Full-text search
//   - Encryption (pair with KeychainHelper + CryptoKit for that)
//
// Usage:
//   let db = try LightweightSQLite(path: "/path/to/db.sqlite")
//   try db.execute("CREATE TABLE IF NOT EXISTS notes (id TEXT, body TEXT)")
//   try db.insert("INSERT INTO notes VALUES (?, ?)", params: ["1", "hello"])
//   let rows = try db.query("SELECT * FROM notes") { stmt in
//       Row(id: stmt.string(0), body: stmt.string(1))
//   }
//
// No libraries. No dependencies. Drop this file into your project and use it.

import Foundation
import SQLite3

// MARK: - Errors

enum SQLiteError: Error, LocalizedError {
    case openFailed(String)
    case prepareFailed(String)
    case stepFailed(String)
    case migrationFailed(String)

    var errorDescription: String? {
        switch self {
        case .openFailed(let m):     return "SQLite open failed: \(m)"
        case .prepareFailed(let m):  return "SQLite prepare failed: \(m)"
        case .stepFailed(let m):     return "SQLite step failed: \(m)"
        case .migrationFailed(let m):return "SQLite migration failed: \(m)"
        }
    }
}

// MARK: - Statement (row decoder)

/// Wraps an `OpaquePointer` to a prepared statement and provides
/// typed column accessors. Passed into query closures.
struct SQLiteStatement {
    fileprivate let pointer: OpaquePointer

    func string(_ index: Int32) -> String? {
        sqlite3_column_text(pointer, index).map { String(cString: $0) }
    }
    func int(_ index: Int32) -> Int {
        Int(sqlite3_column_int64(pointer, index))
    }
    func double(_ index: Int32) -> Double {
        sqlite3_column_double(pointer, index)
    }
    func data(_ index: Int32) -> Data? {
        guard sqlite3_column_type(pointer, index) != SQLITE_NULL,
              let bytes = sqlite3_column_blob(pointer, index) else { return nil }
        return Data(bytes: bytes, count: Int(sqlite3_column_bytes(pointer, index)))
    }
    func isNull(_ index: Int32) -> Bool {
        sqlite3_column_type(pointer, index) == SQLITE_NULL
    }
}

// MARK: - Parameter (value binder)

/// Type-safe parameter for use in INSERT / UPDATE statements.
enum SQLiteParam {
    case text(String)
    case int(Int)
    case double(Double)
    case data(Data)
    case null

    // Convenience initialisers
    static func text(_ v: String?)  -> SQLiteParam { v.map { .text($0) }   ?? .null }
    static func int(_ v: Int?)      -> SQLiteParam { v.map { .int($0) }    ?? .null }
    static func double(_ v: Double?) -> SQLiteParam { v.map { .double($0) } ?? .null }
    static func data(_ v: Data?)    -> SQLiteParam { v.map { .data($0) }   ?? .null }
}

// MARK: - LightweightSQLite

final class LightweightSQLite {

    private var db: OpaquePointer?

    /// All SQLite operations run on this serial queue, making the wrapper
    /// thread-safe without you having to think about it.
    private let queue: DispatchQueue

    // MARK: - Init

    /// Opens (or creates) a SQLite database at the given path.
    /// Throws if the file cannot be opened.
    init(path: String, label: String = "com.sqlite.queue") throws {
        queue = DispatchQueue(label: label, qos: .utility)
        guard sqlite3_open(path, &db) == SQLITE_OK else {
            throw SQLiteError.openFailed(errorMessage())
        }
        // WAL mode: readers don't block writers and vice versa.
        // Almost always the right choice for app databases.
        sqlite3_exec(db, "PRAGMA journal_mode=WAL;", nil, nil, nil)
    }

    deinit { sqlite3_close(db) }

    // MARK: - Execute (no return value)

    /// Runs one or more SQL statements that don't return rows.
    /// Safe to use for CREATE TABLE, INSERT, UPDATE, DELETE, PRAGMA.
    func execute(_ sql: String) throws {
        try queue.sync {
            guard sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK else {
                throw SQLiteError.stepFailed(errorMessage())
            }
        }
    }

    // MARK: - Insert / Update / Delete with parameters

    /// Runs a single parameterised statement.
    /// Uses prepared statements — safe from SQL injection.
    @discardableResult
    func run(_ sql: String, params: [SQLiteParam] = []) throws -> Int {
        try queue.sync {
            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else {
                throw SQLiteError.prepareFailed(errorMessage())
            }
            defer { sqlite3_finalize(stmt) }

            bind(params, to: stmt)

            guard sqlite3_step(stmt) == SQLITE_DONE else {
                throw SQLiteError.stepFailed(errorMessage())
            }
            return Int(sqlite3_changes(db))
        }
    }

    // MARK: - Query (returns rows)

    /// Runs a SELECT and decodes each row using the provided closure.
    func query<T>(_ sql: String,
                  params: [SQLiteParam] = [],
                  decode: (SQLiteStatement) throws -> T) throws -> [T] {
        try queue.sync {
            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else {
                throw SQLiteError.prepareFailed(errorMessage())
            }
            defer { sqlite3_finalize(stmt) }

            bind(params, to: stmt)

            var results: [T] = []
            while sqlite3_step(stmt) == SQLITE_ROW {
                let row = SQLiteStatement(pointer: stmt!)
                results.append(try decode(row))
            }
            return results
        }
    }

    /// Convenience: returns the first matching row, or nil.
    func queryOne<T>(_ sql: String,
                     params: [SQLiteParam] = [],
                     decode: (SQLiteStatement) throws -> T) throws -> T? {
        try query(sql, params: params, decode: decode).first
    }

    // MARK: - Migrations

    /// Runs a list of migration SQL strings in order, tracking the current
    /// schema version in a `_migrations` table.
    /// Safe to call on every launch — already-applied migrations are skipped.
    func migrate(_ migrations: [String]) throws {
        try execute("""
            CREATE TABLE IF NOT EXISTS _migrations (
                version INTEGER PRIMARY KEY,
                applied_at REAL NOT NULL
            );
        """)

        let applied = (try? query("SELECT version FROM _migrations ORDER BY version;") {
            $0.int(0)
        }) ?? []
        let appliedSet = Set(applied)

        for (index, sql) in migrations.enumerated() {
            let version = index + 1
            guard !appliedSet.contains(version) else { continue }
            do {
                try execute(sql)
                try run("INSERT INTO _migrations (version, applied_at) VALUES (?, ?);",
                        params: [.int(version), .double(Date().timeIntervalSince1970)])
            } catch {
                throw SQLiteError.migrationFailed("Migration \(version) failed: \(error)")
            }
        }
    }

    // MARK: - Transactions

    /// Wraps a block in a BEGIN / COMMIT transaction.
    /// Automatically rolls back if the block throws.
    func transaction(_ block: () throws -> Void) throws {
        try execute("BEGIN;")
        do {
            try block()
            try execute("COMMIT;")
        } catch {
            try? execute("ROLLBACK;")
            throw error
        }
    }

    // MARK: - Helpers

    private func bind(_ params: [SQLiteParam], to stmt: OpaquePointer?) {
        for (i, param) in params.enumerated() {
            let idx = Int32(i + 1)
            switch param {
            case .text(let v):
                sqlite3_bind_text(stmt, idx, v, -1, SQLITE_TRANSIENT)
            case .int(let v):
                sqlite3_bind_int64(stmt, idx, Int64(v))
            case .double(let v):
                sqlite3_bind_double(stmt, idx, v)
            case .data(let v):
                v.withUnsafeBytes {
                    sqlite3_bind_blob(stmt, idx, $0.baseAddress, Int32(v.count), SQLITE_TRANSIENT)
                }
            case .null:
                sqlite3_bind_null(stmt, idx)
            }
        }
    }

    private func errorMessage() -> String {
        db.flatMap { String(cString: sqlite3_errmsg($0)) } ?? "unknown error"
    }
}

private let SQLITE_TRANSIENT = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
