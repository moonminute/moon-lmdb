///|
/// Flags accepted by `Environment::open`. Combine values with `|`.
#derive(Eq, Hash, @debug.Debug)
struct EnvFlags {
  bits : UInt32
}

///|
pub impl Default for EnvFlags with fn default() -> EnvFlags {
  { bits: 0U, }
}

///|
pub impl BitOr for EnvFlags with fn lor(self : EnvFlags, other : EnvFlags) -> EnvFlags {
  { bits: self.bits | other.bits, }
}

///|
/// Returns the raw LMDB flag bits.
pub fn EnvFlags::bits(self : EnvFlags) -> UInt32 {
  self.bits
}

///|
/// No environment flags.
pub fn EnvFlags::none() -> EnvFlags {
  { bits: 0U, }
}

///|
/// Do not use a subdirectory; `path` is the data file itself.
pub fn EnvFlags::nosubdir() -> EnvFlags {
  { bits: 0x4000U, }
}

///|
/// Map at a fixed address (experimental).
pub fn EnvFlags::fixed_map() -> EnvFlags {
  { bits: 0x01U, }
}

///|
/// Do not flush system buffers after commit.
pub fn EnvFlags::nosync() -> EnvFlags {
  { bits: 0x10000U, }
}

///|
/// Open the environment read-only.
///
/// 完整示例：
/// ```moonbit check
/// test {
///   let path = "/tmp/moon-lmdb-doc-readonly.mdb"
///   let env = @moonlmdb.Environment::new()
///   env.set_mapsize(4UL * 1024UL * 1024UL)
///   env.open(
///     path,
///     flags=@moonlmdb.EnvFlags::nosubdir() | @moonlmdb.EnvFlags::nosync(),
///   )
///   let db = env.open_database()
///   db.put_string("k", "v")
///   env.close()
///   let ro = @moonlmdb.Environment::new()
///   ro.set_mapsize(4UL * 1024UL * 1024UL)
///   ro.open(
///     path,
///     flags=@moonlmdb.EnvFlags::nosubdir() | @moonlmdb.EnvFlags::read_only(),
///   )
///   let ro_db = ro.open_database()
///   assert_eq(ro_db.get_string("k"), Some("v"))
///   ro.close()
/// }
/// ```
pub fn EnvFlags::read_only() -> EnvFlags {
  { bits: 0x20000U, }
}

///|
/// Do not flush the meta page after commit.
pub fn EnvFlags::no_meta_sync() -> EnvFlags {
  { bits: 0x40000U, }
}

///|
/// Use a writable memory map.
pub fn EnvFlags::write_map() -> EnvFlags {
  { bits: 0x80000U, }
}

///|
/// Use asynchronous msync with a writable map.
pub fn EnvFlags::map_async() -> EnvFlags {
  { bits: 0x100000U, }
}

///|
/// Tie reader slots to transactions instead of threads.
pub fn EnvFlags::no_tls() -> EnvFlags {
  { bits: 0x200000U, }
}

///|
/// Disable LMDB's internal locking.
pub fn EnvFlags::no_lock() -> EnvFlags {
  { bits: 0x400000U, }
}

///|
/// Disable read-ahead.
pub fn EnvFlags::no_read_ahead() -> EnvFlags {
  { bits: 0x800000U, }
}

///|
/// Do not initialize malloc'd memory before writing it.
pub fn EnvFlags::no_mem_init() -> EnvFlags {
  { bits: 0x1000000U, }
}

///|
/// Flags accepted by `Environment::open_database`. Combine values with `|`.
#derive(Eq, Hash, @debug.Debug)
struct DbFlags {
  bits : UInt32
}

///|
pub impl Default for DbFlags with fn default() -> DbFlags {
  { bits: 0U, }
}

///|
pub impl BitOr for DbFlags with fn lor(self : DbFlags, other : DbFlags) -> DbFlags {
  { bits: self.bits | other.bits, }
}

///|
/// Returns the raw LMDB flag bits.
pub fn DbFlags::bits(self : DbFlags) -> UInt32 {
  self.bits
}

///|
/// No database flags.
pub fn DbFlags::none() -> DbFlags {
  { bits: 0U, }
}

///|
/// Create the named database if it does not exist.
pub fn DbFlags::create() -> DbFlags {
  { bits: 0x40000U, }
}

///|
/// Use reverse string key comparison.
pub fn DbFlags::reverse_key() -> DbFlags {
  { bits: 0x02U, }
}

