import Foundation
import SQLite3

private let SQLITE_TRANSIENT = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

// ── Model ─────────────────────────────────────────────────────────────────────

struct ClipboardItem: Identifiable, Sendable {
    let id: Int
    var content: String
    var contentType: String
    var createdAt: String
    var pinned: Bool
    var folderId: Int? = nil
}

struct Folder: Identifiable, Hashable, Sendable {
    let id: Int
    var name: String
}

// ── Store ─────────────────────────────────────────────────────────────────────

actor HistoryStore {
    static let shared = HistoryStore()

    private var db: OpaquePointer?

    private init() {
        let dir = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".cliprecall")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let path = dir.appendingPathComponent("history.db").path
        sqlite3_open(path, &db)
        sqlite3_exec(db, """
            CREATE TABLE IF NOT EXISTS items (
                id          INTEGER PRIMARY KEY AUTOINCREMENT,
                content     TEXT    NOT NULL,
                content_type TEXT   NOT NULL DEFAULT 'text',
                created_at  TEXT    NOT NULL,
                pinned      INTEGER NOT NULL DEFAULT 0
            );
            CREATE TABLE IF NOT EXISTS folders (
                id          INTEGER PRIMARY KEY AUTOINCREMENT,
                name        TEXT    NOT NULL,
                created_at  TEXT    NOT NULL
            );
        """, nil, nil, nil)
        // Migração: bancos antigos não têm items.folder_id — adiciona sem perder dados
        var info: OpaquePointer?
        var hasFolderColumn = false
        if sqlite3_prepare_v2(db, "PRAGMA table_info(items);", -1, &info, nil) == SQLITE_OK {
            while sqlite3_step(info) == SQLITE_ROW {
                if let name = sqlite3_column_text(info, 1), String(cString: name) == "folder_id" {
                    hasFolderColumn = true
                }
            }
            sqlite3_finalize(info)
        }
        if !hasFolderColumn {
            sqlite3_exec(db, "ALTER TABLE items ADD COLUMN folder_id INTEGER;", nil, nil, nil)
        }
    }

    // ── Write ─────────────────────────────────────────────────────────────────

    func addItem(content: String, contentType: String = "text") {
        // Dedup: ignora se igual ao item mais recente
        var check: OpaquePointer?
        if sqlite3_prepare_v2(db, "SELECT content FROM items ORDER BY id DESC LIMIT 1;",
                              -1, &check, nil) == SQLITE_OK {
            if sqlite3_step(check) == SQLITE_ROW,
               let ptr = sqlite3_column_text(check, 0),
               String(cString: ptr) == content {
                sqlite3_finalize(check)
                return
            }
            sqlite3_finalize(check)
        }

        let now = ISO8601DateFormatter().string(from: Date())
        var stmt: OpaquePointer?
        if sqlite3_prepare_v2(db,
            "INSERT INTO items (content, content_type, created_at) VALUES (?, ?, ?);",
            -1, &stmt, nil) == SQLITE_OK {
            sqlite3_bind_text(stmt, 1, content,     -1, SQLITE_TRANSIENT)
            sqlite3_bind_text(stmt, 2, contentType, -1, SQLITE_TRANSIENT)
            sqlite3_bind_text(stmt, 3, now,         -1, SQLITE_TRANSIENT)
            sqlite3_step(stmt)
            sqlite3_finalize(stmt)
        }
    }

    func deleteItem(id: Int) {
        var stmt: OpaquePointer?
        if sqlite3_prepare_v2(db, "DELETE FROM items WHERE id = ?;", -1, &stmt, nil) == SQLITE_OK {
            sqlite3_bind_int(stmt, 1, Int32(id))
            sqlite3_step(stmt)
            sqlite3_finalize(stmt)
        }
    }

    func togglePin(id: Int) -> ClipboardItem? {
        var stmt: OpaquePointer?
        if sqlite3_prepare_v2(db, "UPDATE items SET pinned = NOT pinned WHERE id = ?;",
                              -1, &stmt, nil) == SQLITE_OK {
            sqlite3_bind_int(stmt, 1, Int32(id))
            sqlite3_step(stmt)
            sqlite3_finalize(stmt)
        }
        return fetchOne(id: id)
    }

    func clearHistory() {
        // Itens em pastas são guardados de propósito — não somem ao limpar
        sqlite3_exec(db, "DELETE FROM items WHERE pinned = 0 AND folder_id IS NULL;", nil, nil, nil)
    }

    // ── Folders ───────────────────────────────────────────────────────────────

    func fetchFolders() -> [Folder] {
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, "SELECT id, name FROM folders ORDER BY id;",
                                 -1, &stmt, nil) == SQLITE_OK else { return [] }
        var result: [Folder] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            result.append(Folder(id: Int(sqlite3_column_int(stmt, 0)),
                                 name: String(cString: sqlite3_column_text(stmt, 1))))
        }
        sqlite3_finalize(stmt)
        return result
    }

    func createFolder(name: String) -> Folder? {
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, "INSERT INTO folders (name, created_at) VALUES (?, ?);",
                                 -1, &stmt, nil) == SQLITE_OK else { return nil }
        sqlite3_bind_text(stmt, 1, name, -1, SQLITE_TRANSIENT)
        sqlite3_bind_text(stmt, 2, ISO8601DateFormatter().string(from: Date()), -1, SQLITE_TRANSIENT)
        let ok = sqlite3_step(stmt) == SQLITE_DONE
        sqlite3_finalize(stmt)
        return ok ? Folder(id: Int(sqlite3_last_insert_rowid(db)), name: name) : nil
    }

    func renameFolder(id: Int, name: String) {
        var stmt: OpaquePointer?
        if sqlite3_prepare_v2(db, "UPDATE folders SET name = ? WHERE id = ?;", -1, &stmt, nil) == SQLITE_OK {
            sqlite3_bind_text(stmt, 1, name, -1, SQLITE_TRANSIENT)
            sqlite3_bind_int(stmt, 2, Int32(id))
            sqlite3_step(stmt)
            sqlite3_finalize(stmt)
        }
    }

    /// Exclui a pasta; os itens dela voltam para o histórico geral.
    func deleteFolder(id: Int) {
        for sql in ["UPDATE items SET folder_id = NULL WHERE folder_id = ?;",
                    "DELETE FROM folders WHERE id = ?;"] {
            var stmt: OpaquePointer?
            if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK {
                sqlite3_bind_int(stmt, 1, Int32(id))
                sqlite3_step(stmt)
                sqlite3_finalize(stmt)
            }
        }
    }

    func moveItem(id: Int, toFolder folderId: Int?) {
        var stmt: OpaquePointer?
        if sqlite3_prepare_v2(db, "UPDATE items SET folder_id = ? WHERE id = ?;", -1, &stmt, nil) == SQLITE_OK {
            if let folderId { sqlite3_bind_int(stmt, 1, Int32(folderId)) } else { sqlite3_bind_null(stmt, 1) }
            sqlite3_bind_int(stmt, 2, Int32(id))
            sqlite3_step(stmt)
            sqlite3_finalize(stmt)
        }
    }

    // ── Read ──────────────────────────────────────────────────────────────────

    func fetchHistory(limit: Int = 300) -> [ClipboardItem] {
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, """
            SELECT id, content, content_type, created_at, pinned, folder_id
            FROM items
            WHERE id IN (SELECT id FROM items ORDER BY pinned DESC, id DESC LIMIT ?)
               OR folder_id IS NOT NULL   -- itens em pastas sempre vêm, mesmo antigos
            ORDER BY pinned DESC, id DESC;
        """, -1, &stmt, nil) == SQLITE_OK else { return [] }
        sqlite3_bind_int(stmt, 1, Int32(limit))
        return rows(from: stmt)
    }

    private func fetchOne(id: Int) -> ClipboardItem? {
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db,
            "SELECT id, content, content_type, created_at, pinned, folder_id FROM items WHERE id = ?;",
            -1, &stmt, nil) == SQLITE_OK else { return nil }
        sqlite3_bind_int(stmt, 1, Int32(id))
        return rows(from: stmt).first
    }

    private func rows(from stmt: OpaquePointer?) -> [ClipboardItem] {
        var result: [ClipboardItem] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            let id          = Int(sqlite3_column_int(stmt, 0))
            let content     = String(cString: sqlite3_column_text(stmt, 1))
            let contentType = String(cString: sqlite3_column_text(stmt, 2))
            let createdAt   = String(cString: sqlite3_column_text(stmt, 3))
            let pinned      = sqlite3_column_int(stmt, 4) != 0
            let folderId    = sqlite3_column_type(stmt, 5) == SQLITE_NULL
                ? nil : Int(sqlite3_column_int(stmt, 5))
            result.append(ClipboardItem(id: id, content: content,
                                        contentType: contentType,
                                        createdAt: createdAt, pinned: pinned,
                                        folderId: folderId))
        }
        sqlite3_finalize(stmt)
        return result
    }
}
