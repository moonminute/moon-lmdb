///|
/// An LMDB cursor over a database. A cursor belongs to the transaction that
/// opened it; close it before committing or aborting that transaction.
struct Cursor {
  txn : Transaction
  mut handle : UInt64
  mut closed : Bool
}

///|
fn Cursor::require_active(self : Cursor) -> Unit raise LmdbError {
  if self.closed || self.handle == 0UL || !self.txn.active {
    raise LmdbError::from_code(ERR_CLOSED)
  }
  if self.txn.active_children > 0 {
    raise LmdbError(ERR_BUSY, "transaction has an active child transaction")
  }
}

///|
/// True after `close` was called.
pub fn Cursor::is_closed(self : Cursor) -> Bool {
  self.closed
}

///|
/// Closes the cursor. Idempotent. Must be called before its transaction ends.
pub fn Cursor::close(self : Cursor) -> Unit {
  if self.closed {
    return
  }
  self.closed = true
  if self.handle != 0UL && self.txn.active {
    mb_lmdb_cursor_close(self.handle)
    self.txn.open_cursors -= 1
  }
  self.handle = 0UL
}

///|
fn Cursor::step(
  self : Cursor,
  op : CursorOp,
  key : Bytes,
  value : Bytes,
) -> (Bytes, Bytes)? raise LmdbError {
  self.require_active()
  let pair = mb_lmdb_cursor_get(
    self.handle,
    op.to_uint(),
    key,
    key.length(),
    value,
    value.length(),
  )
  let rc = mb_lmdb_last_error().to_int()
  if rc == MDB_NOT_FOUND {
    return None
  }
  check_rc(rc)
  Some((pair[0], pair[1]))
}

///|
/// Low-level cursor positioning. Prefer the named helpers (`first`, `next`,
/// `seek`, ...) for readability. `key` and `value` are inputs for operations
/// that use them (`Set`, `SetKey`, `SetRange`, `GetBoth`, `GetBothRange`).
pub fn Cursor::op(
  self : Cursor,
  op : CursorOp,
  key~ : Bytes = b"",
  value~ : Bytes = b"",
) -> (Bytes, Bytes)? raise LmdbError {
  self.step(op, key, value)
}

///|
/// Positions at the first key/value pair.
pub fn Cursor::first(self : Cursor) -> (Bytes, Bytes)? raise LmdbError {
  self.step(First, b"", b"")
}

///|
/// Positions at the last key/value pair.
pub fn Cursor::last(self : Cursor) -> (Bytes, Bytes)? raise LmdbError {
  self.step(Last, b"", b"")
}

///|
/// Moves to the next key/value pair (including next duplicate value).
pub fn Cursor::next(self : Cursor) -> (Bytes, Bytes)? raise LmdbError {
  self.step(Next, b"", b"")
}

///|
/// Moves to the previous key/value pair (including previous duplicate value).
pub fn Cursor::prev(self : Cursor) -> (Bytes, Bytes)? raise LmdbError {
  self.step(Prev, b"", b"")
}

///|
/// Moves to the first value of the next distinct key.
pub fn Cursor::next_nodup(self : Cursor) -> (Bytes, Bytes)? raise LmdbError {
  self.step(NextNodup, b"", b"")
}

///|
/// Moves to the last value of the previous distinct key.
pub fn Cursor::prev_nodup(self : Cursor) -> (Bytes, Bytes)? raise LmdbError {
  self.step(PrevNodup, b"", b"")
}

///|
/// Positions at the first duplicate value of the current key.
pub fn Cursor::first_dup(self : Cursor) -> (Bytes, Bytes)? raise LmdbError {
  self.step(FirstDup, b"", b"")
}

///|
/// Positions at the last duplicate value of the current key.
pub fn Cursor::last_dup(self : Cursor) -> (Bytes, Bytes)? raise LmdbError {
  self.step(LastDup, b"", b"")
}

///|
/// Moves to the next duplicate value of the current key.
pub fn Cursor::next_dup(self : Cursor) -> (Bytes, Bytes)? raise LmdbError {
  self.step(NextDup, b"", b"")
}

///|
/// Moves to the previous duplicate value of the current key.
pub fn Cursor::prev_dup(self : Cursor) -> (Bytes, Bytes)? raise LmdbError {
  self.step(PrevDup, b"", b"")
}

///|
/// Positions at the exact `key`. Returns `None` if the key does not exist.
pub fn Cursor::set(
  self : Cursor,
  key : Bytes,
) -> (Bytes, Bytes)? raise LmdbError {
  self.step(Set, key, b"")
}

