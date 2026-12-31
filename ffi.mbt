// Low-level C bridge declarations. Not part of the public API.

///|
extern "c" fn mb_lmdb_last_error() -> Int32 = "mb_lmdb_last_error"

///|
extern "c" fn mb_lmdb_strerror(rc : Int32) -> Bytes = "mb_lmdb_strerror"

///|
extern "c" fn mb_lmdb_version_string() -> Bytes = "mb_lmdb_version_string"

///|
extern "c" fn mb_lmdb_version_number() -> UInt64 = "mb_lmdb_version_number"

///|
extern "c" fn mb_lmdb_env_create() -> Int64 = "mb_lmdb_env_create"

///|
extern "c" fn mb_lmdb_env_close(env : UInt64) -> Unit = "mb_lmdb_env_close"

///|
#borrow(path)
extern "c" fn mb_lmdb_env_open(
  env : UInt64,
  path : Bytes,
  path_len : Int32,
  flags : UInt32,
  mode : UInt32,
) -> Int32 = "mb_lmdb_env_open"

///|
extern "c" fn mb_lmdb_env_set_mapsize(env : UInt64, size : UInt64) -> Int32 = "mb_lmdb_env_set_mapsize"

///|
extern "c" fn mb_lmdb_env_set_maxdbs(env : UInt64, dbs : UInt32) -> Int32 = "mb_lmdb_env_set_maxdbs"

///|
extern "c" fn mb_lmdb_env_set_maxreaders(
  env : UInt64,
  readers : UInt32,
) -> Int32 = "mb_lmdb_env_set_maxreaders"

///|
extern "c" fn mb_lmdb_env_get_maxreaders(env : UInt64) -> Int64 = "mb_lmdb_env_get_maxreaders"

///|
extern "c" fn mb_lmdb_env_get_maxkeysize(env : UInt64) -> Int32 = "mb_lmdb_env_get_maxkeysize"

///|
extern "c" fn mb_lmdb_env_set_flags(
  env : UInt64,
  flags : UInt32,
  onoff : Int32,
) -> Int32 = "mb_lmdb_env_set_flags"

///|
extern "c" fn mb_lmdb_env_get_flags(env : UInt64) -> Int64 = "mb_lmdb_env_get_flags"

///|
extern "c" fn mb_lmdb_env_sync(env : UInt64, force : Int32) -> Int32 = "mb_lmdb_env_sync"

///|
#borrow(path)
extern "c" fn mb_lmdb_env_copy(
  env : UInt64,
  path : Bytes,
  path_len : Int32,
  compact : Int32,
) -> Int32 = "mb_lmdb_env_copy"

///|
extern "c" fn mb_lmdb_env_get_path(env : UInt64) -> Bytes = "mb_lmdb_env_get_path"

///|
extern "c" fn mb_lmdb_reader_check(env : UInt64) -> Int64 = "mb_lmdb_reader_check"

///|
extern "c" fn mb_lmdb_reader_list(env : UInt64) -> Bytes = "mb_lmdb_reader_list"

///|
extern "c" fn mb_lmdb_env_info(env : UInt64) -> FixedArray[UInt64] = "mb_lmdb_env_info"

///|
extern "c" fn mb_lmdb_txn_begin(
  env : UInt64,
  parent : UInt64,
  flags : UInt32,
) -> Int64 = "mb_lmdb_txn_begin"

///|
extern "c" fn mb_lmdb_txn_reset(txn : UInt64) -> Unit = "mb_lmdb_txn_reset"

///|
extern "c" fn mb_lmdb_txn_renew(txn : UInt64) -> Int32 = "mb_lmdb_txn_renew"

///|
extern "c" fn mb_lmdb_txn_commit(txn : UInt64) -> Int32 = "mb_lmdb_txn_commit"

///|
extern "c" fn mb_lmdb_txn_abort(txn : UInt64) -> Unit = "mb_lmdb_txn_abort"

///|
extern "c" fn mb_lmdb_txn_id(txn : UInt64) -> UInt64 = "mb_lmdb_txn_id"

///|
#borrow(name)
extern "c" fn mb_lmdb_dbi_open(
  txn : UInt64,
  name : Bytes,
  name_len : Int32,
  flags : UInt32,
) -> Int64 = "mb_lmdb_dbi_open"

///|
extern "c" fn mb_lmdb_drop(txn : UInt64, dbi : UInt32, del : Int32) -> Int32 = "mb_lmdb_drop"

///|
extern "c" fn mb_lmdb_dbi_flags(txn : UInt64, dbi : UInt32) -> Int64 = "mb_lmdb_dbi_flags"

///|
extern "c" fn mb_lmdb_stat(txn : UInt64, dbi : UInt32) -> FixedArray[UInt64] = "mb_lmdb_stat"

///|
#borrow(key)
extern "c" fn mb_lmdb_get(
  txn : UInt64,
  dbi : UInt32,
  key : Bytes,
  key_len : Int32,
) -> Bytes = "mb_lmdb_get"

///|
#borrow(key, val)
extern "c" fn mb_lmdb_put(
  txn : UInt64,
  dbi : UInt32,
  key : Bytes,
  key_len : Int32,
  val : Bytes,
  val_len : Int32,
  flags : UInt32,
) -> Int32 = "mb_lmdb_put"

///|
#borrow(key, val)
extern "c" fn mb_lmdb_del(
  txn : UInt64,
  dbi : UInt32,
  key : Bytes,
  key_len : Int32,
  val : Bytes,
  val_len : Int32,
  has_val : Int32,
) -> Int32 = "mb_lmdb_del"

///|
extern "c" fn mb_lmdb_cursor_open(txn : UInt64, dbi : UInt32) -> Int64 = "mb_lmdb_cursor_open"

///|
extern "c" fn mb_lmdb_cursor_close(cursor : UInt64) -> Unit = "mb_lmdb_cursor_close"

///|
#borrow(key, val)
extern "c" fn mb_lmdb_cursor_get(
  cursor : UInt64,
  op : UInt32,
  key : Bytes,
  key_len : Int32,
  val : Bytes,
  val_len : Int32,
) -> FixedArray[Bytes] = "mb_lmdb_cursor_get"

///|
#borrow(key, val)
extern "c" fn mb_lmdb_cursor_put(
  cursor : UInt64,
  key : Bytes,
  key_len : Int32,
  val : Bytes,
  val_len : Int32,
  flags : UInt32,
) -> Int32 = "mb_lmdb_cursor_put"

///|
extern "c" fn mb_lmdb_cursor_get_fixed_multiple(
  cursor : UInt64,
  op : UInt32,
  value_size : UInt32,
) -> FixedArray[Bytes] = "mb_lmdb_cursor_get_fixed_multiple"

///|
#borrow(key, payload)
extern "c" fn mb_lmdb_cursor_put_fixed_multiple(
  cursor : UInt64,
  key : Bytes,
  key_len : Int32,
  payload : Bytes,
  payload_len : Int32,
  value_size : UInt32,
  count : UInt32,
  flags : UInt32,
) -> Int32 = "mb_lmdb_cursor_put_fixed_multiple"

///|
extern "c" fn mb_lmdb_cursor_del(cursor : UInt64, flags : UInt32) -> Int32 = "mb_lmdb_cursor_del"

///|
extern "c" fn mb_lmdb_cursor_count(cursor : UInt64) -> Int64 = "mb_lmdb_cursor_count"
