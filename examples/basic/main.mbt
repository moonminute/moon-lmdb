///|
fn main {
  run() catch {
    err => println("example failed: \{err}")
  }
}

///|
fn run() -> Unit raise {
  let path = "moon-lmdb-example.mdb"
  println("LMDB version: \{@moonlmdb.lmdb_version().string}")

  let env = @moonlmdb.Environment::new()
  env.set_mapsize(8UL * 1024UL * 1024UL)
  env.set_max_dbs(4U)
  env.open(
    path,
    flags=@moonlmdb.EnvFlags::nosubdir() | @moonlmdb.EnvFlags::nosync(),
  )

  // Named database, created if missing.
  let users = env.open_database(
    name="users",
    flags=@moonlmdb.DbFlags::create() | @moonlmdb.DbFlags::dupsort(),
  )
  env.write_transaction(fn(txn) raise {
    txn.put(users, b"alice", b"admin")
    txn.put(users, b"alice", b"editor")
    txn.put(users, b"bob", b"viewer")
  })

  // High-level automatic transaction API.
  users.put(b"carol", b"viewer")
  println("carol -> \{users.get_string("carol").unwrap()}")

  // Cursor iteration over sorted keys and duplicate values.
  env.read_transaction(fn(txn) raise {
    let cursor = txn.open_cursor(users)
    let mut item = cursor.first()
    while item is Some((key, value)) {
      println("  \{@utf8.decode_lossy(key)} -> \{@utf8.decode_lossy(value)}")
      item = cursor.next()
    }
    cursor.close()
  })

  // Read-only snapshot.
  let snapshot = env.begin_read()
  println(
    "alice -> \{@utf8.decode_lossy(snapshot.get(users, b"alice").unwrap())}",
  )
  snapshot.abort()

  println("entries: \{users.stat().entries}")
  env.close()
  println("example finished (data file: \{path})")
}
