///|
test "cursor walks keys in sorted order" {
  with_env(fn(env, _dir) raise {
    let db = env.open_database()
    env.write_transaction(fn(txn) raise {
      txn.put(db, b"b", b"2")
      txn.put(db, b"a", b"1")
      txn.put(db, b"d", b"4")
      txn.put(db, b"c", b"3")
    })
    env.read_transaction(fn(txn) raise {
      let cur = txn.open_cursor(db)
      assert_eq(pairs(cur.collect_all()), [
        ("a", "1"),
        ("b", "2"),
        ("c", "3"),
        ("d", "4"),
      ])
      assert_eq(cur.first(), Some((b"a", b"1")))
      assert_eq(cur.op(Next), Some((b"b", b"2")))
      assert_eq(cur.op(Prev), Some((b"a", b"1")))
      assert_eq(cur.next(), Some((b"b", b"2")))
      assert_eq(cur.next(), Some((b"c", b"3")))
      assert_eq(cur.prev(), Some((b"b", b"2")))
      assert_eq(cur.last(), Some((b"d", b"4")))
      assert_eq(cur.seek(b"bb"), Some((b"c", b"3")))
      assert_eq(cur.seek(b"z"), None)
      assert_eq(cur.set(b"b"), Some((b"b", b"2")))
      assert_eq(cur.set(b"x"), None)
      assert_eq(cur.set_key(b"d"), Some((b"d", b"4")))
      assert_eq(cur.current(), Some((b"d", b"4")))
      cur.close()
    })
  })
}

///|
test "cursor supports dupsort databases" {
  with_env(fn(env, _dir) raise {
    let db = env.open_database(
      name="tags",
      flags=DbFlags::create() | DbFlags::dupsort(),
    )
    env.write_transaction(fn(txn) raise {
      txn.put(db, b"fruit", b"banana")
      txn.put(db, b"fruit", b"apple")
      txn.put(db, b"fruit", b"cherry")
      txn.put(db, b"veg", b"carrot")
    })
    env.read_transaction(fn(txn) raise {
      let cur = txn.open_cursor(db)
      assert_eq(pairs(cur.collect_all()), [
        ("fruit", "apple"),
        ("fruit", "banana"),
        ("fruit", "cherry"),
        ("veg", "carrot"),
      ])
      assert_eq(cur.set(b"fruit"), Some((b"fruit", b"apple")))
      assert_eq(cur.count(), 3UL)
      assert_eq(cur.next_dup(), Some((b"fruit", b"banana")))
      assert_eq(cur.prev_dup(), Some((b"fruit", b"apple")))
      assert_eq(cur.last_dup(), Some((b"fruit", b"cherry")))
      assert_eq(cur.first_dup(), Some((b"fruit", b"apple")))
      assert_eq(cur.next_nodup(), Some((b"veg", b"carrot")))
      assert_eq(cur.prev_nodup(), Some((b"fruit", b"cherry")))
      assert_eq(cur.get_both(b"fruit", b"banana"), Some((b"fruit", b"banana")))
      assert_eq(cur.get_both(b"fruit", b"missing"), None)
      assert_eq(cur.get_both_range(b"fruit", b"b"), Some((b"fruit", b"banana")))
      assert_eq(cur.get_both_range(b"fruit", b"z"), None)
      cur.close()
    })
  })
}

///|
test "cursor put and delete modify the database" {
  with_env(fn(env, _dir) raise {
    let db = env.open_database(
      name="tags",
      flags=DbFlags::create() | DbFlags::dupsort(),
    )
    env.write_transaction(fn(txn) raise {
      txn.put(db, b"fruit", b"apple")
      txn.put(db, b"fruit", b"banana")
      let cur = txn.open_cursor(db)
      cur.put(b"fruit", b"cherry")
      cur.put(b"veg", b"carrot")
      cur.put(b"plain", b"value")
      assert_eq(cur.get_both(b"fruit", b"banana"), Some((b"fruit", b"banana")))
      assert_true(cur.delete())
      cur.close()
    })
    assert_eq(db.delete_dup(b"fruit", b"banana"), false)
    assert_eq(db.get(b"fruit"), Some(b"apple"))
    assert_eq(db.get(b"plain"), Some(b"value"))
    env.read_transaction(fn(txn) raise {
      let cur = txn.open_cursor(db)
      assert_eq(pairs(cur.collect_all()), [
        ("fruit", "apple"),
        ("fruit", "cherry"),
        ("plain", "value"),
        ("veg", "carrot"),
      ])
      cur.close()
    })
  })
}

