///|
test "binary keys and values round-trip without UTF-8 assumptions" {
  with_env(fn(env, _dir) raise {
    let db = env.open_database()
    let key = b"key\x00with\x01bytes"
    let value = b"\x00\xffpayload\x00"
    db.put(key, value)
    assert_eq(db.get(key), Some(value))
    assert_true(db.contains(key))
    assert_false(db.contains(b"absent"))
    assert_eq(db.delete(key), true)
    assert_eq(db.get(key), None)
  })
}

///|
test "string helpers handle Unicode and reject invalid UTF-8 values" {
  with_env(fn(env, _dir) raise {
    let db = env.open_database()
    db.put_string("你好", "世界🌍")
    assert_eq(db.get_string("你好"), Some("世界🌍"))
    assert_true(db.contains_string("你好"))
    assert_eq(db.get_string("missing"), None)
    assert_eq(db.delete_string("你好"), true)
    assert_false(db.contains_string("你好"))
    db.put(b"bad", b"\xff\xfe")
    let err = expect_lmdb_error(() => db.get_string("bad"))
    assert_eq(err.code(), ERR_INVALID_UTF8)
  })
}

///|
test "large values spill into overflow pages" {
  with_env(fn(env, _dir) raise {
    let db = env.open_database()
    let key = b"big"
    let value = @utf8.encode(String::make(200000, 'x'))
    db.put(key, value)
    assert_eq(db.get(key), Some(value))
    let stat = db.stat()
    assert_eq(stat.entries, 1UL)
    assert_true(stat.overflow_pages > 0UL)
  })
}

///|
test "committed data survives reopen and environment copies are usable" {
  let dir = temp_dir()
  errdefer remove_tree(dir)
  let copy_dir = temp_dir()
  errdefer remove_tree(copy_dir)
  {
    let env = open_env_at(dir)
    errdefer close_quietly(env)
    let db = env.open_database()
    db.put_string("persist", "yes")
    env.close()
  }
  {
    let env = open_env_at(dir)
    errdefer close_quietly(env)
    let db = env.open_database()
    assert_eq(db.get_string("persist"), Some("yes"))
    let before = env.info().last_txnid
    db.put_string("persist", "new")
    assert_true(env.info().last_txnid > before)
    env.copy(copy_dir)
    env.close()
  }
  {
    let copied = open_env_at(copy_dir)
    errdefer close_quietly(copied)
    let db = copied.open_database()
    assert_eq(db.get_string("persist"), Some("new"))
    copied.close()
  }
  remove_tree(copy_dir)
  remove_tree(dir)
}

///|
test "stats reflect inserts and clear empties the database" {
  with_env(fn(env, _dir) raise {
    let db = env.open_database()
    assert_eq(db.stat().entries, 0UL)
    env.write_transaction(fn(txn) raise {
      for i = 0; i < 20; i = i + 1 {
        txn.put(db, @utf8.encode("k\{i}"), @utf8.encode("v\{i}"))
      }
    })
    assert_eq(db.stat().entries, 20UL)
    db.clear()
    assert_eq(db.stat().entries, 0UL)
    assert_eq(db.get(b"k0"), None)
  })
}

///|
test "get_all_duplicates returns only one key's sorted values" {
  with_env(fn(env, _dir) raise {
    let tags = env.open_database(
      name="tags",
      flags=DbFlags::create() | DbFlags::dupsort(),
    )
    tags.put(b"fruit", b"banana")
    tags.put(b"fruit", b"apple")
    tags.put(b"fruit", b"cherry")
    tags.put(b"fruit", b"fig")
    tags.put(b"veg", b"carrot")
    assert_eq(tags.get_all_duplicates(b"fruit"), [
      b"apple", b"banana", b"cherry", b"fig",
    ])
    assert_eq(tags.get_all_duplicates(b"missing"), [])
    env.write_transaction(fn(txn) raise {
      txn.put(tags, b"uncommitted", b"x")
      assert_eq(txn.get_all_duplicates(tags, b"uncommitted"), [b"x"])
    })
    let plain = env.open_database(name="plain", flags=DbFlags::create())
    plain.put(b"k", b"v")
    assert_eq(plain.get_all_duplicates(b"k"), [b"v"])
    assert_eq(plain.get_all_duplicates(b"absent"), [])
  })
}

