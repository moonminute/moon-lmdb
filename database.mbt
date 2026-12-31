///|
/// A handle to an LMDB database. Handles are obtained from
/// `Environment::open_database` and remain valid until the environment is
/// closed. Most methods open and finish their own transaction; use
/// `Environment::write_transaction` or explicit transactions for multi-operation
/// atomicity.
struct Database {
  env : Environment
  dbi : UInt32
  db_name : String?
  mut dropped : Bool
}

///|
fn Database::require_usable(self : Database) -> Unit raise LmdbError {
  if self.dropped {
    raise LmdbError::from_code(ERR_CLOSED)
  }
  if self.env.closed || self.env.handle == 0UL {
    raise LmdbError::from_code(ERR_CLOSED)
  }
  if !self.env.opened {
    raise LmdbError(ERR_INVALID_ARGUMENT, "environment is not open")
  }
}

///|
/// Returns the database name, or `None` for the main database.
pub fn Database::name(self : Database) -> String? {
  self.db_name
}

///|
/// Looks up `key` in its own read-only transaction. Returns `None` if absent.
pub fn Database::get(self : Database, key : Bytes) -> Bytes? raise LmdbError {
  self.require_usable()
  let txn = self.env.begin_read()
  errdefer txn.abort_quiet()
  let result = txn.get(self, key)
  txn.abort()
  result
}

///|
/// Writes a batch of fixed-size duplicate values for one key in its own write
/// transaction using `MDB_MULTIPLE`.
///
/// 完整示例：
/// ```moonbit check
/// test {
///   let env = @moonlmdb.Environment::new()
///   env.set_mapsize(4UL * 1024UL * 1024UL)
///   env.set_max_dbs(4U)
///   env.open(
///     "/tmp/moon-lmdb-doc-fixed-batch.mdb",
///     flags=@moonlmdb.EnvFlags::nosubdir() | @moonlmdb.EnvFlags::nosync(),
///   )
///   let nums = env.open_database(
///     name="nums",
///     flags=@moonlmdb.DbFlags::create() |
///       @moonlmdb.DbFlags::dupsort() |
///       @moonlmdb.DbFlags::dup_fixed(),
///   )
///   nums.clear()
///   assert_eq(nums.put_fixed_dup_batch(b"k", [b"0001", b"0002", b"0003"]), 3)
///   let txn = env.begin_read()
///   let cur = txn.open_cursor(nums)
///   assert_eq(cur.set(b"k"), Some((b"k", b"0001")))
///   let batch = cur.get_fixed_dup_batch(4)
///   assert_eq(batch.length(), 3)
///   assert_eq(batch[0], b"0001")
///   assert_true(cur.next_fixed_dup_batch(4).is_empty())
///   cur.close()
///   txn.abort()
///   env.close()
/// }
/// ```
pub fn Database::put_fixed_dup_batch(
  self : Database,
  key : Bytes,
  values : Array[Bytes],
  flags~ : WriteFlags = WriteFlags::none(),
) -> Int32 raise LmdbError {
  self.require_usable()
  let txn = self.env.begin_write()
  errdefer txn.abort_quiet()
  let written = txn.put_fixed_dup_batch(self, key, values, flags~)
  txn.commit()
  written
}

