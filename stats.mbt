///|
/// Database or environment statistics (`MDB_stat`).
#derive(Eq, @debug.Debug)
pub(all) struct Stat {
  page_size : UInt32
  depth : UInt32
  branch_pages : UInt64
  leaf_pages : UInt64
  overflow_pages : UInt64
  entries : UInt64
}

///|
/// Environment information (`MDB_envinfo`).
#derive(Eq, @debug.Debug)
pub(all) struct EnvInfo {
  map_addr : UInt64
  map_size : UInt64
  last_pgno : UInt64
  last_txnid : UInt64
  max_readers : UInt32
  num_readers : UInt32
}

///|
/// One reader-slot row returned by `Environment::reader_list`.
#derive(Eq, @debug.Debug)
pub(all) struct ReaderInfo {
  pid : UInt64
  thread : String
  txnid : UInt64?
  raw : String
}

///|
/// LMDB library version.
#derive(Eq, @debug.Debug)
pub(all) struct Version {
  major : UInt32
  minor : UInt32
  patch : UInt32
  string : String
}

///|
fn parse_stat(values : FixedArray[UInt64]) -> Stat {
  {
    page_size: values[0].to_uint(),
    depth: values[1].to_uint(),
    branch_pages: values[2],
    leaf_pages: values[3],
    overflow_pages: values[4],
    entries: values[5],
  }
}

///|
/// Version of the linked LMDB library.
pub fn lmdb_version() -> Version {
  let number = mb_lmdb_version_number()
  let string = @utf8.decode_lossy(mb_lmdb_version_string())
  {
    major: ((number >> 32) & 0xFFFF_FFFFUL).to_uint(),
    minor: ((number >> 16) & 0xFFFFUL).to_uint(),
    patch: (number & 0xFFFFUL).to_uint(),
    string,
  }
}

///|
/// Version string of the linked LMDB library, e.g. `LMDB 0.9.31: ...`.
pub fn lmdb_version_string() -> String {
  @utf8.decode_lossy(mb_lmdb_version_string())
}
