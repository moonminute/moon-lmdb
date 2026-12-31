# Third-Party Notices

`moon-lmdb` is an independent MoonBit binding for LMDB (Lightning Memory-Mapped
Database). It does **not** vendor LMDB source code or headers; it compiles
against the system `<lmdb.h>` and links dynamically against the system `liblmdb`
(`-llmdb`). `stub.c` contains `#include <lmdb.h>`, which resolves to the
system-installed header at build time; this is a compile-time dependency, not a
copy of the header. No LMDB source files or header text are vendored in this
repository; the binding is original code that calls the LMDB C API and uses
standard LMDB constants and flags.

## LMDB (linked system library)

- Project: LMDB, <https://www.openldap.org/software/#libraries> / <https://symas.com/lmdb/>
- License: OpenLDAP Public License, Version 2.8 (SPDX: `OLDAP-2.8`), an
  OSI-approved permissive license. The verbatim license text is provided in
  [`licenses/OLDAP-2.8.txt`](licenses/OLDAP-2.8.txt).
- Copyright notice from `lmdb.h`:
  `Copyright 2011-2021 Howard Chu, Symas Corp. All rights reserved.`
- `lmdb.h` also notes that LMDB is derived from `btree.c` written by Martin
  Hedenfalk, with the following notice:

```text
Copyright (c) 2009, 2010 Martin Hedenfalk <martin@bzero.se>

Permission to use, copy, modify, and distribute this software for any
purpose with or without fee is hereby granted, provided that the above
copyright notice and this permission notice appear in all copies.

THE SOFTWARE IS PROVIDED "AS IS" AND THE AUTHOR DISCLAIMS ALL WARRANTIES
WITH REGARD TO THIS SOFTWARE INCLUDING ALL IMPLIED WARRANTIES OF
MERCHANTABILITY AND FITNESS. IN NO EVENT SHALL THE AUTHOR BE LIABLE FOR
ANY SPECIAL, DIRECT, INDIRECT, OR CONSEQUENTIAL DAMAGES OR ANY DAMAGES
WHATSOEVER RESULTING FROM LOSS OF USE, DATA OR PROFITS, WHETHER IN AN
ACTION OF CONTRACT, NEGLIGENCE OR OTHER TORTIOUS ACTION, ARISING OUT OF
OR IN CONNECTION WITH THE USE OR PERFORMANCE OF THIS SOFTWARE.
```

If you redistribute a binary package that bundles `liblmdb` (rather than
linking to an OS-installed copy), include the applicable copyright notices,
the OpenLDAP Public License 2.8 text, and its disclaimer in the accompanying
documentation, as required by that license. Do not use the names of the LMDB
authors or copyright holders to promote this project without permission.

## MoonBit toolchain / standard library

The binding uses the MoonBit standard library bundled with the MoonBit
toolchain (`moonbitlang/core`, Apache-2.0). Tests also use the official
`moonbitlang/x` package (`moonbitlang/x/fs`, Apache-2.0) as a test-only
dependency. Neither is vendored in this repository. The C bridge uses the
MoonBit C FFI header (`moonbit.h`) provided by the installed MoonBit toolchain.

## Project license

All original code and documentation in this repository are licensed under the
MIT License; see [`LICENSE`](LICENSE). The MIT license does not replace or
alter the license of the linked LMDB library.
