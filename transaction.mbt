///|
/// An LMDB transaction. It is created by `Environment::begin_read`,
/// `Environment::begin_write`, or the transaction helper methods.
///
/// A transaction must be finished with `commit` or `abort`. Read-only
/// transactions are ended with `abort` (or `commit`) when the snapshot is no
/// longer needed.
struct Transaction {
  env : Environment
  mut handle : UInt64
  mut active : Bool
  read_only : Bool
  mut open_cursors : Int32
  mut active_children : Int32
  parent : Transaction?
  mut needs_renew : Bool
}

///|
fn Transaction::require_active(self : Transaction) -> Unit raise LmdbError {
  if !self.active || self.handle == 0UL {
    raise LmdbError::from_code(ERR_CLOSED)
  }
  if self.active_children > 0 {
    raise LmdbError(ERR_BUSY, "transaction has an active child transaction")
  }
}

///|
fn Transaction::require_writable(self : Transaction) -> Unit raise LmdbError {
  self.require_active()
  if self.read_only {
    raise LmdbError::from_code(ERR_READ_ONLY)
  }
}

///|
fn Transaction::require_db(
  self : Transaction,
  db : Database,
) -> Unit raise LmdbError {
  self.require_active()
  if db.dropped {
    raise LmdbError(ERR_CLOSED, "database handle is closed")
  }
  if db.env.closed || db.env.handle == 0UL || db.env.handle != self.env.handle {
    raise LmdbError(
      ERR_INVALID_ARGUMENT,
      "database belongs to another or a closed environment",
    )
  }
}

///|
fn Transaction::open_dbi_internal(
  self : Transaction,
  name : Bytes?,
  flags : UInt32,
) -> UInt32 raise LmdbError {
  self.require_active()
  let (bytes, len) = match name {
    None => (b"", -1)
    Some(value) => (value, value.length())
  }
  check_i64(mb_lmdb_dbi_open(self.handle, bytes, len, flags)).to_uint()
}

///|
/// True while the transaction can still be used.
pub fn Transaction::is_active(self : Transaction) -> Bool {
  self.active
}

///|
/// True for a read-only transaction.
pub fn Transaction::is_read_only(self : Transaction) -> Bool {
  self.read_only
}

///|
/// Ends the current snapshot of a read-only transaction while keeping its
/// handle for `renew`. Raises `ERR_INVALID_ARGUMENT` for write transactions.
/// The transaction is inactive until `renew` is called; `abort` frees the handle.
///
/// 完整示例：
/// ```moonbit check
/// test {
///   let env = @moonlmdb.Environment::new()
///   env.set_mapsize(4UL * 1024UL * 1024UL)
///   env.open(
///     "/tmp/moon-lmdb-doc-renew.mdb",
///     flags=@moonlmdb.EnvFlags::nosubdir() | @moonlmdb.EnvFlags::nosync(),
///   )
///   let db = env.open_database()
///   db.put_string("k", "v1")
///   let txn = env.begin_read()
///   assert_eq(txn.get(db, b"k"), Some(b"v1"))
///   txn.reset()
///   db.put_string("k", "v2")
///   txn.renew()
///   assert_eq(txn.get(db, b"k"), Some(b"v2"))
///   txn.abort()
///   env.close()
/// }
/// ```
pub fn Transaction::reset(self : Transaction) -> Unit raise LmdbError {
  self.require_active()
  if !self.read_only {
    raise LmdbError(
      ERR_INVALID_ARGUMENT,
      "reset is only supported for read-only transactions",
    )
  }
  if self.open_cursors > 0 {
    raise LmdbError(
      ERR_BUSY,
      "close all cursors before resetting the transaction",
    )
  }
  mb_lmdb_txn_reset(self.handle)
  self.active = false
  self.needs_renew = true
}

