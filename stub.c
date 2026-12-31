/*
 * moon-lmdb C bridge.
 *
 * Original code for moon-lmdb, licensed under the MIT License (see LICENSE).
 * It links against the system LMDB library through <lmdb.h>. LMDB is licensed
 * under the OpenLDAP Public License 2.8 (see THIRD_PARTY_NOTICES.md and
 * licenses/OLDAP-2.8.txt).
 */
#include <lmdb.h>
#include <moonbit.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

#if defined(_MSC_VER)
#define MB_TLS __declspec(thread)
#else
#define MB_TLS _Thread_local
#endif

/* Bridge-private error for failed temporary C allocations. */
#define MB_ERR_NOMEM (-1)
/* Must match ERR_INVALID_ARGUMENT in error.mbt. */
#define MB_ERR_INVALID_ARGUMENT 10001

/* Last LMDB status for calls that return copied payload instead of a status. */
static MB_TLS int32_t mb_last_rc = 0;

static moonbit_bytes_t mb_bytes_from(const void *src, size_t len) {
  if (len > (size_t)INT32_MAX) {
    len = 0;
  }
  moonbit_bytes_t out = moonbit_make_bytes_raw((int32_t)len);
  if (len > 0 && src != NULL) {
    memcpy(out, src, len);
  }
  return out;
}

static char *mb_copy_cstr(moonbit_bytes_t data, int32_t len) {
  if (len < 0) {
    return NULL;
  }
  char *s = (char *)malloc((size_t)len + 1);
  if (s == NULL) {
    return NULL;
  }
  if (len > 0) {
    memcpy(s, data, (size_t)len);
  }
  s[len] = '\0';
  return s;
}

static MDB_env *mb_env(uint64_t h) {
  return (MDB_env *)(uintptr_t)h;
}

static MDB_txn *mb_txn(uint64_t h) {
  return (MDB_txn *)(uintptr_t)h;
}

static MDB_cursor *mb_cursor(uint64_t h) {
  return (MDB_cursor *)(uintptr_t)h;
}

MOONBIT_FFI_EXPORT int32_t mb_lmdb_last_error(void) {
  return mb_last_rc;
}

MOONBIT_FFI_EXPORT moonbit_bytes_t mb_lmdb_strerror(int32_t rc) {
  const char *s = mdb_strerror((int)rc);
  if (s == NULL) {
    return mb_bytes_from("", 0);
  }
  return mb_bytes_from(s, strlen(s));
}

MOONBIT_FFI_EXPORT moonbit_bytes_t mb_lmdb_version_string(void) {
  int major = 0, minor = 0, patch = 0;
  const char *s = mdb_version(&major, &minor, &patch);
  if (s == NULL) {
    return mb_bytes_from("", 0);
  }
  return mb_bytes_from(s, strlen(s));
}

MOONBIT_FFI_EXPORT uint64_t mb_lmdb_version_number(void) {
  int major = 0, minor = 0, patch = 0;
  (void)mdb_version(&major, &minor, &patch);
  return ((uint64_t)(uint32_t)major << 32) |
         ((uint64_t)(uint32_t)minor << 16) |
         (uint64_t)(uint32_t)patch;
}

MOONBIT_FFI_EXPORT int64_t mb_lmdb_env_create(void) {
  MDB_env *env = NULL;
  int rc = mdb_env_create(&env);
  if (rc != 0) {
    return (int64_t)rc;
  }
  return (int64_t)(uintptr_t)env;
}

MOONBIT_FFI_EXPORT void mb_lmdb_env_close(uint64_t env) {
  mdb_env_close(mb_env(env));
}

MOONBIT_FFI_EXPORT int32_t mb_lmdb_env_open(
    uint64_t env,
    moonbit_bytes_t path,
    int32_t path_len,
    uint32_t flags,
    uint32_t mode) {
  char *p = mb_copy_cstr(path, path_len);
  if (p == NULL) {
    return MB_ERR_NOMEM;
  }
  int rc = mdb_env_open(mb_env(env), p, (unsigned int)flags, (mdb_mode_t)mode);
  free(p);
  return (int32_t)rc;
}

