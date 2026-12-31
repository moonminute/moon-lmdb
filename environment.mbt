///|
/// An LMDB environment: a directory (or file with `nosubdir`) holding one
/// memory-mapped database file. Create it with `Environment::new`, configure it,
/// then call `open`.
struct Environment {
  mut handle : UInt64
  mut opened : Bool
  mut closed : Bool
  mut flags : UInt32
  mut active_txns : Int32
}

///|
/// Creates a new, unopened environment handle.
///
/// 完整示例：
/// ```moonbit check
/// test {
///   let env = @moonlmdb.Environment::new()
///   env.set_mapsize(4UL * 1024UL * 1024UL)
///   env.set_max_dbs(4U)
///   env.open(
///     "/tmp/moon-lmdb-doc-basic.mdb",
///     flags=@moonlmdb.EnvFlags::nosubdir() | @moonlmdb.EnvFlags::nosync(),
///   )
///   let db = env.open_database()
///   db.put_string("hello", "world")
///   assert_eq(db.get_string("hello"), Some("world"))
///   env.close()
/// }
/// ```
pub fn Environment::new() -> Environment raise LmdbError {
  let handle = check_i64(mb_lmdb_env_create())
  { handle, opened: false, closed: false, flags: 0U, active_txns: 0, }
}

///|
fn Environment::require_not_closed(self : Environment) -> Unit raise LmdbError {
  if self.closed {
    raise LmdbError::from_code(ERR_CLOSED)
  }
}

///|
fn Environment::require_open(self : Environment) -> Unit raise LmdbError {
  self.require_not_closed()
  if !self.opened {
    raise LmdbError(ERR_INVALID_ARGUMENT, "environment is not open")
  }
}

///|
fn Environment::is_read_only(self : Environment) -> Bool {
  (self.flags & 0x20000U) != 0U
}

///|
fn validate_cpath(path : Bytes, what : String) -> Unit raise LmdbError {
  if path.length() == 0 {
    raise LmdbError(ERR_INVALID_ARGUMENT, "\{what} must not be empty")
  }
  for i = 0; i < path.length(); i = i + 1 {
    if path[i] == b'\x00' {
      raise LmdbError(
        ERR_INVALID_ARGUMENT,
        "\{what} must not contain NUL bytes",
      )
    }
  }
}

///|
/// Opens the environment at a UTF-8 filesystem path.
///
/// `mode` is the POSIX file mode used when creating data files (default 0644).
pub fn Environment::open(
  self : Environment,
  path : String,
  flags~ : EnvFlags = EnvFlags::none(),
  mode~ : UInt32 = 0o644U,
) -> Unit raise LmdbError {
  self.open_bytes(@utf8.encode(path), flags~, mode~)
}

///|
/// Opens the environment at a raw byte path (useful for non-UTF-8 paths on Unix).
pub fn Environment::open_bytes(
  self : Environment,
  path : Bytes,
  flags~ : EnvFlags = EnvFlags::none(),
  mode~ : UInt32 = 0o644U,
) -> Unit raise LmdbError {
  self.require_not_closed()
  if self.opened {
    raise LmdbError(ERR_INVALID_ARGUMENT, "environment is already open")
  }
  validate_cpath(path, "path")
  check_rc(
    mb_lmdb_env_open(self.handle, path, path.length(), flags.bits(), mode),
  )
  self.opened = true
  self.flags = flags.bits()
}

///|
/// Sets the maximum size of the memory map in bytes.
///
/// May be called before `open`, or after `open` while no transaction is active.
pub fn Environment::set_mapsize(
  self : Environment,
  size : UInt64,
) -> Unit raise LmdbError {
  self.require_not_closed()
  if self.active_txns > 0 {
    raise LmdbError(
      ERR_BUSY,
      "cannot change mapsize while transactions are active",
    )
  }
  check_rc(mb_lmdb_env_set_mapsize(self.handle, size))
}