///|
test "cursor lifecycle is guarded" {
  with_env(fn(env, _dir) raise {
    let db = env.open_database()
    let txn = env.begin_write()
    let cur = txn.open_cursor(db)
    assert_false(cur.is_closed())
    let commit_busy = expect_lmdb_error(() => txn.commit())
    assert_eq(commit_busy.code(), ERR_BUSY)
    let abort_busy = expect_lmdb_error(() => txn.abort())
    assert_eq(abort_busy.code(), ERR_BUSY)
    cur.close()
    cur.close()
    assert_true(cur.is_closed())
    txn.commit()
    let closed = expect_lmdb_error(() => cur.first())
    assert_eq(closed.code(), ERR_CLOSED)
    let txn2 = env.begin_read()
    let cur2 = txn2.open_cursor(db)
    let read_only = expect_lmdb_error(() => cur2.put(b"a", b"b"))
    assert_eq(read_only.code(), ERR_READ_ONLY)
    let read_del = expect_lmdb_error(() => cur2.delete())
    assert_eq(read_del.code(), ERR_READ_ONLY)
    cur2.close()
    txn2.abort()
  })
}

///|
test "empty database cursor returns none" {
  with_env(fn(env, _dir) raise {
    let db = env.open_database()
    env.read_transaction(fn(txn) raise {
      let cur = txn.open_cursor(db)
      assert_eq(cur.first(), None)
      assert_eq(cur.last(), None)
      assert_eq(cur.seek(b"a"), None)
      assert_eq(pairs(cur.collect_all()), [])
      cur.close()
    })
  })
}

///|
test "cursor deletes all duplicates for current key" {
  with_env(fn(env, _dir) raise {
    let db = env.open_database(
      name="tags",
      flags=DbFlags::create() | DbFlags::dupsort(),
    )
    db.put(b"fruit", b"apple")
    db.put(b"fruit", b"banana")
    db.put(b"fruit", b"cherry")
    db.put(b"veg", b"carrot")
    let txn = env.begin_write()
    let cur = txn.open_cursor(db)
    assert_eq(cur.set(b"fruit"), Some((b"fruit", b"apple")))
    assert_true(cur.delete_all_duplicates())
    assert_eq(cur.set(b"fruit"), None)
    assert_eq(cur.seek(b"fruit"), Some((b"veg", b"carrot")))
    cur.close()
    txn.commit()
    assert_eq(db.get(b"fruit"), None)
    assert_eq(db.get(b"veg"), Some(b"carrot"))
    let read_txn = env.begin_read()
    let read_cur = read_txn.open_cursor(db)
    let read_only = expect_lmdb_error(() => read_cur.delete_all_duplicates())
    assert_eq(read_only.code(), ERR_READ_ONLY)
    read_cur.close()
    read_txn.abort()
    let plain = env.open_database(name="plain", flags=DbFlags::create())
    plain.put(b"k", b"v")
    let plain_txn = env.begin_write()
    let plain_cur = plain_txn.open_cursor(plain)
    assert_eq(plain_cur.set(b"k"), Some((b"k", b"v")))
    assert_true(plain_cur.delete_all_duplicates())
    assert_eq(plain_cur.set(b"k"), None)
    plain_cur.close()
    plain_txn.commit()
    assert_eq(plain.get(b"k"), None)
    let empty_txn = env.begin_write()
    let empty_cur = empty_txn.open_cursor(plain)
    let unpositioned = expect_lmdb_error(() => empty_cur.delete_all_duplicates())
    assert_eq(unpositioned.code(), 22)
    empty_cur.close()
    empty_txn.abort()
  })
}

///|
test "fixed-size duplicate batch reads page through duplicates" {
  with_env(fn(env, _dir) raise {
    let db = env.open_database(
      name="fixed",
      flags=DbFlags::create() | DbFlags::dupsort() | DbFlags::dup_fixed(),
    )
    env.write_transaction(fn(txn) raise {
      for i = 0; i < 20000; i = i + 1 {
        let value = Bytes::makei(4, j => {
          if j == 0 {
            b'\x00'
          } else if j == 1 {
            b'\x00'
          } else if j == 2 {
            (i / 256).to_byte()
          } else {
            (i % 256).to_byte()
          }
        })
        txn.put(db, b"nums", value)
      }
    })
    env.read_transaction(fn(txn) raise {
      let cur = txn.open_cursor(db)
      assert_eq(cur.set(b"nums"), Some((b"nums", b"\x00\x00\x00\x00")))
      let first = cur.get_fixed_dup_batch(4)
      assert_true(first.length() > 0)
      assert_true(first.length() < 20000)
      let first_len = first.length()
      let second = cur.next_fixed_dup_batch(4)
      assert_true(second.length() > 0)
      assert_eq(first[0], b"\x00\x00\x00\x00")
      let back = cur.prev_fixed_dup_batch(4)
      assert_eq(back.length(), first_len)
      assert_eq(back[0], b"\x00\x00\x00\x00")
      let back_prev = cur.prev_fixed_dup_batch(4)
      assert_true(back_prev.is_empty())
      let mut total = first_len
      let mut page = cur.next_fixed_dup_batch(4)
      assert_eq(page.length(), second.length())
      let mut last = page[page.length() - 1]
      total += page.length()
      page = cur.next_fixed_dup_batch(4)
      while page.length() > 0 {
        total += page.length()
        last = page[page.length() - 1]
        page = cur.next_fixed_dup_batch(4)
      }
      assert_eq(total, 20000)
      assert_eq(last, b"\x00\x00\x4e\x1f")
      cur.close()
    })
    let plain = env.open_database(name="plain", flags=DbFlags::create())
    plain.put(b"k", b"v")
    let txn = env.begin_read()
    let cur = txn.open_cursor(plain)
    assert_eq(cur.set(b"k"), Some((b"k", b"v")))
    let incompatible = expect_lmdb_error(() => cur.get_fixed_dup_batch(4))
    assert_eq(incompatible.code(), MDB_INCOMPATIBLE)
    let bad_size = expect_lmdb_error(() => cur.get_fixed_dup_batch(0))
    assert_eq(bad_size.code(), ERR_INVALID_ARGUMENT)
    cur.close()
    txn.abort()
  })
}