MOONBIT_FFI_EXPORT int32_t mb_lmdb_env_set_mapsize(uint64_t env, uint64_t size) {
  return (int32_t)mdb_env_set_mapsize(mb_env(env), (size_t)size);
}

MOONBIT_FFI_EXPORT int32_t mb_lmdb_env_set_maxdbs(uint64_t env, uint32_t dbs) {
  return (int32_t)mdb_env_set_maxdbs(mb_env(env), (MDB_dbi)dbs);
}

MOONBIT_FFI_EXPORT int32_t mb_lmdb_env_set_maxreaders(
    uint64_t env,
    uint32_t readers) {
  return (int32_t)mdb_env_set_maxreaders(mb_env(env), (unsigned int)readers);
}

MOONBIT_FFI_EXPORT int64_t mb_lmdb_env_get_maxreaders(uint64_t env) {
  unsigned int readers = 0;
  int rc = mdb_env_get_maxreaders(mb_env(env), &readers);
  if (rc != 0) {
    return (int64_t)rc;
  }
  return (int64_t)readers;
}

MOONBIT_FFI_EXPORT int32_t mb_lmdb_env_get_maxkeysize(uint64_t env) {
  return (int32_t)mdb_env_get_maxkeysize(mb_env(env));
}

MOONBIT_FFI_EXPORT int32_t mb_lmdb_env_set_flags(
    uint64_t env,
    uint32_t flags,
    int32_t onoff) {
  return (int32_t)mdb_env_set_flags(mb_env(env), (unsigned int)flags, (int)onoff);
}

MOONBIT_FFI_EXPORT int64_t mb_lmdb_env_get_flags(uint64_t env) {
  unsigned int flags = 0;
  int rc = mdb_env_get_flags(mb_env(env), &flags);
  if (rc != 0) {
    return (int64_t)rc;
  }
  return (int64_t)flags;
}

MOONBIT_FFI_EXPORT int32_t mb_lmdb_env_sync(uint64_t env, int32_t force) {
  return (int32_t)mdb_env_sync(mb_env(env), (int)force);
}

MOONBIT_FFI_EXPORT int32_t mb_lmdb_env_copy(
    uint64_t env,
    moonbit_bytes_t path,
    int32_t path_len,
    int32_t compact) {
  char *p = mb_copy_cstr(path, path_len);
  if (p == NULL) {
    return MB_ERR_NOMEM;
  }
  int rc = compact
      ? mdb_env_copy2(mb_env(env), p, MDB_CP_COMPACT)
      : mdb_env_copy(mb_env(env), p);
  free(p);
  return (int32_t)rc;
}

MOONBIT_FFI_EXPORT moonbit_bytes_t mb_lmdb_env_get_path(uint64_t env) {
  const char *path = NULL;
  int rc = mdb_env_get_path(mb_env(env), &path);
  mb_last_rc = (int32_t)rc;
  if (rc != 0 || path == NULL) {
    return mb_bytes_from("", 0);
  }
  return mb_bytes_from(path, strlen(path));
}

MOONBIT_FFI_EXPORT int64_t mb_lmdb_reader_check(uint64_t env) {
  int dead = 0;
  int rc = mdb_reader_check(mb_env(env), &dead);
  if (rc != 0) {
    return (int64_t)rc;
  }
  return (int64_t)dead;
}

typedef struct {
  char *buf;
  size_t len;
  size_t cap;
  int failed;
} MbReaderList;

static int mb_reader_list_cb(const char *msg, void *ctx) {
  MbReaderList *out = (MbReaderList *)ctx;
  if (msg == NULL) {
    return 0;
  }
  size_t n = strlen(msg);
  if (out->len + n + 1 > out->cap) {
    size_t cap = out->cap == 0 ? 256 : out->cap;
    while (cap < out->len + n + 1) {
      cap *= 2;
    }
    char *buf = (char *)realloc(out->buf, cap);
    if (buf == NULL) {
      out->failed = 1;
      return -1;
    }
    out->buf = buf;
    out->cap = cap;
  }
  if (n > 0) {
    memcpy(out->buf + out->len, msg, n);
    out->len += n;
  }
  out->buf[out->len] = '\0';
  return 0;
}

