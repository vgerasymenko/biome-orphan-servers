# Biome on Windows: `__run_server` processes that never exit

Reproduction for a Biome bug, with `@biomejs/biome` 2.6.12.

Close every editor that runs Biome, then:

```shell
npm install
npm run repro
npm run repro:none
```

`repro` starts two `biome lsp-proxy` at the same moment, as two editor windows do, ends both sessions with `shutdown`
and `exit`, and lists the servers still running 5 seconds later. `repro:none` does the same with
`--watcher-kind=none`.

```text
watcher recommended: proxies exited true, servers still running: 1
watcher none: proxies exited true, servers still running: 0
```

The script ends the servers it left behind. To test a build of your own, set `BIOME_EXE` to its `biome.exe`.