///|
/// Reopens a reset read-only transaction, acquiring a fresh snapshot.
pub fn Transaction::renew(self : Transaction) -> Unit raise LmdbError {
  if self.handle == 0UL || !self.needs_renew {
    raise LmdbError(ERR_INVALID_ARGUMENT, "transaction is not reset")
  }
  check_rc(mb_lmdb_txn_renew(self.handle))
  self.needs_renew = false
  self.active = true
}

///|
/// Returns the transaction ID.
pub fn Transaction::id(self : Transaction) -> UInt64 raise LmdbError {
  self.require_active()
  mb_lmdb_txn_id(self.handle)
}

///|
fn Transaction::finish_bookkeeping(self : Transaction) -> Unit {
  match self.parent {
    Some(parent) => parent.active_children -= 1
    None => ()
  }
  self.env.active_txns -= 1
}

///|
/// Begins a nested read-write transaction inside this write transaction.
///
/// Nested transactions must be write transactions. Changes are visible to the
/// parent after the child commits and become durable only when the outermost
/// transaction commits. While a child is active, operations on the parent
/// (including `commit` and `abort`) raise `ERR_BUSY`; finish the child first.
///
/// 完整示例：
/// ```moonbit check
/// test {
///   let env = @moonlmdb.Environment::new()
///   env.set_mapsize(4UL * 1024UL * 1024UL)
///   env.open(
///     "/tmp/moon-lmdb-doc-nested.mdb",
///     flags=@moonlmdb.EnvFlags::nosubdir() | @moonlmdb.EnvFlags::nosync(),
///   )
///   let db = env.open_database()
///   db.clear()
///   env.write_transaction(fn(txn) raise {
///     txn.put(db, b"parent", b"1")
///     let child = txn.begin_nested()
///     child.put(db, b"child", b"2")
///     child.commit()
///   })
///   assert_eq(db.get(b"parent"), Some(b"1"))
///   assert_eq(db.get(b"child"), Some(b"2"))
///   let txn = env.begin_write()
///   let child = txn.begin_nested()
///   child.put(db, b"rolled", b"back")
///   child.abort()
///   txn.abort()
///   assert_eq(db.get(b"rolled"), None)
///   env.close()
/// }
/// ```
pub fn Transaction::begin_nested(
  self : Transaction,
) -> Transaction raise LmdbError {
  self.require_active()
  if self.read_only {
    raise LmdbError::from_code(ERR_READ_ONLY)
  }
  let env = self.env
  let handle = check_i64(mb_lmdb_txn_begin(env.handle, self.handle, 0U))
  self.active_children += 1
  env.active_txns += 1
  Transaction::{
    env,
    handle,
    active: true,
    read_only: false,
    open_cursors: 0,
    active_children: 0,
    parent: Some(self),
    needs_renew: false,
  }
}

///|
/// Commits the transaction. The transaction is finished even if the commit
/// fails. Raises `ERR_BUSY` while cursors opened from it are still open or
/// while a nested child transaction is active.
///
/// 完整示例：
/// ```moonbit check
/// test {
///   let env = @moonlmdb.Environment::new()
///   env.set_mapsize(4UL * 1024UL * 1024UL)
///   env.open(
///     "/tmp/moon-lmdb-doc-txn.mdb",
///     flags=@moonlmdb.EnvFlags::nosubdir() | @moonlmdb.EnvFlags::nosync(),
///   )
///   let db = env.open_database()
///   db.clear()
///   let txn = env.begin_write()
///   txn.put(db, b"k1", b"v1")
///   txn.put(db, b"k2", b"v2")
///   txn.commit()
///   assert_eq(db.get(b"k1"), Some(b"v1"))
///   let rolled = env.begin_write()
///   rolled.put(db, b"k3", b"v3")
///   rolled.abort()
///   assert_eq(db.get(b"k3"), None)
///   env.close()
/// }
/// ```
pub fn Transaction::commit(self : Transaction) -> Unit raise LmdbError {
  self.require_active()
  if self.open_cursors > 0 {
    raise LmdbError(
      ERR_BUSY,
      "close all cursors before committing the transaction",
    )
  }
  let handle = self.handle
  self.handle = 0UL
  self.active = false
  self.needs_renew = false
  self.finish_bookkeeping()
  check_rc(mb_lmdb_txn_commit(handle))
}