MOONBIT_FFI_EXPORT moonbit_bytes_t mb_lmdb_reader_list(uint64_t env) {
  MbReaderList out = { NULL, 0, 0, 0 };
  int rc = mdb_reader_list(mb_env(env), mb_reader_list_cb, &out);
  if (out.failed) {
    rc = MB_ERR_NOMEM;
  } else if (rc > 0) {
    rc = 0;
  }
  mb_last_rc = (int32_t)rc;
  moonbit_bytes_t result = rc == 0
      ? mb_bytes_from(out.buf == NULL ? "" : out.buf, out.len)
      : mb_bytes_from("", 0);
  free(out.buf);
  return result;
}

MOONBIT_FFI_EXPORT int64_t *mb_lmdb_env_info(uint64_t env) {
  int64_t *out = moonbit_make_int64_array_raw(6);
  for (int i = 0; i < 6; i++) {
    out[i] = 0;
  }
  MDB_envinfo info;
  memset(&info, 0, sizeof(info));
  int rc = mdb_env_info(mb_env(env), &info);
  mb_last_rc = (int32_t)rc;
  if (rc == 0) {
    out[0] = (int64_t)(uintptr_t)info.me_mapaddr;
    out[1] = (int64_t)info.me_mapsize;
    out[2] = (int64_t)info.me_last_pgno;
    out[3] = (int64_t)info.me_last_txnid;
    out[4] = (int64_t)info.me_maxreaders;
    out[5] = (int64_t)info.me_numreaders;
  }
  return out;
}

MOONBIT_FFI_EXPORT int64_t mb_lmdb_txn_begin(
    uint64_t env,
    uint64_t parent,
    uint32_t flags) {
  MDB_txn *txn = NULL;
  MDB_txn *parent_txn = parent == 0 ? NULL : mb_txn(parent);
  int rc = mdb_txn_begin(
      mb_env(env),
      parent_txn,
      (unsigned int)flags,
      &txn);
  if (rc != 0) {
    return (int64_t)rc;
  }
  return (int64_t)(uintptr_t)txn;
}

MOONBIT_FFI_EXPORT void mb_lmdb_txn_reset(uint64_t txn) {
  mdb_txn_reset(mb_txn(txn));
}

MOONBIT_FFI_EXPORT int32_t mb_lmdb_txn_renew(uint64_t txn) {
  return (int32_t)mdb_txn_renew(mb_txn(txn));
}

MOONBIT_FFI_EXPORT int32_t mb_lmdb_txn_commit(uint64_t txn) {
  return (int32_t)mdb_txn_commit(mb_txn(txn));
}

MOONBIT_FFI_EXPORT void mb_lmdb_txn_abort(uint64_t txn) {
  mdb_txn_abort(mb_txn(txn));
}

MOONBIT_FFI_EXPORT uint64_t mb_lmdb_txn_id(uint64_t txn) {
  return (uint64_t)mdb_txn_id(mb_txn(txn));
}

MOONBIT_FFI_EXPORT int64_t mb_lmdb_dbi_open(
    uint64_t txn,
    moonbit_bytes_t name,
    int32_t name_len,
    uint32_t flags) {
  char *n = NULL;
  if (name_len >= 0) {
    n = mb_copy_cstr(name, name_len);
    if (n == NULL) {
      return (int64_t)MB_ERR_NOMEM;
    }
  }
  MDB_dbi dbi = 0;
  int rc = mdb_dbi_open(mb_txn(txn), n, (unsigned int)flags, &dbi);
  free(n);
  if (rc != 0) {
    return (int64_t)rc;
  }
  return (int64_t)dbi;
}

MOONBIT_FFI_EXPORT int32_t mb_lmdb_drop(uint64_t txn, uint32_t dbi, int32_t del) {
  return (int32_t)mdb_drop(mb_txn(txn), (MDB_dbi)dbi, (int)del);
}

MOONBIT_FFI_EXPORT int64_t mb_lmdb_dbi_flags(uint64_t txn, uint32_t dbi) {
  unsigned int flags = 0;
  int rc = mdb_dbi_flags(mb_txn(txn), (MDB_dbi)dbi, &flags);
  if (rc != 0) {
    return (int64_t)rc;
  }
  return (int64_t)flags;
}