///|
test "variable-length duplicate batch writes are atomic and sorted" {
  with_env(fn(env, _dir) raise {
    let tags = env.open_database(
      name="tags",
      flags=DbFlags::create() | DbFlags::dupsort(),
    )
    assert_eq(
      tags.put_var_dup_batch(b"fruit", [b"gamma", b"alpha", b"beta"]),
      3,
    )
    assert_eq(tags.get_all_duplicates(b"fruit"), [b"alpha", b"beta", b"gamma"])
    assert_eq(tags.put_var_dup_batch(b"empty", []), 0)
    assert_eq(tags.get_all_duplicates(b"empty"), [])
    tags.put(b"dup", b"a")
    let conflict = expect_lmdb_error(() => {
      tags.put_var_dup_batch(
        b"dup",
        [b"b", b"a"],
        flags=WriteFlags::no_dup_data(),
      )
    })
    assert_true(conflict.is_key_exist())
    assert_eq(tags.get_all_duplicates(b"dup"), [b"a"])
    let txn = env.begin_write()
    assert_eq(txn.put_var_dup_batch(tags, b"rolled", [b"x", b"yy"]), 2)
    txn.abort()
    assert_eq(tags.get_all_duplicates(b"rolled"), [])
  })
}

///|
test "count_duplicates counts one key without reading all values" {
  with_env(fn(env, _dir) raise {
    let tags = env.open_database(
      name="tags",
      flags=DbFlags::create() | DbFlags::dupsort(),
    )
    tags.put(b"fruit", b"banana")
    tags.put(b"fruit", b"apple")
    tags.put(b"fruit", b"cherry")
    assert_eq(tags.count_duplicates(b"fruit"), 3UL)
    assert_eq(tags.count_duplicates(b"missing"), 0UL)
    assert_eq(tags.count_duplicates(b"veg"), 0UL)
    let plain = env.open_database(name="plain", flags=DbFlags::create())
    plain.put(b"k", b"v")
    assert_eq(plain.count_duplicates(b"k"), 1UL)
    assert_eq(plain.count_duplicates(b"missing"), 0UL)
    env.write_transaction(fn(txn) raise {
      txn.put(tags, b"uncommitted", b"x")
      assert_eq(txn.count_duplicates(tags, b"uncommitted"), 1UL)
    })
  })
}

///|
test "delete_prefix and delete_range remove matching entries" {
  with_env(fn(env, _dir) raise {
    let db = env.open_database()
    env.write_transaction(fn(txn) raise {
      txn.put(db, b"a", b"1")
      txn.put(db, b"ab", b"2")
      txn.put(db, b"abc", b"3")
      txn.put(db, b"b", b"4")
      txn.put(db, b"ba", b"5")
      txn.put(db, b"c", b"6")
    })
    assert_eq(db.delete_prefix(b"ab"), 2)
    assert_eq(db.get(b"a"), Some(b"1"))
    assert_eq(db.get(b"ab"), None)
    assert_eq(db.get(b"abc"), None)
    assert_eq(db.get(b"b"), Some(b"4"))
    assert_eq(db.delete_range(b"b", end=b"c"), 2)
    assert_eq(db.get(b"b"), None)
    assert_eq(db.get(b"ba"), None)
    assert_eq(db.get(b"c"), Some(b"6"))
    assert_eq(db.delete_range(b"c", end=b"c"), 0UL)
    assert_eq(db.delete_range(b"c"), 1UL)
    assert_eq(db.get(b"c"), None)
    let tags = env.open_database(
      name="tags",
      flags=DbFlags::create() | DbFlags::dupsort(),
    )
    tags.put(b"fruit", b"apple")
    tags.put(b"fruit", b"banana")
    tags.put(b"veg", b"carrot")
    assert_eq(tags.delete_prefix(b"fruit"), 2)
    assert_eq(tags.get(b"fruit"), None)
    assert_eq(tags.get(b"veg"), Some(b"carrot"))
    let read_txn = env.begin_read()
    let read_only = expect_lmdb_error(() => read_txn.delete_prefix(tags, b"veg"))
    assert_eq(read_only.code(), ERR_READ_ONLY)
    read_txn.abort()
    let txn = env.begin_write()
    assert_eq(txn.delete_range(tags, b"veg"), 1UL)
    txn.abort()
    assert_eq(tags.get(b"veg"), Some(b"carrot"))
  })
}