///|
fn Transaction::abort_quiet(self : Transaction) -> Unit {
  if self.handle != 0UL && self.open_cursors == 0 && self.active_children == 0 {
    let handle = self.handle
    self.handle = 0UL
    self.active = false
    self.needs_renew = false
    self.finish_bookkeeping()
    mb_lmdb_txn_abort(handle)
  }
}

///|
/// Aborts the transaction and discards its changes.
///
/// Idempotent for an already finished transaction. Raises `ERR_BUSY` while
/// cursors opened from it are still open or a nested child is active.
pub fn Transaction::abort(self : Transaction) -> Unit raise LmdbError {
  if self.handle == 0UL {
    return
  }
  if self.open_cursors > 0 {
    raise LmdbError(
      ERR_BUSY,
      "close all cursors before aborting the transaction",
    )
  }
  if self.active_children > 0 {
    raise LmdbError(
      ERR_BUSY,
      "finish nested transactions before aborting the transaction",
    )
  }
  self.abort_quiet()
}

///|
/// Stores `value` under `key` inside the transaction.
///
/// Raises `MDB_KEY_EXIST` when `no_overwrite` is set for an existing key.
pub fn Transaction::put(
  self : Transaction,
  db : Database,
  key : Bytes,
  value : Bytes,
  flags~ : WriteFlags = WriteFlags::none(),
) -> Unit raise LmdbError {
  self.require_db(db)
  self.require_writable()
  check_rc(
    mb_lmdb_put(
      self.handle,
      db.dbi,
      key,
      key.length(),
      value,
      value.length(),
      flags.bits(),
    ),
  )
}

///|
/// Looks up `key` inside the transaction. Returns `None` when the key does not
/// exist; the returned bytes are an owned copy, independent of the map.
pub fn Transaction::get(
  self : Transaction,
  db : Database,
  key : Bytes,
) -> Bytes? raise LmdbError {
  self.require_db(db)
  let value = mb_lmdb_get(self.handle, db.dbi, key, key.length())
  let rc = mb_lmdb_last_error().to_int()
  if rc == MDB_NOT_FOUND {
    return None
  }
  check_rc(rc)
  Some(value)
}

///|
/// Writes a batch of fixed-size duplicate values for one key using
/// `MDB_MULTIPLE` and closes the temporary cursor before returning.
pub fn Transaction::put_fixed_dup_batch(
  self : Transaction,
  db : Database,
  key : Bytes,
  values : Array[Bytes],
  flags~ : WriteFlags = WriteFlags::none(),
) -> Int32 raise LmdbError {
  self.require_db(db)
  self.require_writable()
  let cur = self.open_cursor(db)
  errdefer cur.close()
  let written = cur.put_fixed_dup_batch(key, values, flags~)
  cur.close()
  written
}

///|
/// Writes a batch of variable-length duplicate values for one key by calling
/// `put` once per value inside this transaction.
///
/// There is no corresponding LMDB batch optimization for variable-length
/// duplicate values: this convenience method does not use `MDB_MULTIPLE`.
/// It returns the number of values submitted. On error inside this explicit
/// transaction, abort the transaction to discard any earlier writes.
pub fn Transaction::put_var_dup_batch(
  self : Transaction,
  db : Database,
  key : Bytes,
  values : Array[Bytes],
  flags~ : WriteFlags = WriteFlags::none(),
) -> Int32 raise LmdbError {
  self.require_db(db)
  self.require_writable()
  let cur = self.open_cursor(db)
  errdefer cur.close()
  let written = cur.put_var_dup_batch(key, values, flags~)
  cur.close()
  written
}