///|
/// Sets the maximum number of named databases. Must be called before `open`.
pub fn Environment::set_max_dbs(
  self : Environment,
  dbs : UInt32,
) -> Unit raise LmdbError {
  self.require_not_closed()
  if self.opened {
    raise LmdbError(ERR_INVALID_ARGUMENT, "max_dbs must be set before open")
  }
  check_rc(mb_lmdb_env_set_maxdbs(self.handle, dbs))
}

///|
/// Sets the maximum number of reader slots. Must be called before `open`.
pub fn Environment::set_max_readers(
  self : Environment,
  readers : UInt32,
) -> Unit raise LmdbError {
  self.require_not_closed()
  if self.opened {
    raise LmdbError(ERR_INVALID_ARGUMENT, "max_readers must be set before open")
  }
  check_rc(mb_lmdb_env_set_maxreaders(self.handle, readers))
}

///|
/// Returns the configured maximum number of reader slots.
pub fn Environment::max_readers(self : Environment) -> UInt32 raise LmdbError {
  self.require_open()
  check_i64(mb_lmdb_env_get_maxreaders(self.handle)).to_uint()
}

///|
/// Returns the maximum key size in bytes for this environment.
pub fn Environment::max_key_size(self : Environment) -> Int32 raise LmdbError {
  self.require_open()
  mb_lmdb_env_get_maxkeysize(self.handle)
}

///|
/// Adds or removes environment flags at runtime.
pub fn Environment::set_flags(
  self : Environment,
  flags : EnvFlags,
  on~ : Bool = true,
) -> Unit raise LmdbError {
  self.require_open()
  check_rc(
    mb_lmdb_env_set_flags(self.handle, flags.bits(), if on { 1 } else { 0 }),
  )
}

///|
/// Returns the active environment flags.
pub fn Environment::flags(self : Environment) -> EnvFlags raise LmdbError {
  self.require_open()
  { bits: check_i64(mb_lmdb_env_get_flags(self.handle)).to_uint(), }
}

///|
/// Flushes the data map to disk. `force` requests a synchronous flush.
pub fn Environment::sync(
  self : Environment,
  force~ : Bool = true,
) -> Unit raise LmdbError {
  self.require_open()
  check_rc(mb_lmdb_env_sync(self.handle, if force { 1 } else { 0 }))
}

///|
/// Copies the environment to a UTF-8 filesystem path. With `compact`, unused
/// pages are eliminated from the copy.
pub fn Environment::copy(
  self : Environment,
  path : String,
  compact~ : Bool = false,
) -> Unit raise LmdbError {
  self.copy_bytes(@utf8.encode(path), compact~)
}

///|
/// Copies the environment to a raw byte path.
pub fn Environment::copy_bytes(
  self : Environment,
  path : Bytes,
  compact~ : Bool = false,
) -> Unit raise LmdbError {
  self.require_open()
  validate_cpath(path, "copy path")
  check_rc(
    mb_lmdb_env_copy(
      self.handle,
      path,
      path.length(),
      if compact {
        1
      } else {
        0
      },
    ),
  )
}

///|
/// Returns the path used to open the environment.
pub fn Environment::path(self : Environment) -> String raise LmdbError {
  self.require_open()
  let bytes = mb_lmdb_env_get_path(self.handle)
  check_rc(mb_lmdb_last_error().to_int())
  @utf8.decode_lossy(bytes)
}

///|
/// Checks the reader lock table for stale entries and clears them.
/// Returns the number of dead readers cleared.
pub fn Environment::reader_check(self : Environment) -> UInt32 raise LmdbError {
  self.require_open()
  check_i64(mb_lmdb_reader_check(self.handle)).to_uint()
}

