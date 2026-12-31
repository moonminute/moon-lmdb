///|
test "flag values can be combined and inspected" {
  let env_flags = EnvFlags::nosubdir() | EnvFlags::nosync()
  assert_eq(env_flags.bits(), 0x4000U | 0x10000U)
  let env_default : EnvFlags = Default::default()
  assert_eq(env_default.bits(), 0U)
  assert_eq(EnvFlags::read_only().bits(), 0x20000U)
  assert_eq(EnvFlags::write_map().bits(), 0x80000U)
  let db_flags = DbFlags::create() | DbFlags::dupsort() | DbFlags::integer_key()
  assert_eq(db_flags.bits(), 0x40000U | 0x04U | 0x08U)
  let db_default : DbFlags = Default::default()
  assert_eq(db_default.bits(), 0U)
  let write_flags = WriteFlags::no_overwrite() | WriteFlags::append()
  assert_eq(write_flags.bits(), 0x10U | 0x20000U)
  let write_default : WriteFlags = Default::default()
  assert_eq(write_default.bits(), 0U)
  assert_eq(WriteFlags::no_dup_data().bits(), 0x20U)
}