///|
/// Returns all duplicate values for one key in sorted order.
///
/// This only reads duplicates of the given key, not all keys in the database.
/// For a regular (non-`dupsort`) database the result contains at most the
/// single value stored under `key`; returns an empty array when the key is
/// absent.
pub fn Transaction::get_all_duplicates(
  self : Transaction,
  db : Database,
  key : Bytes,
) -> Array[Bytes] raise LmdbError {
  self.require_db(db)
  let is_dupsort = (self.database_flags(db).bits() & 0x04U) != 0U
  let cur = self.open_cursor(db)
  errdefer cur.close()
  let values : Array[Bytes] = []
  if cur.set(key) is Some(pair) {
    values.push(pair.1)
    if is_dupsort {
      let mut next = cur.next_dup()
      while next is Some(item) {
        values.push(item.1)
        next = cur.next_dup()
      }
    }
  }
  cur.close()
  values
}

///|
fn Transaction::delete_matching(
  self : Transaction,
  db : Database,
  prefix : Bytes?,
  start : Bytes,
  end : Bytes?,
) -> UInt64 raise LmdbError {
  self.require_db(db)
  self.require_writable()
  let is_dupsort = (self.database_flags(db).bits() & 0x04U) != 0U
  let cur = self.open_cursor(db)
  errdefer cur.close()
  let mut deleted = 0UL
  let mut item = if start.length() == 0 { cur.first() } else { cur.seek(start) }
  while item is Some(pair) {
    let key = pair.0
    match prefix {
      Some(p) => if p.length() > 0 && !key.has_prefix(p[:]) { break }
      None => ()
    }
    match end {
      Some(limit) => if key.lexical_compare(limit) >= 0 { break }
      None => ()
    }
    if is_dupsort {
      deleted += cur.count()
      let _ = cur.delete_all_duplicates()
    } else {
      let _ = cur.delete()
      deleted += 1UL
    }
    item = cur.next()
  }
  cur.close()
  deleted
}

///|
/// Deletes all entries whose key starts with `prefix` in this write
/// transaction. Returns the number of key/value pairs deleted (in a `dupsort`
/// database each duplicate value is counted).
pub fn Transaction::delete_prefix(
  self : Transaction,
  db : Database,
  prefix : Bytes,
) -> UInt64 raise LmdbError {
  self.delete_matching(db, Some(prefix), prefix, None)
}

///|
/// Deletes all entries with `start <= key < end` in this write transaction.
/// When `end` is omitted, deletes through the last key. Returns the number of
/// key/value pairs deleted (in a `dupsort` database each duplicate value is
/// counted).
pub fn Transaction::delete_range(
  self : Transaction,
  db : Database,
  start : Bytes,
  end? : Bytes,
) -> UInt64 raise LmdbError {
  self.delete_matching(db, None, start, end)
}

///|
/// Returns the number of duplicate values stored under one key.
///
/// Returns `0` when the key is absent, `1` for a key in a regular
/// (non-`dupsort`) database, or the duplicate count in a `dupsort` database.
/// Only reads the given key; no values are copied.
pub fn Transaction::count_duplicates(
  self : Transaction,
  db : Database,
  key : Bytes,
) -> UInt64 raise LmdbError {
  self.require_db(db)
  let is_dupsort = (self.database_flags(db).bits() & 0x04U) != 0U
  let cur = self.open_cursor(db)
  errdefer cur.close()
  let count = if cur.set(key) is Some(_) {
    if is_dupsort {
      cur.count()
    } else {
      1UL
    }
  } else {
    0UL
  }
  cur.close()
  count
}

///|
/// Deletes `key` (and all of its duplicate values). Returns `true` if an item
/// was deleted and `false` when the key was absent.
pub fn Transaction::delete(
  self : Transaction,
  db : Database,
  key : Bytes,
) -> Bool raise LmdbError {
  self.require_db(db)
  self.require_writable()
  let rc = mb_lmdb_del(self.handle, db.dbi, key, key.length(), b"", 0, 0).to_int()
  if rc == MDB_NOT_FOUND {
    return false
  }
  check_rc(rc)
  true
}