///|
/// Writes a batch of variable-length duplicate values for one key in its own
/// write transaction by calling `put` once per value.
///
/// There is no corresponding LMDB batch optimization for variable-length
/// duplicate values: this convenience method does not use `MDB_MULTIPLE`.
/// The transaction commits on success and rolls back on error. For fixed-size
/// values prefer `put_fixed_dup_batch`, which uses `MDB_MULTIPLE`.
///
/// 完整示例：
/// ```moonbit check
/// test {
///   let env = @moonlmdb.Environment::new()
///   env.set_mapsize(4UL * 1024UL * 1024UL)
///   env.set_max_dbs(4U)
///   env.open(
///     "/tmp/moon-lmdb-doc-var-batch.mdb",
///     flags=@moonlmdb.EnvFlags::nosubdir() | @moonlmdb.EnvFlags::nosync(),
///   )
///   let tags = env.open_database(
///     name="tags",
///     flags=@moonlmdb.DbFlags::create() | @moonlmdb.DbFlags::dupsort(),
///   )
///   tags.clear()
///   assert_eq(
///     tags.put_var_dup_batch(b"fruit", [b"banana", b"apple", b"cherry"]),
///     3,
///   )
///   assert_eq(tags.get_all_duplicates(b"fruit"), [b"apple", b"banana", b"cherry"])
///   env.close()
/// }
/// ```
pub fn Database::put_var_dup_batch(
  self : Database,
  key : Bytes,
  values : Array[Bytes],
  flags~ : WriteFlags = WriteFlags::none(),
) -> Int32 raise LmdbError {
  self.require_usable()
  let txn = self.env.begin_write()
  errdefer txn.abort_quiet()
  let written = txn.put_var_dup_batch(self, key, values, flags~)
  txn.commit()
  written
}

///|
/// Returns all duplicate values for one key in sorted order.
///
/// This only reads duplicates of the given key, not all keys in the database.
/// For a regular (non-`dupsort`) database the result contains at most the
/// single value stored under `key`; returns an empty array when the key is
/// absent.
///
/// 完整示例：
/// ```moonbit check
/// test {
///   let env = @moonlmdb.Environment::new()
///   env.set_mapsize(4UL * 1024UL * 1024UL)
///   env.set_max_dbs(4U)
///   env.open(
///     "/tmp/moon-lmdb-doc-get-all-duplicates.mdb",
///     flags=@moonlmdb.EnvFlags::nosubdir() | @moonlmdb.EnvFlags::nosync(),
///   )
///   let tags = env.open_database(
///     name="tags",
///     flags=@moonlmdb.DbFlags::create() | @moonlmdb.DbFlags::dupsort(),
///   )
///   tags.clear()
///   tags.put(b"fruit", b"banana")
///   tags.put(b"fruit", b"apple")
///   tags.put(b"fruit", b"cherry")
///   assert_eq(tags.get_all_duplicates(b"fruit"), [b"apple", b"banana", b"cherry"])
///   assert_eq(tags.get_all_duplicates(b"missing"), [])
///   env.close()
/// }
/// ```
pub fn Database::get_all_duplicates(
  self : Database,
  key : Bytes,
) -> Array[Bytes] raise LmdbError {
  self.require_usable()
  let txn = self.env.begin_read()
  errdefer txn.abort_quiet()
  let values = txn.get_all_duplicates(self, key)
  txn.abort()
  values
}

///|
/// Stores `key`/`value` atomically in its own write transaction.
///
/// 完整增删改查示例：
/// ```moonbit check
/// test {
///   let env = @moonlmdb.Environment::new()
///   env.set_mapsize(4UL * 1024UL * 1024UL)
///   env.open(
///     "/tmp/moon-lmdb-doc-crud.mdb",
///     flags=@moonlmdb.EnvFlags::nosubdir() | @moonlmdb.EnvFlags::nosync(),
///   )
///   let db = env.open_database()
///   db.clear()
///   // 新增
///   db.put_string("user:1", "alice")
///   // 读取
///   assert_eq(db.get_string("user:1"), Some("alice"))
///   assert_true(db.contains_string("user:1"))
///   // 修改：同 key 覆盖写
///   db.put_string("user:1", "alice2")
///   assert_eq(db.get_string("user:1"), Some("alice2"))
///   // 删除
///   assert_true(db.delete_string("user:1"))
///   assert_eq(db.get_string("user:1"), None)
///   assert_false(db.delete_string("user:1"))
///   // 二进制键值的增删改查
///   let key = b"bin\x00key"
///   let value = b"\x00\xffpayload"
///   db.put(key, value)
///   assert_eq(db.get(key), Some(value))
///   assert_true(db.contains(key))
///   db.put(key, b"\x01\x02updated")
///   assert_eq(db.get(key), Some(b"\x01\x02updated"))
///   assert_true(db.delete(key))
///   assert_eq(db.get(key), None)
///   env.close()
/// }
/// ```
pub fn Database::put(
  self : Database,
  key : Bytes,
  value : Bytes,
  flags~ : WriteFlags = WriteFlags::none(),
) -> Unit raise LmdbError {
  self.require_usable()
  let txn = self.env.begin_write()
  errdefer txn.abort_quiet()
  txn.put(self, key, value, flags~)
  txn.commit()
}