///|
/// Positions at `key` and returns both key and value.
pub fn Cursor::set_key(
  self : Cursor,
  key : Bytes,
) -> (Bytes, Bytes)? raise LmdbError {
  self.step(SetKey, key, b"")
}

///|
/// Positions at the first key greater than or equal to the requested key.
pub fn Cursor::seek(
  self : Cursor,
  key : Bytes,
) -> (Bytes, Bytes)? raise LmdbError {
  self.step(SetRange, key, b"")
}

///|
/// Positions at the exact `key`/`value` pair in a `dupsort` database.
pub fn Cursor::get_both(
  self : Cursor,
  key : Bytes,
  value : Bytes,
) -> (Bytes, Bytes)? raise LmdbError {
  self.step(GetBoth, key, value)
}

///|
/// Positions at `key` and the first value greater than or equal to `value` in
/// a `dupsort` database.
pub fn Cursor::get_both_range(
  self : Cursor,
  key : Bytes,
  value : Bytes,
) -> (Bytes, Bytes)? raise LmdbError {
  self.step(GetBothRange, key, value)
}

///|
/// Returns the key/value pair at the current cursor position.
pub fn Cursor::current(self : Cursor) -> (Bytes, Bytes)? raise LmdbError {
  self.step(GetCurrent, b"", b"")
}

///|
/// Inserts or updates `key`/`value` at the cursor.
pub fn Cursor::put(
  self : Cursor,
  key : Bytes,
  value : Bytes,
  flags~ : WriteFlags = WriteFlags::none(),
) -> Unit raise LmdbError {
  self.require_active()
  if self.txn.read_only {
    raise LmdbError::from_code(ERR_READ_ONLY)
  }
  check_rc(
    mb_lmdb_cursor_put(
      self.handle,
      key,
      key.length(),
      value,
      value.length(),
      flags.bits(),
    ),
  )
}

///|
/// Writes a batch of fixed-size duplicate values for one key in a single
/// `mdb_cursor_put(..., MDB_MULTIPLE)` call.
///
/// Requires a database opened with `DbFlags::dupsort() | DbFlags::dup_fixed()`.
/// `values` must be non-empty and every value must have the same positive byte
/// length. Returns the number of values submitted on success.
pub fn Cursor::put_fixed_dup_batch(
  self : Cursor,
  key : Bytes,
  values : Array[Bytes],
  flags~ : WriteFlags = WriteFlags::none(),
) -> Int32 raise LmdbError {
  self.require_active()
  if self.txn.read_only {
    raise LmdbError::from_code(ERR_READ_ONLY)
  }
  if values.length() == 0 {
    raise LmdbError(ERR_INVALID_ARGUMENT, "values must not be empty")
  }
  let value_size = values[0].length()
  if value_size <= 0 {
    raise LmdbError(ERR_INVALID_ARGUMENT, "values must not be empty")
  }
  for value in values {
    if value.length() != value_size {
      raise LmdbError(
        ERR_INVALID_ARGUMENT,
        "all values must have the same fixed-size length",
      )
    }
  }
  if values.length() > 0x7fff_ffff / value_size {
    raise LmdbError(ERR_INVALID_ARGUMENT, "batch payload is too large")
  }
  let payload = Bytes::makei(values.length() * value_size, i => {
    values[i / value_size][i % value_size]
  })
  check_rc(
    mb_lmdb_cursor_put_fixed_multiple(
      self.handle,
      key,
      key.length(),
      payload,
      payload.length(),
      value_size.reinterpret_as_uint(),
      values.length().reinterpret_as_uint(),
      flags.bits(),
    ),
  )
  values.length()
}

///|
/// Writes a batch of variable-length duplicate values for one key by calling
/// `put` once per value.
///
/// There is no corresponding LMDB batch optimization for variable-length
/// duplicate values: this convenience method does not use `MDB_MULTIPLE`.
/// It returns the number of values submitted (0 for an empty array). If an
/// error occurs inside an explicit transaction, earlier values in the batch
/// may already be written unless the caller aborts the transaction.
pub fn Cursor::put_var_dup_batch(
  self : Cursor,
  key : Bytes,
  values : Array[Bytes],
  flags~ : WriteFlags = WriteFlags::none(),
) -> Int32 raise LmdbError {
  self.require_active()
  if self.txn.read_only {
    raise LmdbError::from_code(ERR_READ_ONLY)
  }
  for value in values {
    self.put(key, value, flags~)
  }
  values.length()
}

