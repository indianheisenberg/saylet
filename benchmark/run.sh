#!/bin/sh
# Measures Saylet on this computer and writes the results to benchmark/out/. Close other programs first.
# usage: benchmark/run.sh [live]   live: only the waiting time at speaking speed, about 10 minutes
set -eu
cd "$(dirname "$0")"
../scripts/fetch_models.sh en,hi
python3 fetch.py
cargo build --release --quiet
mkdir -p out; cd audio
for l in en_us hi_in; do
  ../target/release/saylet-benchmark ../../models en,hi live ../${l}_live.tsv > ../out/${l}_live_saylet.tsv
  [ "${1:-}" = live ] || ../target/release/saylet-benchmark ../../models en,hi whole ../$l.tsv > ../out/${l}_saylet.tsv
done
cd ..
awk -F'\t' 'FILENAME!=f{f=FILENAME} {print f, $3}' out/*_saylet.tsv | sort -k1,1 -k2,2n |
  awk '{a[$1]=a[$1]" "$2} END{for(f in a){n=split(a[f],v," "); print f": "n" clips, median wait "v[int((n+1)/2)]" ms, 95% within "v[int(n*.95)]" ms"}}'
