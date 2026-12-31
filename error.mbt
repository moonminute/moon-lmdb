///|
/// Error raised by LMDB operations.
///
/// `code` is the negative LMDB status code (`MDB_*`) for errors returned by
/// LMDB, or a positive binding error code (`ERR_*`).
pub(all) suberror LmdbError {
  LmdbError(Int32, String)
}

///|
pub impl Show for LmdbError with fn output(self : LmdbError, logger) {
  let LmdbError(code, message) = self
  logger <+ "LMDB error \{code}: \{message}"
}

///|
/// Reasonable minimum key/data pair not found (LMDB `MDB_NOTFOUND`).
pub const MDB_NOT_FOUND : Int32 = -30798

///|
/// Key/data pair already exists (LMDB `MDB_KEYEXIST`).
pub const MDB_KEY_EXIST : Int32 = -30799

///|
/// Environment mapsize reached (LMDB `MDB_MAP_FULL`).
pub const MDB_MAP_FULL : Int32 = -30792

///|
/// Environment maxdbs reached (LMDB `MDB_DBS_FULL`).
pub const MDB_DBS_FULL : Int32 = -30791

///|
/// Environment maxreaders reached (LMDB `MDB_READERS_FULL`).
pub const MDB_READERS_FULL : Int32 = -30790

///|
/// Transaction is invalid or must abort (LMDB `MDB_BAD_TXN`).
pub const MDB_BAD_TXN : Int32 = -30782

///|
/// Unsupported key/data/DB name size (LMDB `MDB_BAD_VALSIZE`).
pub const MDB_BAD_VALSIZE : Int32 = -30781

///|
/// Operation and database flags are incompatible (LMDB `MDB_INCOMPATIBLE`).
pub const MDB_INCOMPATIBLE : Int32 = -30784

///|
/// Invalid or empty argument supplied to this binding.
pub const ERR_INVALID_ARGUMENT : Int32 = 10001

///|
/// The handle has already been closed or its transaction has ended.
pub const ERR_CLOSED : Int32 = 10002

///|
/// A transaction or environment still owns child resources.
pub const ERR_BUSY : Int32 = 10003

///|
/// A value for a `*_string` API is not valid UTF-8.
pub const ERR_INVALID_UTF8 : Int32 = 10004

///|
/// The operation requires a writable environment or transaction.
pub const ERR_READ_ONLY : Int32 = 10005

///|
/// The C bridge could not allocate temporary memory.
pub const ERR_OUT_OF_MEMORY : Int32 = -1

///|
fn custom_error_message(code : Int32) -> String {
  match code {
    ERR_INVALID_ARGUMENT => "invalid argument"
    ERR_CLOSED => "handle is closed or inactive"
    ERR_BUSY => "child transactions or cursors are still open"
    ERR_INVALID_UTF8 => "value is not valid UTF-8"
    ERR_READ_ONLY => "operation requires a writable environment or transaction"
    ERR_OUT_OF_MEMORY => "C bridge out of memory"
    _ => "unknown LMDB binding error"
  }
}

///|
fn LmdbError::from_code(code : Int32) -> LmdbError {
  let message = if code == ERR_OUT_OF_MEMORY || code >= ERR_INVALID_ARGUMENT {
    custom_error_message(code)
  } else {
    @utf8.decode_lossy(mb_lmdb_strerror(code))
  }
  LmdbError(code, message)
}

///|
fn check_rc(rc : Int32) -> Unit raise LmdbError {
  if rc != 0 {
    raise LmdbError::from_code(rc)
  }
}

///|
fn check_i64(value : Int64) -> UInt64 raise LmdbError {
  if value < 0L {
    raise LmdbError::from_code(value.to_int())
  }
  value.reinterpret_as_uint64()
}

///|
/// Returns the numeric error code carried by this error.
pub fn LmdbError::code(self : LmdbError) -> Int32 {
  match self {
    LmdbError(code, _) => code
  }
}

///|
/// Returns the human-readable message carried by this error.
pub fn LmdbError::message(self : LmdbError) -> String {
  match self {
    LmdbError(_, message) => message
  }
}

///|
/// True when the error is LMDB `MDB_NOTFOUND`.
pub fn LmdbError::is_not_found(self : LmdbError) -> Bool {
  self.code() == MDB_NOT_FOUND
}

///|
/// True when the error is LMDB `MDB_KEYEXIST`.
///
/// 完整示例：
/// ```moonbit check
/// test {
///   let env = @moonlmdb.Environment::new()
///   env.set_mapsize(4UL * 1024UL * 1024UL)
///   env.open(
///     "/tmp/moon-lmdb-doc-error.mdb",
///     flags=@moonlmdb.EnvFlags::nosubdir() | @moonlmdb.EnvFlags::nosync(),
///   )
///   let db = env.open_database()
///   db.clear()
///   db.put(b"key", b"value")
///   let conflict = try {
///     db.put(b"key", b"other", flags=@moonlmdb.WriteFlags::no_overwrite())
///     false
///   } catch {
///     err => err.is_key_exist()
///   }
///   assert_true(conflict)
///   env.close()
/// }
/// ```
pub fn LmdbError::is_key_exist(self : LmdbError) -> Bool {
  self.code() == MDB_KEY_EXIST
}
