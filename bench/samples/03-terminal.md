```
error: process didn't exit successfully: `target/debug/omni` (signal: 11, SIGSEGV: invalid memory reference)

thread 'main' panicked at crates/core/src/store.rs:214:9:
index out of bounds: the len is 0 but the index is 0
note: run with `RUST_BACKTRACE=1` environment variable to display a backtrace
```

The crash happens on the second request after the store is reopened, never on
the first. I traced it to the snapshot loader: when the directory contains a
lock file and no data file, the loader returns an empty vector and the caller
still indexes it. The workaround is to delete the lock file before restarting
the service, but that only hides the bug.

| stage | before | after |
|-------|--------|-------|
| load  | 412 ms | 38 ms  |
| query | 9.1 ms | 8.7 ms |

The fix is to make the loader return a proper empty store and have the caller
check the length before indexing. That takes ten lines and removes a crash
path that has been present since version 0.4.