MOONBIT_FFI_EXPORT int64_t *mb_lmdb_stat(uint64_t txn, uint32_t dbi) {
  int64_t *out = moonbit_make_int64_array_raw(6);
  for (int i = 0; i < 6; i++) {
    out[i] = 0;
  }
  MDB_stat st;
  memset(&st, 0, sizeof(st));
  int rc = mdb_stat(mb_txn(txn), (MDB_dbi)dbi, &st);
  mb_last_rc = (int32_t)rc;
  if (rc == 0) {
    out[0] = (int64_t)st.ms_psize;
    out[1] = (int64_t)st.ms_depth;
    out[2] = (int64_t)st.ms_branch_pages;
    out[3] = (int64_t)st.ms_leaf_pages;
    out[4] = (int64_t)st.ms_overflow_pages;
    out[5] = (int64_t)st.ms_entries;
  }
  return out;
}

MOONBIT_FFI_EXPORT moonbit_bytes_t mb_lmdb_get(
    uint64_t txn,
    uint32_t dbi,
    moonbit_bytes_t key,
    int32_t key_len) {
  MDB_val k;
  MDB_val v;
  k.mv_size = (size_t)key_len;
  k.mv_data = (void *)key;
  v.mv_size = 0;
  v.mv_data = NULL;
  int rc = mdb_get(mb_txn(txn), (MDB_dbi)dbi, &k, &v);
  mb_last_rc = (int32_t)rc;
  if (rc != 0) {
    return mb_bytes_from("", 0);
  }
  return mb_bytes_from(v.mv_data, v.mv_size);
}

MOONBIT_FFI_EXPORT int32_t mb_lmdb_put(
    uint64_t txn,
    uint32_t dbi,
    moonbit_bytes_t key,
    int32_t key_len,
    moonbit_bytes_t val,
    int32_t val_len,
    uint32_t flags) {
  MDB_val k;
  MDB_val v;
  k.mv_size = (size_t)key_len;
  k.mv_data = (void *)key;
  v.mv_size = (size_t)val_len;
  v.mv_data = (void *)val;
  return (int32_t)mdb_put(
      mb_txn(txn),
      (MDB_dbi)dbi,
      &k,
      &v,
      (unsigned int)flags);
}

MOONBIT_FFI_EXPORT int32_t mb_lmdb_del(
    uint64_t txn,
    uint32_t dbi,
    moonbit_bytes_t key,
    int32_t key_len,
    moonbit_bytes_t val,
    int32_t val_len,
    int32_t has_val) {
  MDB_val k;
  MDB_val v;
  k.mv_size = (size_t)key_len;
  k.mv_data = (void *)key;
  v.mv_size = (size_t)val_len;
  v.mv_data = (void *)val;
  return (int32_t)mdb_del(
      mb_txn(txn),
      (MDB_dbi)dbi,
      &k,
      has_val ? &v : NULL);
}

MOONBIT_FFI_EXPORT int64_t mb_lmdb_cursor_open(uint64_t txn, uint32_t dbi) {
  MDB_cursor *cursor = NULL;
  int rc = mdb_cursor_open(mb_txn(txn), (MDB_dbi)dbi, &cursor);
  if (rc != 0) {
    return (int64_t)rc;
  }
  return (int64_t)(uintptr_t)cursor;
}

MOONBIT_FFI_EXPORT void mb_lmdb_cursor_close(uint64_t cursor) {
  mdb_cursor_close(mb_cursor(cursor));
}

MOONBIT_FFI_EXPORT void **mb_lmdb_cursor_get(
    uint64_t cursor,
    uint32_t op,
    moonbit_bytes_t key,
    int32_t key_len,
    moonbit_bytes_t val,
    int32_t val_len) {
  MDB_val k;
  MDB_val v;
  k.mv_size = (size_t)key_len;
  k.mv_data = (void *)key;
  v.mv_size = (size_t)val_len;
  v.mv_data = (void *)val;
  MDB_cursor *c = mb_cursor(cursor);
  int rc = mdb_cursor_get(c, &k, &v, (MDB_cursor_op)op);
  /* MDB_FIRST_DUP / MDB_LAST_DUP only set the data pointer; fetch the key. */
  if (rc == 0 && k.mv_size == 0) {
    rc = mdb_cursor_get(c, &k, &v, MDB_GET_CURRENT);
  }
  mb_last_rc = (int32_t)rc;
  void **pair = moonbit_make_ref_array_raw(2);
  if (rc == 0) {
    pair[0] = mb_bytes_from(k.mv_data, k.mv_size);
    pair[1] = mb_bytes_from(v.mv_data, v.mv_size);
  } else {
    pair[0] = mb_bytes_from("", 0);
    pair[1] = mb_bytes_from("", 0);
  }
  return pair;
}