///|
/// Store multiple sorted duplicate values per key.
///
/// 完整多值用法示例：
/// ```moonbit check
/// test {
///   let env = @moonlmdb.Environment::new()
///   env.set_mapsize(4UL * 1024UL * 1024UL)
///   env.set_max_dbs(4U)
///   env.open(
///     "/tmp/moon-lmdb-doc-dupsort.mdb",
///     flags=@moonlmdb.EnvFlags::nosubdir() | @moonlmdb.EnvFlags::nosync(),
///   )
///   let tags = env.open_database(
///     name="tags",
///     flags=@moonlmdb.DbFlags::create() | @moonlmdb.DbFlags::dupsort(),
///   )
///   tags.clear()
///   // 同一 key 写入多个 value，自动按序去重
///   tags.put(b"fruit", b"banana")
///   tags.put(b"fruit", b"apple")
///   tags.put(b"fruit", b"cherry")
///   assert_eq(tags.get(b"fruit"), Some(b"apple"))
///   // 游标读取全部重复值
///   env.read_transaction(fn(txn) raise {
///     let cur = txn.open_cursor(tags)
///     assert_eq(cur.set(b"fruit"), Some((b"fruit", b"apple")))
///     assert_eq(cur.count(), 3UL)
///     assert_eq(cur.next_dup(), Some((b"fruit", b"banana")))
///     assert_eq(cur.next_dup(), Some((b"fruit", b"cherry")))
///     assert_eq(cur.next_dup(), None)
///     assert_eq(cur.get_both(b"fruit", b"banana"), Some((b"fruit", b"banana")))
///     cur.close()
///   })
///   // 删除单个重复值
///   assert_true(tags.delete_dup(b"fruit", b"banana"))
///   assert_false(tags.delete_dup(b"fruit", b"banana"))
///   // 游标删除当前 key 的全部重复值
///   tags.put(b"fruit", b"date")
///   let txn = env.begin_write()
///   let cur = txn.open_cursor(tags)
///   assert_eq(cur.set(b"fruit"), Some((b"fruit", b"apple")))
///   assert_true(cur.delete_all_duplicates())
///   cur.close()
///   txn.commit()
///   assert_eq(tags.get(b"fruit"), None)
///   env.close()
/// }
/// ```
pub fn DbFlags::dupsort() -> DbFlags {
  { bits: 0x04U, }
}

///|
/// Use native-endian integer keys of identical size.
pub fn DbFlags::integer_key() -> DbFlags {
  { bits: 0x08U, }
}

///|
/// Duplicate values have a fixed size (requires `dupsort`).
pub fn DbFlags::dup_fixed() -> DbFlags {
  { bits: 0x10U, }
}

///|
/// Duplicate values are native-endian integers (requires `dupsort`).
pub fn DbFlags::integer_dup() -> DbFlags {
  { bits: 0x20U, }
}

///|
/// Use reverse string duplicate comparison (requires `dupsort`).
pub fn DbFlags::reverse_dup() -> DbFlags {
  { bits: 0x40U, }
}

///|
/// Flags accepted by `put` and cursor writes. Combine values with `|`.
#derive(Eq, Hash, @debug.Debug)
struct WriteFlags {
  bits : UInt32
}

///|
pub impl Default for WriteFlags with fn default() -> WriteFlags {
  { bits: 0U, }
}

///|
pub impl BitOr for WriteFlags with fn lor(self : WriteFlags, other : WriteFlags) -> WriteFlags {
  { bits: self.bits | other.bits, }
}

///|
/// Returns the raw LMDB flag bits.
pub fn WriteFlags::bits(self : WriteFlags) -> UInt32 {
  self.bits
}

///|
/// No write flags (overwrite an existing value).
pub fn WriteFlags::none() -> WriteFlags {
  { bits: 0U, }
}

///|
/// Fail with `MDB_KEY_EXIST` instead of overwriting an existing value.
pub fn WriteFlags::no_overwrite() -> WriteFlags {
  { bits: 0x10U, }
}

///|
/// Fail with `MDB_KEY_EXIST` when storing an already existing duplicate value.
pub fn WriteFlags::no_dup_data() -> WriteFlags {
  { bits: 0x20U, }
}

///|
/// Overwrite the current cursor item (used with cursor puts).
pub fn WriteFlags::current() -> WriteFlags {
  { bits: 0x40U, }
}

///|
/// Append at the end of the database; keys must be greater than all existing keys.
pub fn WriteFlags::append() -> WriteFlags {
  { bits: 0x20000U, }
}

///|
/// Append a duplicate value at the end of the current duplicate list.
pub fn WriteFlags::append_dup() -> WriteFlags {
  { bits: 0x40000U, }
}

///|
/// Cursor positioning operations.
#derive(Eq, Hash, @debug.Debug)
pub enum CursorOp {
  First
  FirstDup
  GetBoth
  GetBothRange
  GetCurrent
  Last
  LastDup
  Next
  NextDup
  NextNodup
  Prev
  PrevDup
  PrevNodup
  Set
  SetKey
  SetRange
}

///|
fn CursorOp::to_uint(self : CursorOp) -> UInt32 {
  match self {
    First => 0U
    FirstDup => 1U
    GetBoth => 2U
    GetBothRange => 3U
    GetCurrent => 4U
    Last => 6U
    LastDup => 7U
    Next => 8U
    NextDup => 9U
    NextNodup => 11U
    Prev => 12U
    PrevDup => 13U
    PrevNodup => 14U
    Set => 15U
    SetKey => 16U
    SetRange => 17U
  }
}