///|
/// Deletes all entries whose key starts with `prefix` in its own write
/// transaction. Returns the number of key/value pairs deleted (in a `dupsort`
/// database each duplicate value is counted).
pub fn Database::delete_prefix(
  self : Database,
  prefix : Bytes,
) -> UInt64 raise LmdbError {
  self.require_usable()
  let txn = self.env.begin_write()
  errdefer txn.abort_quiet()
  let deleted = txn.delete_prefix(self, prefix)
  txn.commit()
  deleted
}

///|
/// Deletes all entries with `start <= key < end` in its own write transaction.
/// When `end` is omitted, deletes through the last key. Returns the number of
/// key/value pairs deleted (in a `dupsort` database each duplicate value is
/// counted).
///
/// 完整示例：
/// ```moonbit check
/// test {
///   let env = @moonlmdb.Environment::new()
///   env.set_mapsize(4UL * 1024UL * 1024UL)
///   env.open(
///     "/tmp/moon-lmdb-doc-delete-range.mdb",
///     flags=@moonlmdb.EnvFlags::nosubdir() | @moonlmdb.EnvFlags::nosync(),
///   )
///   let db = env.open_database()
///   db.clear()
///   db.put(b"a", b"1")
///   db.put(b"ab", b"2")
///   db.put(b"b", b"3")
///   db.put(b"ba", b"4")
///   db.put(b"c", b"5")
///   assert_eq(db.delete_range(b"ab", end=b"c"), 3)
///   assert_eq(db.get(b"a"), Some(b"1"))
///   assert_eq(db.get(b"c"), Some(b"5"))
///   db.put(b"pre1", b"x")
///   db.put(b"pre2", b"y")
///   db.put(b"other", b"z")
///   assert_eq(db.delete_prefix(b"pre"), 2)
///   assert_eq(db.get(b"pre1"), None)
///   assert_eq(db.get(b"other"), Some(b"z"))
///   env.close()
/// }
/// ```
pub fn Database::delete_range(
  self : Database,
  start : Bytes,
  end? : Bytes,
) -> UInt64 raise LmdbError {
  self.require_usable()
  let txn = self.env.begin_write()
  errdefer txn.abort_quiet()
  let deleted = match end {
    Some(limit) => txn.delete_range(self, start, end=limit)
    None => txn.delete_range(self, start)
  }
  txn.commit()
  deleted
}