///|
/// Deletes the item at the current cursor position. Returns `false` when the
/// cursor is not positioned on an item.
pub fn Cursor::delete(self : Cursor) -> Bool raise LmdbError {
  self.require_active()
  if self.txn.read_only {
    raise LmdbError::from_code(ERR_READ_ONLY)
  }
  let rc = mb_lmdb_cursor_del(self.handle, 0U).to_int()
  if rc == MDB_NOT_FOUND {
    return false
  }
  check_rc(rc)
  true
}

///|
/// Deletes all duplicate values for the current key (`MDB_NODUPDATA`).
///
/// For databases opened with `DbFlags::dupsort()`, the key itself is removed
/// once all of its duplicate values are deleted. On a regular (non-`dupsort`)
/// database LMDB ignores the flag and deletes the current single entry, just
/// like `delete`. Raises LMDB `EINVAL` when the cursor is not positioned on an
/// item.
pub fn Cursor::delete_all_duplicates(self : Cursor) -> Bool raise LmdbError {
  self.require_active()
  if self.txn.read_only {
    raise LmdbError::from_code(ERR_READ_ONLY)
  }
  let rc = mb_lmdb_cursor_del(self.handle, 0x20U).to_int()
  if rc == MDB_NOT_FOUND {
    return false
  }
  check_rc(rc)
  true
}

///|
const CURSOR_GET_MULTIPLE : UInt32 = 5U

///|
const CURSOR_NEXT_MULTIPLE : UInt32 = 10U

///|
const CURSOR_PREV_MULTIPLE : UInt32 = 18U

///|
fn Cursor::fixed_size_multiple(
  self : Cursor,
  op : UInt32,
  value_size : Int32,
) -> Array[Bytes] raise LmdbError {
  self.require_active()
  if value_size <= 0 {
    raise LmdbError(ERR_INVALID_ARGUMENT, "value_size must be positive")
  }
  let fixed = mb_lmdb_cursor_get_fixed_multiple(
    self.handle,
    op,
    value_size.reinterpret_as_uint(),
  )
  let rc = mb_lmdb_last_error().to_int()
  if rc == MDB_NOT_FOUND {
    return []
  }
  check_rc(rc)
  let values : Array[Bytes] = []
  for item in fixed {
    values.push(item)
  }
  values
}

///|
/// Reads up to one LMDB page of fixed-size duplicate values starting at the
/// current cursor position (`MDB_GET_MULTIPLE`).
///
/// Only valid for databases opened with
/// `DbFlags::dupsort() | DbFlags::dup_fixed()`. `value_size` is the fixed byte
/// length of every duplicate value. Returns an empty array when no more values
/// are available.
pub fn Cursor::get_fixed_dup_batch(
  self : Cursor,
  value_size : Int32,
) -> Array[Bytes] raise LmdbError {
  self.fixed_size_multiple(CURSOR_GET_MULTIPLE, value_size)
}

///|
/// Reads the next LMDB page of fixed-size duplicate values
/// (`MDB_NEXT_MULTIPLE`). Returns an empty array when exhausted.
pub fn Cursor::next_fixed_dup_batch(
  self : Cursor,
  value_size : Int32,
) -> Array[Bytes] raise LmdbError {
  self.fixed_size_multiple(CURSOR_NEXT_MULTIPLE, value_size)
}

///|
/// Reads the previous LMDB page of fixed-size duplicate values
/// (`MDB_PREV_MULTIPLE`). Returns an empty array when no previous page exists.
pub fn Cursor::prev_fixed_dup_batch(
  self : Cursor,
  value_size : Int32,
) -> Array[Bytes] raise LmdbError {
  self.fixed_size_multiple(CURSOR_PREV_MULTIPLE, value_size)
}

///|
/// Number of duplicate values for the current key.///|
/// Number of duplicate values for the current key.
pub fn Cursor::count(self : Cursor) -> UInt64 raise LmdbError {
  self.require_active()
  check_i64(mb_lmdb_cursor_count(self.handle))
}

///|
/// Collects all items from the beginning of the database in cursor order.
/// The cursor is left after the last item and remains open.
pub fn Cursor::collect_all(
  self : Cursor,
) -> Array[(Bytes, Bytes)] raise LmdbError {
  self.require_active()
  let items : Array[(Bytes, Bytes)] = []
  let mut item = self.first()
  while item is Some(pair) {
    items.push(pair)
    item = self.next()
  }
  items
}