///|
test "fixed-size duplicate batch writes with MDB_MULTIPLE" {
  with_env(fn(env, _dir) raise {
    let db = env.open_database(
      name="fixed",
      flags=DbFlags::create() | DbFlags::dupsort() | DbFlags::dup_fixed(),
    )
    let values : Array[Bytes] = []
    for i = 0; i < 500; i = i + 1 {
      values.push(
        Bytes::makei(4, j => {
          if j == 0 {
            b'\x00'
          } else if j == 1 {
            b'\x00'
          } else if j == 2 {
            (i / 256).to_byte()
          } else {
            (i % 256).to_byte()
          }
        }),
      )
    }
    assert_eq(db.put_fixed_dup_batch(b"nums", values), 500)
    assert_eq(db.get_all_duplicates(b"nums").length(), 500)
    assert_eq(db.get_all_duplicates(b"nums")[0], b"\x00\x00\x00\x00")
    assert_eq(db.get_all_duplicates(b"nums")[499], b"\x00\x00\x01\xf3")
    // Batch write inside explicit transaction can be rolled back atomically.
    let txn = env.begin_write()
    assert_eq(txn.put_fixed_dup_batch(db, b"rolled", values), 500)
    txn.abort()
    assert_eq(db.get_all_duplicates(b"rolled"), [])
    // Reject unpositioned/incorrect usage and invalid batch shapes.
    let bad_shape = expect_lmdb_error(() => {
      db.put_fixed_dup_batch(b"bad", [b"aa", b"bbb"])
    })
    assert_eq(bad_shape.code(), ERR_INVALID_ARGUMENT)
    let empty = expect_lmdb_error(() => db.put_fixed_dup_batch(b"bad", []))
    assert_eq(empty.code(), ERR_INVALID_ARGUMENT)
    let plain = env.open_database(name="plain", flags=DbFlags::create())
    let incompatible = expect_lmdb_error(() => {
      plain.put_fixed_dup_batch(b"k", [b"aa", b"bb"])
    })
    assert_eq(incompatible.code(), MDB_INCOMPATIBLE)
    let read_txn = env.begin_read()
    let cur = read_txn.open_cursor(db)
    let read_only = expect_lmdb_error(() => {
      cur.put_fixed_dup_batch(b"x", [b"aa"])
    })
    assert_eq(read_only.code(), ERR_READ_ONLY)
    cur.close()
    read_txn.abort()
  })
}

///|
test "cursor collects key prefix and range scans" {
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
    env.read_transaction(fn(txn) raise {
      let cur = txn.open_cursor(db)
      assert_eq(pairs(cur.collect_prefix(b"ab")), [("ab", "2"), ("abc", "3")])
      assert_eq(pairs(cur.collect_prefix(b"")), [
        ("a", "1"),
        ("ab", "2"),
        ("abc", "3"),
        ("b", "4"),
        ("ba", "5"),
        ("c", "6"),
      ])
      assert_eq(pairs(cur.collect_prefix(b"z")), [])
      assert_eq(pairs(cur.collect_range(b"ab", end=b"c")), [
        ("ab", "2"),
        ("abc", "3"),
        ("b", "4"),
        ("ba", "5"),
      ])
      assert_eq(pairs(cur.collect_range(b"b")), [
        ("b", "4"),
        ("ba", "5"),
        ("c", "6"),
      ])
      assert_eq(pairs(cur.collect_range(b"a", end=b"a")), [])
      assert_eq(pairs(cur.collect_range(b"z")), [])
      cur.close()
    })
    let tags = env.open_database(
      name="tags",
      flags=DbFlags::create() | DbFlags::dupsort(),
    )
    tags.put(b"fruit", b"apple")
    tags.put(b"fruit", b"banana")
    tags.put(b"veg", b"carrot")
    env.read_transaction(fn(txn) raise {
      let cur = txn.open_cursor(tags)
      assert_eq(pairs(cur.collect_prefix(b"f")), [
        ("fruit", "apple"),
        ("fruit", "banana"),
      ])
      cur.close()
    })
  })
}
