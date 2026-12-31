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

///|
test "nested transactions commit and roll back independently" {
  with_env(fn(env, _dir) raise {
    let db = env.open_database()
    env.write_transaction(fn(txn) raise {
      txn.put(db, b"parent", b"p")
      let child = txn.begin_nested()
      child.put(db, b"child", b"c")
      assert_eq(child.get(db, b"child"), Some(b"c"))
      assert_eq(child.is_read_only(), false)
      let parent_busy = expect_lmdb_error(() => txn.put(db, b"blocked", b"x"))
      assert_eq(parent_busy.code(), ERR_BUSY)
      let commit_busy = expect_lmdb_error(() => txn.commit())
      assert_eq(commit_busy.code(), ERR_BUSY)
      let abort_busy = expect_lmdb_error(() => txn.abort())
      assert_eq(abort_busy.code(), ERR_BUSY)
      child.commit()
      assert_eq(txn.get(db, b"child"), Some(b"c"))
      let rolled = txn.begin_nested()
      rolled.put(db, b"rolled", b"back")
      rolled.abort()
      assert_eq(txn.get(db, b"rolled"), None)
      let outer_child = txn.begin_nested()
      outer_child.put(db, b"outer_child", b"x")
      let grandchild = outer_child.begin_nested()
      grandchild.put(db, b"grandchild", b"g")
      grandchild.commit()
      assert_eq(outer_child.get(db, b"grandchild"), Some(b"g"))
      outer_child.abort()
      assert_eq(txn.get(db, b"grandchild"), None)
      assert_eq(txn.get(db, b"outer_child"), None)
      txn.put(db, b"after", b"ok")
    })
    assert_eq(db.get(b"parent"), Some(b"p"))
    assert_eq(db.get(b"child"), Some(b"c"))
    assert_eq(db.get(b"after"), Some(b"ok"))
    assert_eq(db.get(b"rolled"), None)
    assert_eq(db.get(b"outer_child"), None)
    assert_eq(db.get(b"grandchild"), None)
  })
}

///|
test "nested transaction guards and outer rollback" {
  with_env(fn(env, _dir) raise {
    let db = env.open_database()
    let txn = env.begin_write()
    let child = txn.begin_nested()
    child.put(db, b"child", b"1")
    child.commit()
    txn.abort()
    assert_eq(db.get(b"child"), None)
    let read_txn = env.begin_read()
    let read_only = expect_lmdb_error(() => read_txn.begin_nested())
    assert_eq(read_only.code(), ERR_READ_ONLY)
    read_txn.abort()
    let txn2 = env.begin_write()
    let child2 = txn2.begin_nested()
    let second_child = expect_lmdb_error(() => txn2.begin_nested())
    assert_eq(second_child.code(), ERR_BUSY)
    child2.abort()
    let parent_cur = txn2.open_cursor(db)
    let child3 = txn2.begin_nested()
    let cursor_busy = expect_lmdb_error(() => parent_cur.first())
    assert_eq(cursor_busy.code(), ERR_BUSY)
    child3.abort()
    assert_eq(parent_cur.first(), None)
    parent_cur.close()
    txn2.abort()
    let txn4 = env.begin_write()
    let child5 = txn4.begin_nested()
    let close_busy = expect_lmdb_error(() => env.close())
    assert_eq(close_busy.code(), ERR_BUSY)
    child5.abort()
    txn4.abort()
    let err = expect_lmdb_error(() => {
      let _ : Unit = env.write_transaction(fn(txn3) raise {
        txn3.put(db, b"outer_ok", b"1")
        let child4 = txn3.begin_nested()
        child4.put(db, b"child_ok", b"2")
        child4.commit()
        raise LmdbError(ERR_INVALID_ARGUMENT, "force rollback")
      })
    })
    assert_eq(err.code(), ERR_INVALID_ARGUMENT)
    assert_eq(db.get(b"outer_ok"), None)
    assert_eq(db.get(b"child_ok"), None)
  })
}