///|
/// Deletes one `key`/`value` pair from a `dupsort` database. Returns `true` if
/// the pair was deleted and `false` when it was absent.
pub fn Transaction::delete_dup(
  self : Transaction,
  db : Database,
  key : Bytes,
  value : Bytes,
) -> Bool raise LmdbError {
  self.require_db(db)
  self.require_writable()
  let rc = mb_lmdb_del(
    self.handle,
    db.dbi,
    key,
    key.length(),
    value,
    value.length(),
    1,
  ).to_int()
  if rc == MDB_NOT_FOUND {
    return false
  }
  check_rc(rc)
  true
}

///|
/// Removes every item from the database while keeping the database itself.
pub fn Transaction::clear(
  self : Transaction,
  db : Database,
) -> Unit raise LmdbError {
  self.require_db(db)
  self.require_writable()
  check_rc(mb_lmdb_drop(self.handle, db.dbi, 0))
}

///|
/// Deletes the database and closes its handle (`mdb_drop` with `del=1`).
///
/// Works for both named databases and the main (unnamed) database. LMDB may
/// raise `MDB_DBIS_BUSY` when dropping the main database while named database
/// handles remain open. After this call the given `Database` handle and copies
/// of it are unusable; reopen the database with `Environment::open_database` to
/// access or recreate it. Other separately opened handles for the same database
/// are not tracked.
///
/// 完整示例：
/// ```moonbit check
/// test {
///   let env = @moonlmdb.Environment::new()
///   env.set_mapsize(4UL * 1024UL * 1024UL)
///   env.set_max_dbs(4U)
///   env.open(
///     "/tmp/moon-lmdb-doc-drop.mdb",
///     flags=@moonlmdb.EnvFlags::nosubdir() | @moonlmdb.EnvFlags::nosync(),
///   )
///   let users = env.open_database(name="users", flags=@moonlmdb.DbFlags::create())
///   users.put_string("u1", "alice")
///   env.write_transaction(fn(txn) raise { txn.drop_database(users) })
///   let recreated = env.open_database(
///     name="users",
///     flags=@moonlmdb.DbFlags::create(),
///   )
///   assert_eq(recreated.get_string("u1"), None)
///   env.close()
/// }
/// ```
pub fn Transaction::drop_database(
  self : Transaction,
  db : Database,
) -> Unit raise LmdbError {
  self.require_db(db)
  self.require_writable()
  check_rc(mb_lmdb_drop(self.handle, db.dbi, 1))
  db.dropped = true
}

///|
fn stat_from_dbi(txn : UInt64, dbi : UInt32) -> Stat raise LmdbError {
  let values = mb_lmdb_stat(txn, dbi)
  check_rc(mb_lmdb_last_error().to_int())
  parse_stat(values)
}

///|
pub fn Transaction::stat(
  self : Transaction,
  db : Database,
) -> Stat raise LmdbError {
  self.require_db(db)
  stat_from_dbi(self.handle, db.dbi)
}

///|
fn Transaction::stat_main(self : Transaction) -> Stat raise LmdbError {
  self.require_active()
  stat_from_dbi(self.handle, 0U)
}

///|
/// Returns the flags with which `db` was opened.
pub fn Transaction::database_flags(
  self : Transaction,
  db : Database,
) -> DbFlags raise LmdbError {
  self.require_db(db)
  let bits = check_i64(mb_lmdb_dbi_flags(self.handle, db.dbi)).to_uint()
  { bits, }
}

///|
/// Opens a cursor over `db` using this transaction.
pub fn Transaction::open_cursor(
  self : Transaction,
  db : Database,
) -> Cursor raise LmdbError {
  self.require_db(db)
  let handle = check_i64(mb_lmdb_cursor_open(self.handle, db.dbi))
  self.open_cursors += 1
  Cursor::{ txn: self, handle, closed: false, }
}
