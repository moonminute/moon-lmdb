# moon-lmdb

LMDB 的 MoonBit 原生绑定。以 MoonBit 封装系统 `liblmdb`，提供本地事务型键值存储。

- 语言：MoonBit（native 后端，C FFI 桥接）
- 许可证：MIT
- 上游依赖：LMDB，OpenLDAP Public License 2.8；见 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)

## 特性

- `Environment` / `Transaction` / `Database` / `Cursor` 生命周期封装
- 显式事务与自动事务回调，支持提交、回滚与只读快照
- 二进制 `Bytes` 与 UTF-8 `String` API；具名数据库、`dupsort`、游标遍历与定位
- 类型化 flags、统计/版本/同步/压缩复制、统一 `LmdbError`
- 对已关闭句柄、跨环境数据库、只读写入、未关闭游标做检查

## 环境要求

- MoonBit 工具链（本地验证：`moon 0.1.20261218` / `moonc v1.0.0-rc3+59b6157b9`）
- LMDB 开发库：Ubuntu/Debian `sudo apt-get install -y liblmdb-dev`；macOS `brew install lmdb`
- 仅支持 native（Linux/macOS）；编译时包含系统 `<lmdb.h>`，动态链接 `-llmdb`，不内置 LMDB

## 快速开始

```bash
moon run examples/basic --target native
```

示例演示环境打开、具名 `dupsort` 数据库、事务写入、游标遍历、只读快照与统计。发布到 Mooncakes 后可通过 `moon add moonminute/moonlmdb` 使用：

```moonbit
let env = @moonlmdb.Environment::new()
env.set_mapsize(8UL * 1024UL * 1024UL)
env.set_max_dbs(4U)
env.open("demo.mdb", flags=@moonlmdb.EnvFlags::nosubdir())
let db = env.open_database(name="users", flags=@moonlmdb.DbFlags::create())
env.write_transaction(fn(txn) raise { txn.put(db, b"k", b"v") })
println(db.get_string("k"))
env.close()
```

## API

- `Environment`：`open` / `close`、`set_mapsize` / `set_max_dbs` / `set_max_readers`、`begin_read` / `begin_write`、`read_transaction` / `write_transaction`、`open_database`、`sync` / `copy`、`info` / `stat` / `reader_list`
- `Transaction`：`put` / `put_fixed_dup_batch` / `put_var_dup_batch` / `get` / `get_all_duplicates` / `count_duplicates` / `delete` / `delete_dup` / `clear` / `drop_database` / `delete_prefix` / `delete_range`、`begin_nested`、`reset` / `renew`（只读事务）、`open_cursor`、`stat`、`commit` / `abort`
- `Database`：`put` / `put_fixed_dup_batch` / `put_var_dup_batch` / `get` / `get_all_duplicates` / `count_duplicates` / `delete` / `delete_prefix` / `delete_range` / `contains` / `clear`、`put_string` / `get_string`、`stat`、`name`
- `Cursor`：`first` / `last` / `next` / `prev`、`set` / `seek` / `get_both` / `current`、`put` / `put_fixed_dup_batch` / `put_var_dup_batch` / `delete` / `delete_all_duplicates` / `count` / `collect_all` / `collect_prefix` / `collect_range`、`get_fixed_dup_batch` / `next_fixed_dup_batch` / `prev_fixed_dup_batch`、`close`

## 构建与测试

```bash
moon check --deny-warn
moon fmt
moon test --target native
moon test --target native --release
moon run examples/basic --target native
```

测试覆盖事务提交/回滚、快照可见性、只读环境、二进制/UTF-8/大值、具名数据库、游标、持久化重开、环境复制、统计与误用保护。CI 配置见 `.github/workflows/ci.yml`。

## 说明与限制

- 返回的 `Bytes` 是 MoonBit 拥有的副本，不依赖 LMDB 事务结束后的映射内存。
- 同一线程默认只能有一个活跃事务；游标必须在所属事务提交或中止前关闭。
- 已支持写事务内的嵌套事务；暂未暴露 `MDB_RESERVE`/`MDB_MULTIPLE`、自定义比较器、进程间通知等高级接口。

- `put_var_dup_batch` 是逐条 `put` 的应用层封装，没有 LMDB 底层批量优化；定长值优先使用 `put_fixed_dup_batch`。

## 许可证

- 本项目代码与文档：MIT，见 [LICENSE](LICENSE)。
- LMDB：OpenLDAP Public License 2.8（SPDX `OLDAP-2.8`，OSI 认可），全文见 [licenses/OLDAP-2.8.txt](licenses/OLDAP-2.8.txt)，声明见 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)。