///|
test "named databases can be dropped" {
  with_env(fn(env, _dir) raise {
    let users = env.open_database(name="users", flags=DbFlags::create())
    users.put_string("u1", "alice")
    env.write_transaction(fn(txn) raise { txn.drop_database(users) })
    let closed = expect_lmdb_error(() => users.get_string("u1"))
    assert_eq(closed.code(), ERR_CLOSED)
    let missing = expect_lmdb_error(() => env.open_database(name="users"))
    assert_true(missing.is_not_found())
    let recreated = env.open_database(name="users", flags=DbFlags::create())
    assert_eq(recreated.get_string("u1"), None)
    let doomed = env.open_database(name="doomed", flags=DbFlags::create())
    doomed.put_string("k", "v")
    let txn = env.begin_write()
    txn.drop_database(doomed)
    txn.abort()
    let doomed_closed = expect_lmdb_error(() => doomed.get_string("k"))
    assert_eq(doomed_closed.code(), ERR_CLOSED)
    let doomed_reopened = env.open_database(name="doomed")
    assert_eq(doomed_reopened.get_string("k"), Some("v"))
    let read_txn = env.begin_read()
    let read_only = expect_lmdb_error(() => {
      read_txn.drop_database(doomed_reopened)
    })
    assert_eq(read_only.code(), ERR_READ_ONLY)
    read_txn.abort()
  })
}

///|
test "main database can be dropped" {
  with_env(fn(env, _dir) raise {
    let main = env.open_database()
    main.put_string("m", "v")
    env.write_transaction(fn(txn) raise { txn.drop_database(main) })
    let closed = expect_lmdb_error(() => main.get_string("m"))
    assert_eq(closed.code(), ERR_CLOSED)
    let reopened = env.open_database()
    assert_eq(reopened.get_string("m"), None)
  })
}

///|
test "read transactions can be reset and renewed" {
  with_env(fn(env, _dir) raise {
    let db = env.open_database()
    db.put_string("k", "v1")
    let txn = env.begin_read()
    assert_eq(txn.get(db, b"k"), Some(b"v1"))
    txn.reset()
    assert_false(txn.is_active())
    let inactive = expect_lmdb_error(() => txn.get(db, b"k"))
    assert_eq(inactive.code(), ERR_CLOSED)
    let close_busy = expect_lmdb_error(() => env.close())
    assert_eq(close_busy.code(), ERR_BUSY)
    db.put_string("k", "v2")
    txn.renew()
    assert_true(txn.is_active())
    assert_eq(txn.get(db, b"k"), Some(b"v2"))
    txn.abort()
    txn.abort()
    let closed = expect_lmdb_error(() => txn.get(db, b"k"))
    assert_eq(closed.code(), ERR_CLOSED)
  })
}

///|
test "reset and renew lifecycle guards" {
  with_env(fn(env, _dir) raise {
    let db = env.open_database()
    let wtxn = env.begin_write()
    let write_reset = expect_lmdb_error(() => wtxn.reset())
    assert_eq(write_reset.code(), ERR_INVALID_ARGUMENT)
    wtxn.abort()
    let txn = env.begin_read()
    let renew_before_reset = expect_lmdb_error(() => txn.renew())
    assert_eq(renew_before_reset.code(), ERR_INVALID_ARGUMENT)
    let cur = txn.open_cursor(db)
    let reset_busy = expect_lmdb_error(() => txn.reset())
    assert_eq(reset_busy.code(), ERR_BUSY)
    cur.close()
    txn.reset()
    let reset_again = expect_lmdb_error(() => txn.reset())
    assert_eq(reset_again.code(), ERR_CLOSED)
    txn.renew()
    txn.commit()
    let renew_after_commit = expect_lmdb_error(() => txn.renew())
    assert_eq(renew_after_commit.code(), ERR_INVALID_ARGUMENT)
  })
}