///|
/// Returns the number of duplicate values stored under one key.
///
/// Returns `0` when the key is absent, `1` for a key in a regular
/// (non-`dupsort`) database, or the duplicate count in a `dupsort` database.
/// Only reads the given key; no values are copied.
///
/// 完整示例：
/// ```moonbit check
/// test {
///   let env = @moonlmdb.Environment::new()
///   env.set_mapsize(4UL * 1024UL * 1024UL)
///   env.set_max_dbs(4U)
///   env.open(
///     "/tmp/moon-lmdb-doc-count-dups.mdb",
///     flags=@moonlmdb.EnvFlags::nosubdir() | @moonlmdb.EnvFlags::nosync(),
///   )
///   let tags = env.open_database(
///     name="tags",
///     flags=@moonlmdb.DbFlags::create() | @moonlmdb.DbFlags::dupsort(),
///   )
///   tags.clear()
///   tags.put(b"fruit", b"banana")
///   tags.put(b"fruit", b"apple")
///   tags.put(b"fruit", b"cherry")
///   assert_eq(tags.count_duplicates(b"fruit"), 3UL)
///   assert_eq(tags.count_duplicates(b"missing"), 0UL)
///   let plain = env.open_database(name="plain", flags=@moonlmdb.DbFlags::create())
///   plain.put(b"k", b"v")
///   assert_eq(plain.count_duplicates(b"k"), 1UL)
///   env.close()
/// }
/// ```
pub fn Database::count_duplicates(
  self : Database,
  key : Bytes,
) -> UInt64 raise LmdbError {
  self.require_usable()
  let txn = self.env.begin_read()
  errdefer txn.abort_quiet()
  let count = txn.count_duplicates(self, key)
  txn.abort()
  count
}

///|
/// Deletes `key` (and all duplicates) in its own write transaction.
/// Returns `false` if the key was absent.
pub fn Database::delete(self : Database, key : Bytes) -> Bool raise LmdbError {
  self.require_usable()
  let txn = self.env.begin_write()
  errdefer txn.abort_quiet()
  let deleted = txn.delete(self, key)
  txn.commit()
  deleted
}

///|
/// Deletes one key/value pair from a `dupsort` database. Returns `false` if the
/// pair was absent.
pub fn Database::delete_dup(
  self : Database,
  key : Bytes,
  value : Bytes,
) -> Bool raise LmdbError {
  self.require_usable()
  let txn = self.env.begin_write()
  errdefer txn.abort_quiet()
  let deleted = txn.delete_dup(self, key, value)
  txn.commit()
  deleted
}

///|
/// True when `key` exists in the database.
pub fn Database::contains(self : Database, key : Bytes) -> Bool raise LmdbError {
  match self.get(key) {
    None => false
    Some(_) => true
  }
}

///|
/// Removes every item from the database in its own write transaction.
pub fn Database::clear(self : Database) -> Unit raise LmdbError {
  self.require_usable()
  let txn = self.env.begin_write()
  errdefer txn.abort_quiet()
  txn.clear(self)
  txn.commit()
}

///|
/// Returns statistics for this database.
pub fn Database::stat(self : Database) -> Stat raise LmdbError {
  self.require_usable()
  let txn = self.env.begin_read()
  errdefer txn.abort_quiet()
  let stat = txn.stat(self)
  txn.abort()
  stat
}

///|
/// Looks up a UTF-8 string key. Returns `None` if absent and raises
/// `ERR_INVALID_UTF8` if the stored value is not valid UTF-8.
pub fn Database::get_string(
  self : Database,
  key : String,
) -> String? raise LmdbError {
  let raw = match self.get(@utf8.encode(key)) {
    None => return None
    Some(value) => value
  }
  let text = @utf8.decode(raw) catch {
    _ => raise LmdbError::from_code(ERR_INVALID_UTF8)
  }
  Some(text)
}

///|
/// Stores UTF-8 strings as key and value.
pub fn Database::put_string(
  self : Database,
  key : String,
  value : String,
  flags~ : WriteFlags = WriteFlags::none(),
) -> Unit raise LmdbError {
  self.put(@utf8.encode(key), @utf8.encode(value), flags~)
}

///|
/// Deletes a UTF-8 string key. Returns `false` if absent.
pub fn Database::delete_string(
  self : Database,
  key : String,
) -> Bool raise LmdbError {
  self.delete(@utf8.encode(key))
}

///|
/// True when a UTF-8 string key exists.
pub fn Database::contains_string(
  self : Database,
  key : String,
) -> Bool raise LmdbError {
  self.contains(@utf8.encode(key))
}