///|
/// Returns the reader slots reported by LMDB's `mdb_reader_list`.
///
/// Each row is parsed into `pid`, `thread` and `txnid`; `txnid` is `None` when
/// the slot has no active transaction. The original line is kept in `raw`.
/// Returns an empty array when no reader slots are in use. The exact column
/// layout depends on the linked LMDB version.
///
/// 完整示例：
/// ```moonbit check
/// test {
///   let env = @moonlmdb.Environment::new()
///   env.set_mapsize(4UL * 1024UL * 1024UL)
///   env.open(
///     "/tmp/moon-lmdb-doc-readers.mdb",
///     flags=@moonlmdb.EnvFlags::nosubdir() | @moonlmdb.EnvFlags::nosync(),
///   )
///   let txn = env.begin_read()
///   let readers = env.reader_list()
///   assert_true(readers.length() >= 1)
///   assert_true(readers[0].pid > 0UL)
///   assert_true(!readers[0].thread.is_empty())
///   assert_true(!readers[0].raw.is_empty())
///   txn.abort()
///   env.close()
/// }
/// ```
pub fn Environment::reader_list(
  self : Environment,
) -> Array[ReaderInfo] raise LmdbError {
  self.require_open()
  let text = @utf8.decode_lossy(mb_lmdb_reader_list(self.handle))
  check_rc(mb_lmdb_last_error().to_int())
  let readers : Array[ReaderInfo] = []
  for line in text.split("\n") {
    let cleaned = line.trim_end(chars="\r")
    if cleaned.is_empty() {
      continue
    }
    let tokens : Array[String] = []
    for part in cleaned.split(" ") {
      if !part.is_empty() {
        tokens.push(part.to_owned())
      }
    }
    if tokens.length() < 3 || tokens[0] == "pid" {
      continue
    }
    let pid = @string.parse_uint64(tokens[0], radix=10) catch { _ => continue }
    let txnid = if tokens[2] == "-" {
      None
    } else {
      Some(@string.parse_uint64(tokens[2], radix=10) catch { _ => continue })
    }
    readers.push({ pid, thread: tokens[1], txnid, raw: cleaned.to_owned(), })
  }
  readers
}

///|
/// Returns runtime information about the environment.
pub fn Environment::info(self : Environment) -> EnvInfo raise LmdbError {
  self.require_open()
  let values = mb_lmdb_env_info(self.handle)
  check_rc(mb_lmdb_last_error().to_int())
  {
    map_addr: values[0],
    map_size: values[1],
    last_pgno: values[2],
    last_txnid: values[3],
    max_readers: values[4].to_uint(),
    num_readers: values[5].to_uint(),
  }
}

///|
/// Returns statistics for the main (unnamed) database.
pub fn Environment::stat(self : Environment) -> Stat raise LmdbError {
  let txn = self.begin_read()
  errdefer txn.abort_quiet()
  let stat = txn.stat_main()
  txn.abort()
  stat
}

///|
/// Closes the environment and releases all LMDB resources.
///
/// Idempotent. Raises `ERR_BUSY` while any transaction is still active.
pub fn Environment::close(self : Environment) -> Unit raise LmdbError {
  if self.closed {
    return
  }
  if self.active_txns > 0 {
    raise LmdbError(
      ERR_BUSY,
      "cannot close environment while transactions are active",
    )
  }
  mb_lmdb_env_close(self.handle)
  self.handle = 0UL
  self.opened = false
  self.closed = true
}

///|
/// Begins a read-only transaction.
///
/// 完整示例：
/// ```moonbit check
/// test {
///   let env = @moonlmdb.Environment::new()
///   env.set_mapsize(4UL * 1024UL * 1024UL)
///   env.open(
///     "/tmp/moon-lmdb-doc-snapshot.mdb",
///     flags=@moonlmdb.EnvFlags::nosubdir() | @moonlmdb.EnvFlags::nosync(),
///   )
///   let db = env.open_database()
///   db.put_string("key", "before")
///   let reader = env.begin_read()
///   db.put_string("key", "after")
///   assert_eq(reader.get(db, b"key"), Some(b"before"))
///   reader.abort()
///   assert_eq(db.get_string("key"), Some("after"))
///   env.close()
/// }
/// ```
pub fn Environment::begin_read(
  self : Environment,
) -> Transaction raise LmdbError {
  self.begin(read_only=true)
}

///|
/// Begins a read-write transaction.
pub fn Environment::begin_write(
  self : Environment,
) -> Transaction raise LmdbError {
  self.begin(read_only=false)
}

