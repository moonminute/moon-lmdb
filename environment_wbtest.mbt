///|
test "version reports linked LMDB library" {
  let version = lmdb_version()
  assert_true(version.string.has_prefix("LMDB "))
  assert_eq(version.string, lmdb_version_string())
  assert_eq(lmdb_version().major, version.major)
  assert_true(version.minor < 100U)
}

///|
test "environment opens, exposes metadata, syncs, and closes" {
  with_env(fn(env, dir) raise {
    assert_true(env.path().has_prefix(dir))
    assert_eq(env.max_readers(), 16U)
    assert_true(env.max_key_size() > 0)
    let info = env.info()
    assert_true(info.map_size >= 4UL * 1024UL * 1024UL)
    assert_eq(info.max_readers, 16U)
    assert_eq(env.reader_check(), 0U)
    let stat = env.stat()
    assert_eq(stat.entries, 0UL)
    assert_true(stat.page_size > 0U)
    env.sync()
    env.sync(force=false)
  })
}

///|
test "flags can be toggled at runtime" {
  with_env(fn(env, _dir) raise {
    assert_eq(env.flags().bits() & 0x10000U, 0U)
    env.set_flags(EnvFlags::nosync())
    assert_true((env.flags().bits() & 0x10000U) != 0U)
    env.set_flags(EnvFlags::nosync(), on=false)
    assert_eq(env.flags().bits() & 0x10000U, 0U)
  })
}

///|
test "environment can be configured before open and resized while idle" {
  with_env(fn(env, _dir) raise {
    env.set_mapsize(2UL * 1024UL * 1024UL)
    assert_true(env.info().map_size >= 2UL * 1024UL * 1024UL)
    let txn = env.begin_read()
    let busy = expect_lmdb_error(() => env.set_mapsize(3UL * 1024UL * 1024UL))
    assert_eq(busy.code(), ERR_BUSY)
    txn.abort()
    env.set_mapsize(3UL * 1024UL * 1024UL)
    assert_true(env.info().map_size >= 3UL * 1024UL * 1024UL)
  })
}

///|
test "environment lifecycle guards invalid use" {
  let dir = temp_dir()
  errdefer remove_tree(dir)
  let env = Environment::new()
  let not_open = expect_lmdb_error(() => env.begin_read())
  assert_eq(not_open.code(), ERR_INVALID_ARGUMENT)
  env.open(dir)
  let double_open = expect_lmdb_error(() => env.open(dir))
  assert_eq(double_open.code(), ERR_INVALID_ARGUMENT)
  let txn = env.begin_write()
  let busy = expect_lmdb_error(() => env.close())
  assert_eq(busy.code(), ERR_BUSY)
  txn.abort()
  env.close()
  env.close()
  let closed = expect_lmdb_error(() => env.begin_write())
  assert_eq(closed.code(), ERR_CLOSED)
  let closed_stats = expect_lmdb_error(() => env.info())
  assert_eq(closed_stats.code(), ERR_CLOSED)
  remove_tree(dir)
}

///|
test "open failure reports the OS error and keeps the handle usable" {
  let env = Environment::new()
  let err = expect_lmdb_error(() => {
    env.open(join_path(temp_base(), "moonlmdb-missing-dir/sub"))
  })
  assert_true(err.code() > 0)
  assert_false(err.message().is_empty())
  env.close()
  let closed = expect_lmdb_error(() => {
    env.open(join_path(temp_base(), "moonlmdb-other"))
  })
  assert_eq(closed.code(), ERR_CLOSED)
}

///|
test "paths and database names reject empty or NUL input" {
  with_env(fn(env, _dir) raise {
    let bad_name = expect_lmdb_error(() => {
      env.open_database(name="bad\u0000name")
    })
    assert_eq(bad_name.code(), ERR_INVALID_ARGUMENT)
    let empty = expect_lmdb_error(() => Environment::new().open(""))
    assert_eq(empty.code(), ERR_INVALID_ARGUMENT)
  })
}

///|
test "open bytes works with raw paths and nosubdir layout" {
  let dir = temp_dir()
  errdefer remove_tree(dir)
  let env = Environment::new()
  errdefer close_quietly(env)
  let path = dir + "/single-file.db"
  env.open_bytes(@utf8.encode(path), flags=EnvFlags::nosubdir())
  env.set_mapsize(1UL * 1024UL * 1024UL)
  let db = env.open_database()
  db.put_string("k", "v")
  assert_eq(db.get_string("k"), Some("v"))
  env.close()
  remove_tree(dir)
}

///|
test "read-only environment rejects writes and database creation" {
  let dir = temp_dir()
  errdefer remove_tree(dir)
  {
    let env = open_env_at(dir)
    let db = env.open_database(name="items", flags=DbFlags::create())
    db.put_string("a", "1")
    env.close()
  }
  {
    let env = open_env_at(dir, flags=EnvFlags::read_only())
    let db = env.open_database(name="items")
    assert_eq(db.get_string("a"), Some("1"))
    let write = expect_lmdb_error(() => db.put_string("b", "2"))
    assert_eq(write.code(), ERR_READ_ONLY)
    let begin = expect_lmdb_error(() => env.begin_write())
    assert_eq(begin.code(), ERR_READ_ONLY)
    let create = expect_lmdb_error(() => {
      env.open_database(name="new", flags=DbFlags::create())
    })
    assert_eq(create.code(), ERR_READ_ONLY)
    let missing = expect_lmdb_error(() => env.open_database(name="missing"))
    assert_true(missing.code() != 0)
    env.close()
  }
  remove_tree(dir)
}

///|
test "environment lists active readers" {
  with_env(fn(env, _dir) raise {
    assert_eq(env.reader_list().length(), 0)
    let txn = env.begin_read()
    let readers = env.reader_list()
    assert_true(readers.length() >= 1)
    let info = readers[0]
    assert_true(info.pid > 0UL)
    assert_true(!info.thread.is_empty())
    assert_true(info.raw.contains(info.thread))
    match info.txnid {
      Some(_) => ()
      None => @test.fail("expected an active reader txnid")
    }
    txn.abort()
  })
  let dir = temp_dir()
  errdefer remove_tree(dir)
  let env = open_env_at(dir)
  env.close()
  let closed = expect_lmdb_error(() => env.reader_list())
  assert_eq(closed.code(), ERR_CLOSED)
  remove_tree(dir)
}
