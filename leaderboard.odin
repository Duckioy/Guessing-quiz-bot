package main

import "core:fmt"

foreign import sqlite "system:sqlite3"

Database :: distinct rawptr
Statement :: distinct rawptr
SQLITE_ROW :: 100
SQLITE_DONE :: 101

foreign sqlite {
    sqlite3_open :: proc "c" (path: cstring, db: ^Database) -> i32 ---
    sqlite3_close :: proc "c" (db: Database) -> i32 ---
    sqlite3_errmsg :: proc "c" (db: Database) -> cstring ---
    sqlite3_prepare_v2 :: proc "c" (db: Database, sql: cstring, size: i32, stmt: ^Statement, tail: ^cstring) -> i32 ---
    sqlite3_bind_text :: proc "c" (stmt: Statement, index: i32, data: rawptr, size: i32, destroy: rawptr) -> i32 ---
    sqlite3_bind_int64 :: proc "c" (stmt: Statement, index: i32, value: i64) -> i32 ---
    sqlite3_step :: proc "c" (stmt: Statement) -> i32 ---
    sqlite3_column_text :: proc "c" (stmt: Statement, index: i32) -> cstring ---
    sqlite3_column_int64 :: proc "c" (stmt: Statement, index: i32) -> i64 ---
    sqlite3_finalize :: proc "c" (stmt: Statement) -> i32 ---
}

db_error :: proc(db: Database) -> bool {
    fmt.eprintln("Leaderboard error:", sqlite3_errmsg(db))
    return false
}

leaderboard_open :: proc() -> (Database, bool) {
    db: Database
    stmt: Statement
    schema: cstring = `CREATE TABLE IF NOT EXISTS scores (
        player TEXT NOT NULL, difficulty TEXT NOT NULL,
        score INTEGER NOT NULL, streak INTEGER NOT NULL,
        PRIMARY KEY (player, difficulty)
    )`
    if sqlite3_open("leaderboard.db", &db) != 0 ||
       sqlite3_prepare_v2(db, schema, -1, &stmt, nil) != 0 ||
       sqlite3_step(stmt) != SQLITE_DONE {
        db_error(db)
        sqlite3_finalize(stmt)
        sqlite3_close(db)
        return nil, false
    }
    sqlite3_finalize(stmt)
    return db, true
}

// Text arguments remain alive until the statement is finalized.
bind_text :: proc(stmt: Statement, index: i32, value: string) -> bool {
    return sqlite3_bind_text(stmt, index, raw_data(value), i32(len(value)), nil) == 0
}

leaderboard_save :: proc(db: Database, options: Options, stats: Player_Stats) -> bool {
    sql: cstring = `INSERT INTO scores (difficulty, player, score, streak)
        VALUES (?, ?, ?, ?)
        ON CONFLICT(player, difficulty) DO UPDATE
        SET score = excluded.score, streak = excluded.streak
        WHERE (excluded.score, excluded.streak) > (scores.score, scores.streak)`
    stmt: Statement
    defer sqlite3_finalize(stmt)
    if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) != 0 ||
       !bind_text(stmt, 1, fmt.tprint(options.difficulty)) ||
       !bind_text(stmt, 2, options.player) ||
       sqlite3_bind_int64(stmt, 3, i64(stats.score)) != 0 ||
       sqlite3_bind_int64(stmt, 4, i64(stats.best_streak)) != 0 ||
       sqlite3_step(stmt) != SQLITE_DONE {
        return db_error(db)
    }
    return true
}

leaderboard_show :: proc(db: Database, difficulty: Difficulty) -> bool {
    sql: cstring = `SELECT player, score, streak FROM scores WHERE difficulty = ?
        ORDER BY score DESC, streak DESC, player LIMIT 10`
    stmt: Statement
    defer sqlite3_finalize(stmt)
    if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) != 0 ||
       !bind_text(stmt, 1, fmt.tprint(difficulty)) {
        return db_error(db)
    }
    fmt.printf("\n===== TOP 10 · %v =====\n", difficulty)
    for rank := 1; ; rank += 1 {
        switch sqlite3_step(stmt) {
        case SQLITE_DONE:
            if rank == 1 {
                fmt.println("No scores yet.")
            }
            return true
        case SQLITE_ROW:
            fmt.printf("%2d. %s  %d points  |  Best streak: %d\n", rank,
                sqlite3_column_text(stmt, 0), sqlite3_column_int64(stmt, 1),
                sqlite3_column_int64(stmt, 2))
        case:
            return db_error(db)
        }
    }
}