MOONBIT_FFI_EXPORT int32_t mb_lmdb_cursor_put(
    uint64_t cursor,
    moonbit_bytes_t key,
    int32_t key_len,
    moonbit_bytes_t val,
    int32_t val_len,
    uint32_t flags) {
  MDB_val k;
  MDB_val v;
  k.mv_size = (size_t)key_len;
  k.mv_data = (void *)key;
  v.mv_size = (size_t)val_len;
  v.mv_data = (void *)val;
  return (int32_t)mdb_cursor_put(
      mb_cursor(cursor),
      &k,
      &v,
      (unsigned int)flags);
}

MOONBIT_FFI_EXPORT void **mb_lmdb_cursor_get_fixed_multiple(
    uint64_t cursor,
    uint32_t op,
    uint32_t value_size) {
  MDB_val k;
  MDB_val v;
  memset(&k, 0, sizeof(k));
  memset(&v, 0, sizeof(v));
  int rc = mdb_cursor_get(
      mb_cursor(cursor),
      &k,
      &v,
      (MDB_cursor_op)op);
  mb_last_rc = (int32_t)rc;
  size_t count = 0;
  if (rc == 0) {
    if (value_size == 0 || v.mv_size % value_size != 0) {
      mb_last_rc = MB_ERR_INVALID_ARGUMENT;
    } else {
      count = v.mv_size / value_size;
      if (count > (size_t)INT32_MAX) {
        mb_last_rc = MB_ERR_INVALID_ARGUMENT;
        count = 0;
      }
    }
  }
  void **items = moonbit_make_ref_array_raw((int32_t)count);
  if (rc == 0 && mb_last_rc == 0) {
    for (size_t i = 0; i < count; i++) {
      items[i] = mb_bytes_from(
          v.mv_data == NULL
              ? NULL
              : (const char *)v.mv_data + i * (size_t)value_size,
          (size_t)value_size);
    }
  }
  return items;
}

MOONBIT_FFI_EXPORT int32_t mb_lmdb_cursor_put_fixed_multiple(
    uint64_t cursor,
    moonbit_bytes_t key,
    int32_t key_len,
    moonbit_bytes_t payload,
    int32_t payload_len,
    uint32_t value_size,
    uint32_t count,
    uint32_t flags) {
  if (value_size == 0 || count == 0 || payload_len < 0 ||
      (uint64_t)value_size * (uint64_t)count != (uint64_t)payload_len) {
    return MB_ERR_INVALID_ARGUMENT;
  }
  MDB_val k;
  MDB_val data[2];
  k.mv_size = (size_t)key_len;
  k.mv_data = (void *)key;
  data[0].mv_size = (size_t)value_size;
  data[0].mv_data = (void *)payload;
  data[1].mv_size = (size_t)count;
  data[1].mv_data = NULL;
  return (int32_t)mdb_cursor_put(
      mb_cursor(cursor),
      &k,
      data,
      (unsigned int)flags | MDB_MULTIPLE);
}

MOONBIT_FFI_EXPORT int32_t mb_lmdb_cursor_del(uint64_t cursor, uint32_t flags) {
  return (int32_t)mdb_cursor_del(mb_cursor(cursor), (unsigned int)flags);
}

MOONBIT_FFI_EXPORT int64_t mb_lmdb_cursor_count(uint64_t cursor) {
  size_t count = 0;
  int rc = mdb_cursor_count(mb_cursor(cursor), &count);
  if (rc != 0) {
    return (int64_t)rc;
  }
  return (int64_t)count;
}
