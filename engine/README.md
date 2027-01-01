`tinyasr/` is a copy of the source of https://github.com/dkaraush/tinyasr at commit
`c2e03f26442ab2e4b9e14c3919a85eede2f86d84` (Apache-2.0), without its 1.3 GB of models. Changed here: `Models::set_vad_thresholds` and `vad_thresholds` in `lib.rs`, and `Cargo.toml`:
the release profile comes from this workspace. To update: copy `src`, `include` and `LICENSE`, change the commit
here, and run `scripts/gen_catalog.py`.

`large/` builds whisper.cpp (fetched at v1.9.6) for the optional larger model, which `.github/workflows/hinglish-model.yml`
converts and publishes as the pre-release `models-1`.