///|
/// Begins a transaction. `read_only` defaults to `false`.
pub fn Environment::begin(
  self : Environment,
  read_only~ : Bool = false,
) -> Transaction raise LmdbError {
  self.require_open()
  if !read_only && self.is_read_only() {
    raise LmdbError::from_code(ERR_READ_ONLY)
  }
  let txn_flags = if read_only { 0x20000U } else { 0U }
  let handle = check_i64(mb_lmdb_txn_begin(self.handle, 0UL, txn_flags))
  self.active_txns += 1
  Transaction::{
    env: self,
    handle,
    active: true,
    read_only,
    open_cursors: 0,
    active_children: 0,
    parent: None,
    needs_renew: false,
  }
}

///|
/// Opens a database and returns a handle valid until the environment is closed.
///
/// Pass `name` for a named database, or omit it for the main database. Use
/// `DbFlags::create()` to create a missing named database; the environment must
/// have enough `max_dbs` configured before `open`.
///
/// `Database` handles do not need to be closed individually: LMDB releases all
/// database handles when the environment is closed.
///
/// 完整示例：
/// ```moonbit check
/// test {
///   let env = @moonlmdb.Environment::new()
///   env.set_mapsize(4UL * 1024UL * 1024UL)
///   env.set_max_dbs(4U)
///   env.open(
///     "/tmp/moon-lmdb-doc-cursor.mdb",
///     flags=@moonlmdb.EnvFlags::nosubdir() | @moonlmdb.EnvFlags::nosync(),
///   )
///   let tags = env.open_database(
///     name="tags",
///     flags=@moonlmdb.DbFlags::create() | @moonlmdb.DbFlags::dupsort(),
///   )
///   tags.clear()
///   env.write_transaction(fn(txn) raise {
///     txn.put(tags, b"fruit", b"banana")
///     txn.put(tags, b"fruit", b"apple")
///     txn.put(tags, b"veg", b"carrot")
///   })
///   env.read_transaction(fn(txn) raise {
///     let cur = txn.open_cursor(tags)
///     assert_eq(cur.set(b"fruit"), Some((b"fruit", b"apple")))
///     assert_eq(cur.count(), 2UL)
///     assert_eq(cur.next_dup(), Some((b"fruit", b"banana")))
///     assert_eq(cur.seek(b"veg"), Some((b"veg", b"carrot")))
///     cur.close()
///   })
///   env.close()
/// }
/// ```
pub fn Environment::open_database(
  self : Environment,
  name? : String,
  flags~ : DbFlags = DbFlags::none(),
) -> Database raise LmdbError {
  self.require_open()
  let bits = flags.bits()
  let creating = (bits & 0x40000U) != 0U
  if creating && self.is_read_only() {
    raise LmdbError::from_code(ERR_READ_ONLY)
  }
  let name_bytes = match name {
    None => None
    Some(n) => {
      let b = @utf8.encode(n)
      validate_cpath(b, "database name")
      Some(b)
    }
  }
  let txn = if self.is_read_only() {
    self.begin_read()
  } else {
    self.begin_write()
  }
  errdefer txn.abort_quiet()
  let dbi = txn.open_dbi_internal(name_bytes, bits)
  txn.commit()
  { env: self, dbi, db_name: name, dropped: false, }
}

///|
/// Begins a read transaction and runs `f`, always ending the transaction before
/// returning. For read-only work; see `write_transaction` for atomic writes.
pub fn[T] Environment::read_transaction(
  self : Environment,
  f : (Transaction) -> T raise,
) -> T raise {
  let txn = self.begin_read()
  errdefer txn.abort_quiet()
  let result = f(txn)
  txn.abort()
  result
}

///|
/// Begins a write transaction, runs `f`, and commits only if `f` succeeds.
/// Any raised error (including a failed commit) rolls the transaction back.
pub fn[T] Environment::write_transaction(
  self : Environment,
  f : (Transaction) -> T raise,
) -> T raise {
  let txn = self.begin_write()
  errdefer txn.abort_quiet()
  let result = f(txn)
  txn.commit()
  result
}
