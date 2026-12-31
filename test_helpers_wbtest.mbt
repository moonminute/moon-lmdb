// Shared helpers for tests.

///|
fn join_path(dir : String, name : String) -> String {
  if dir.has_suffix("/") || dir.has_suffix("\\") {
    dir + name
  } else {
    dir + "/" + name
  }
}

///|
fn temp_base() -> String {
  for key in ["TMPDIR", "TEMP", "TMP"] {
    if @env.get_env_var(key) is Some(path) {
      if !path.is_empty() {
        return path
      }
    }
  }
  "/tmp"
}

///|
fn temp_dir() -> String {
  let base = temp_base()
  for attempt = 0; attempt < 100; attempt = attempt + 1 {
    let dir = join_path(base, "moonlmdb-\{@env.now()}-\{attempt}")
    if !@fs.path_exists(dir) {
      let created = try {
        @fs.create_dir(dir)
        true
      } catch {
        _ => false
      }
      if created {
        return dir
      }
    }
  }
  abort("failed to create temporary directory")
}

///|
fn remove_tree(path : String) -> Unit {
  if !@fs.path_exists(path) {
    return
  }
  let is_dir = @fs.is_dir(path) catch { _ => false }
  if is_dir {
    let entries = @fs.read_dir(path) catch { _ => return }
    for name in entries {
      remove_tree(join_path(path, name))
    }
    @fs.remove_dir(path) catch {
      _ => ()
    }
  } else {
    @fs.remove_file(path) catch {
      _ => ()
    }
  }
}

///|
fn close_quietly(env : Environment) -> Unit {
  env.close() catch {
    _ => ()
  }
}

///|
fn open_env_at(
  dir : String,
  flags~ : EnvFlags = EnvFlags::none(),
  mapsize~ : UInt64 = 4UL * 1024UL * 1024UL,
) -> Environment raise LmdbError {
  let env = Environment::new()
  env.set_mapsize(mapsize)
  env.set_max_dbs(8U)
  env.set_max_readers(16U)
  env.open(dir, flags~)
  env
}

///|
fn with_env(
  f : (Environment, String) -> Unit raise,
  flags~ : EnvFlags = EnvFlags::none(),
  mapsize~ : UInt64 = 4UL * 1024UL * 1024UL,
) -> Unit raise {
  let dir = temp_dir()
  errdefer remove_tree(dir)
  let env = open_env_at(dir, flags~, mapsize~)
  errdefer close_quietly(env)
  f(env, dir)
  env.close()
  remove_tree(dir)
}

///|
fn[T] expect_lmdb_error(f : () -> T raise) -> LmdbError raise {
  let err = @test.expect_error(f)
  match err {
    LmdbError(_, _) as lmdb_err => lmdb_err
    _ => @test.fail("expected an LmdbError")
  }
}

///|
fn pairs(items : Array[(Bytes, Bytes)]) -> Array[(String, String)] {
  [
    for item in items => {
      (@utf8.decode_lossy(item.0), @utf8.decode_lossy(item.1))
    }
  ]
}
