`tinyasr/` is an unmodified copy of the source of https://github.com/dkaraush/tinyasr at commit
`c2e03f26442ab2e4b9e14c3919a85eede2f86d84` (Apache-2.0), without its 1.3 GB of models. Only its `Cargo.toml` differs:
the release profile comes from this workspace. To update: copy `src`, `include` and `LICENSE`, change the commit
here, and run `scripts/gen_catalog.py`.
