///|
test "write transactions commit and abort atomically" {
  with_env(fn(env, _dir) raise {
    let db = env.open_database()
    env.write_transaction(fn(txn) raise {
      txn.put(db, b"tx1", b"one")
      txn.put(db, b"tx2", b"two")
      assert_eq(txn.get(db, b"tx1"), Some(b"one"))
      assert_eq(txn.id() != 0UL, true)
    })
    assert_eq(
      env.read_transaction(fn(txn) raise { txn.get(db, b"tx1") }),
      Some(b"one"),
    )
    let err = expect_lmdb_error(() => {
      let _ : Unit = env.write_transaction(fn(txn) raise {
        txn.put(db, b"tx3", b"three")
        raise LmdbError(ERR_INVALID_ARGUMENT, "force rollback")
      })
    })
    assert_eq(err.code(), ERR_INVALID_ARGUMENT)
    assert_eq(db.get(b"tx3"), None)
    let txn = env.begin_write()
    txn.put(db, b"rolled", b"back")
    txn.abort()
    txn.abort()
    assert_eq(db.get(b"rolled"), None)
    let closed = expect_lmdb_error(() => txn.put(db, b"x", b"y"))
    assert_eq(closed.code(), ERR_CLOSED)
  })
}

///|
test "read-only transactions reject writes and can be committed" {
  with_env(fn(env, _dir) raise {
    let db = env.open_database()
    db.put_string("k", "v")
    let txn = env.begin_read()
    assert_true(txn.is_read_only())
    assert_true(txn.is_active())
    assert_eq(txn.get(db, b"k"), Some(b"v"))
    let write = expect_lmdb_error(() => txn.put(db, b"k", b"other"))
    assert_eq(write.code(), ERR_READ_ONLY)
    let del = expect_lmdb_error(() => txn.delete(db, b"k"))
    assert_eq(del.code(), ERR_READ_ONLY)
    txn.commit()
    assert_false(txn.is_active())
    let closed = expect_lmdb_error(() => txn.get(db, b"k"))
    assert_eq(closed.code(), ERR_CLOSED)
    let read_txn = env.begin_read()
    read_txn.commit()
  })
}

///|
test "read transaction sees a stable snapshot while a writer commits" {
  with_env(fn(env, _dir) raise {
    let db = env.open_database()
    db.put_string("key", "before")
    let reader = env.begin_read()
    db.put_string("key", "after")
    assert_eq(reader.get(db, b"key"), Some(b"before"))
    reader.abort()
    assert_eq(db.get_string("key"), Some("after"))
  })
}

///|
test "no_overwrite and duplicate operations report key conflicts" {
  with_env(fn(env, _dir) raise {
    let db = env.open_database(flags=DbFlags::create() | DbFlags::dupsort())
    db.put(b"k", b"a")
    db.put(b"k", b"b")
    db.put(b"k", b"c")
    let conflict = expect_lmdb_error(() => {
      db.put(b"k", b"c", flags=WriteFlags::no_dup_data())
    })
    assert_true(conflict.is_key_exist())
    assert_eq(conflict.code(), MDB_KEY_EXIST)
    assert_eq(db.delete_dup(b"k", b"b"), true)
    assert_eq(db.delete_dup(b"k", b"b"), false)
    assert_eq(db.delete(b"k"), true)
    assert_eq(db.delete(b"k"), false)
    db.put(b"solo", b"1")
    let overwrite = expect_lmdb_error(() => {
      db.put(b"solo", b"2", flags=WriteFlags::no_overwrite())
    })
    assert_true(overwrite.is_key_exist())
    assert_eq(db.get(b"solo"), Some(b"1"))
  })
}

///|
test "named databases are isolated and keep their flags" {
  with_env(fn(env, _dir) raise {
    let users = env.open_database(name="users", flags=DbFlags::create())
    let tags = env.open_database(
      name="tags",
      flags=DbFlags::create() | DbFlags::dupsort(),
    )
    assert_eq(users.name(), Some("users"))
    assert_eq(tags.name(), Some("tags"))
    users.put_string("u1", "alice")
    tags.put(b"u1", b"a")
    tags.put(b"u1", b"b")
    assert_eq(users.get_string("u1"), Some("alice"))
    assert_eq(tags.get(b"u1"), Some(b"a"))
    assert_eq(env.open_database(name="users").get_string("u1"), Some("alice"))
    let flags = env.read_transaction(fn(txn) raise { txn.database_flags(tags) })
    assert_true((flags.bits() & 0x04U) != 0U)
    assert_eq(users.stat().entries, 1UL)
    assert_eq(tags.stat().entries, 2UL)
    let txn_stat = env.read_transaction(fn(txn) raise { txn.stat(tags) })
    assert_eq(txn_stat.entries, 2UL)
    users.clear()
    tags.clear()
    assert_eq(users.get(b"u1"), None)
    assert_eq(tags.stat().entries, 0UL)
  })
}

///|
test "databases from another environment are rejected" {
  with_env(fn(env1, _dir1) raise {
    with_env(fn(env2, _dir2) raise {
      let foreign = env2.open_database()
      let txn = env1.begin_read()
      let err = expect_lmdb_error(() => txn.put(foreign, b"a", b"b"))
      assert_eq(err.code(), ERR_INVALID_ARGUMENT)
      txn.abort()
    })
  })
}

///|
test "database handles become unusable after their environment closes" {
  let dir = temp_dir()
  errdefer remove_tree(dir)
  let env = open_env_at(dir)
  let db = env.open_database()
  db.put_string("k", "v")
  env.close()
  let err = expect_lmdb_error(() => db.get_string("k"))
  assert_eq(err.code(), ERR_CLOSED)
  remove_tree(dir)
}
